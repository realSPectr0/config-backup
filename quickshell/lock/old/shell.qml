// Caelestia-style lock screen. Launched by ./lock.sh (Super+L); the instance
// locks on start and quits after a successful unlock.
//
// LOCK_TEST=1 shows the UI in an ordinary window instead of taking the
// session lock (Escape closes it); LOCK_SHOT=<png> renders it once to that
// file and quits, for previewing without touching the session.

//@ pragma UseQApplication

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam

ShellRoot {
    id: root

    readonly property bool testMode: Quickshell.env("LOCK_TEST") === "1" || shotPath !== ""
    readonly property string shotPath: Quickshell.env("LOCK_SHOT") ?? ""
    readonly property string home: Quickshell.env("HOME")

    // ---- auth ----
    // Typed password, shared by every monitor's surface.
    property string buffer: ""
    property string authState: ""   // "", "busy", "fail"
    property bool unlocking: false

    function submit() {
        if (buffer.length === 0 || pam.active) return;
        if (testMode) { buffer = ""; return; }
        authState = "busy";
        pam.start();
    }

    PamContext {
        id: pam
        // Same stack hyprlock already uses on this machine (auth include login).
        config: "hyprlock"

        onResponseRequiredChanged: {
            if (!responseRequired) return;
            respond(root.buffer);
            root.buffer = "";
        }
        onCompleted: result => {
            if (result === PamResult.Success) {
                root.authState = "";
                root.unlocking = true;
                unlockTimer.start();
            } else {
                root.authState = "fail";
                root.buffer = "";
            }
        }
        onError: root.authState = "fail"
    }

    // Lets the fade-out play before the lock is released.
    Timer {
        id: unlockTimer
        interval: 560
        onTriggered: {
            lock.locked = false;
            Qt.quit();
        }
    }

    // ---- palette (wal colors for the fetch dots only; the rest is monochrome) ----
    property var walColors: ["#4b6455", "#3f4942", "#516072", "#b8c8dd", "#c2c8c2", "#b2cdbb", "#e3e2e0"]

    FileView {
        path: root.home + "/.cache/wal/colors.json"
        onLoaded: {
            try {
                const c = JSON.parse(text()).colors;
                root.walColors = [c.color1, c.color2, c.color3, c.color4, c.color5, c.color6, c.color7];
            } catch (e) {}
        }
    }

    // ---- weather (calweather's Open-Meteo cache) ----
    property var weather: null
    property string weatherPlace: ""

    FileView {
        path: root.home + "/.cache/calweather.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.weather = {
                    temp: d.current.temperature_2m,
                    feels: d.current.apparent_temperature,
                    code: d.current.weather_code,
                    isDay: d.current.is_day === 1,
                    unit: d.current_units?.temperature_2m ?? "°"
                };
                root.weatherPlace = d.location ?? "";
            } catch (e) {}
        }
    }

    // ---- notifications (written by notif-logger.py) ----
    property var notifs: []

    FileView {
        path: root.home + "/.cache/lock-notifs.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try { root.notifs = JSON.parse(text()); } catch (e) {}
        }
    }

    // ---- system stats ----
    property real cpu: 0
    property real temp: 0      // °C
    property real ram: 0
    property real disk: 0
    property real uptime: 0    // seconds
    property var lastCpu: null

    Process {
        id: statProc
        command: ["sh", "-c",
            "head -1 /proc/stat; grep -E '^(MemTotal|MemAvailable):' /proc/meminfo; " +
            "for h in /sys/class/hwmon/hwmon*; do [ \"$(cat $h/name)\" = coretemp ] && echo temp $(cat $h/temp1_input); done; " +
            "echo disk $(df --output=pcent / | tail -1 | tr -d ' %'); echo up $(cut -d' ' -f1 /proc/uptime)"]
        stdout: StdioCollector {
            onStreamFinished: {
                let memTotal = 0, memAvail = 0;
                for (const line of text.trim().split("\n")) {
                    const f = line.trim().split(/\s+/);
                    if (f[0] === "cpu") {
                        const v = f.slice(1).map(Number);
                        const idle = v[3] + v[4];
                        const total = v.reduce((a, b) => a + b, 0);
                        if (root.lastCpu) {
                            const dt = total - root.lastCpu.total;
                            if (dt > 0) root.cpu = 1 - (idle - root.lastCpu.idle) / dt;
                        }
                        root.lastCpu = { idle, total };
                    } else if (f[0] === "MemTotal:") memTotal = +f[1];
                    else if (f[0] === "MemAvailable:") memAvail = +f[1];
                    else if (f[0] === "temp") root.temp = +f[1] / 1000;
                    else if (f[0] === "disk") root.disk = +f[1] / 100;
                    else if (f[0] === "up") root.uptime = +f[1];
                }
                if (memTotal > 0) root.ram = 1 - memAvail / memTotal;
            }
        }
    }

    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: statProc.running = true
    }

    // ---- clock ----
    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }
    readonly property date now: clock.date

    // ---- surfaces ----
    WlSessionLock {
        id: lock
        locked: !root.testMode

        WlSessionLockSurface {
            id: surface
            color: "black"
            Lock { anchors.fill: parent; shell: root; screenName: surface.screen?.name ?? "" }
        }
    }

    Loader {
        active: root.testMode
        sourceComponent: FloatingWindow {
            id: win
            implicitWidth: 1920
            implicitHeight: 1080
            color: "black"
            title: "lock-test"

            Lock {
                id: ui
                anchors.fill: parent
                shell: root
                screenName: Quickshell.screens[0]?.name ?? ""
                onCloseRequested: Qt.quit()
            }

            Timer {
                running: root.shotPath !== ""
                interval: 2500
                onTriggered: ui.grabToImage(r => {
                    r.saveToFile(root.shotPath);
                    Qt.quit();
                })
            }
        }
    }
}
