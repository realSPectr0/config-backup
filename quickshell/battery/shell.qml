// Battery popup for the PHNexus waybar battery block. Same window pattern as
// ~/.config/quickshell/volume: launched (and closed) by ~/.local/bin/batterypopup,
// and the instance quits when the popup is dismissed.

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower

ShellRoot {
    id: root

    // ---- matugen palette (regenerated on every wallpaper change) ----
    property color bg: "#1b110f"
    property color fg: "#f3deda"
    property color accent: "#e56c58"
    property color muted: "#dec0bb"

    FileView {
        path: Quickshell.env("HOME") + "/.cache/wal/colors.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.bg = d.special.background;
                root.fg = d.special.foreground;
                root.accent = d.colors.color1;
                root.muted = d.colors.color8;
            } catch (e) {}
        }
    }

    readonly property string iconFont: "FiraCode Nerd Font"
    readonly property color surface: Qt.rgba(1, 1, 1, 0.05)
    readonly property color surfaceHigh: Qt.rgba(1, 1, 1, 0.10)
    readonly property color warn: "#ffb454"
    readonly property color crit: "#ff5c6c"

    // ---- upower ----
    readonly property var dev: UPower.displayDevice
    // percentage is 0..1 on current quickshell, 0..100 on older builds
    readonly property real frac: dev ? (dev.percentage > 1 ? dev.percentage / 100 : dev.percentage) : 0
    readonly property int pct: Math.round(frac * 100)
    readonly property bool charging: dev?.state === UPowerDeviceState.Charging || dev?.state === UPowerDeviceState.PendingCharge
    readonly property bool full: dev?.state === UPowerDeviceState.FullyCharged
    readonly property bool plugged: !UPower.onBattery

    readonly property color levelColor: charging || plugged ? root.accent
                                      : pct <= 15 ? root.crit
                                      : pct <= 30 ? root.warn
                                      : root.accent

    // UPower doesn't report health for every battery; fall back to sysfs
    // energy_full / energy_full_design.
    property real designWh: 0
    FileView {
        path: "/sys/class/power_supply/BAT0/energy_full_design"
        onLoaded: root.designWh = parseInt(text()) / 1e6
    }
    readonly property string healthText: dev && dev.healthSupported ? Math.round(dev.healthPercentage) + "%"
                                        : dev && designWh > 0 ? Math.round(dev.energyCapacity / designWh * 100) + "%"
                                        : "—"

    function batIcon() {
        const steps = charging
            ? ["\u{F089F}", "\u{F089C}", "\u{F0086}", "\u{F0087}", "\u{F0088}", "\u{F089D}", "\u{F0089}", "\u{F089E}", "\u{F008A}", "\u{F008B}", "\u{F0085}"]
            : ["\u{F008E}", "\u{F007A}", "\u{F007B}", "\u{F007C}", "\u{F007D}", "\u{F007E}", "\u{F007F}", "\u{F0080}", "\u{F0081}", "\u{F0082}", "\u{F0079}"];
        return steps[Math.min(10, Math.max(0, Math.round(pct / 10)))];
    }

    function fmtTime(s) {
        if (!s || s <= 0) return "—";
        const h = Math.floor(s / 3600), m = Math.round((s % 3600) / 60);
        return h > 0 ? h + "h " + m + "m" : m + "m";
    }

    function statusText() {
        if (!dev || !dev.isPresent) return "No battery";
        if (full) return "Fully charged";
        if (charging) return "Charging";
        if (plugged) return "Plugged in, not charging";
        return "On battery";
    }

    function timeText() {
        if (charging) return dev.timeToFull > 0 ? root.fmtTime(dev.timeToFull) + " until full" : "Calculating…";
        if (!plugged) return dev.timeToEmpty > 0 ? root.fmtTime(dev.timeToEmpty) + " remaining" : "Calculating…";
        return "";
    }

    IpcHandler {
        target: "battery"
        function close(): void { Qt.quit(); }
    }

    // One cell of the stats grid.
    component Stat: Rectangle {
        id: stat
        property string glyph
        property string label
        property string value
        Layout.fillWidth: true
        implicitHeight: 58
        radius: 12
        color: root.surface
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 10
            Text {
                text: stat.glyph
                font.family: root.iconFont
                font.pixelSize: 18
                color: root.accent
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    text: stat.label
                    color: root.fg
                    opacity: 0.55
                    font.pixelSize: 11
                }
                Text {
                    Layout.fillWidth: true
                    text: stat.value
                    elide: Text.ElideRight
                    color: root.fg
                    font.pixelSize: 14
                    font.bold: true
                }
            }
        }
    }

    // Power profile button.
    component ProfileButton: Rectangle {
        id: pb
        property string glyph
        property string label
        property int profile
        readonly property bool active: PowerProfiles.profile === profile
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: 10
        color: active ? root.accent : pbMouse.containsMouse ? root.surfaceHigh : "transparent"
        Behavior on color { ColorAnimation { duration: 200 } }
        RowLayout {
            anchors.centerIn: parent
            spacing: 6
            Text {
                text: pb.glyph
                font.family: root.iconFont
                font.pixelSize: 14
                color: pb.active ? root.bg : root.fg
            }
            Text {
                text: pb.label
                font.pixelSize: 12
                font.bold: pb.active
                color: pb.active ? root.bg : root.fg
            }
        }
        MouseArea {
            id: pbMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: PowerProfiles.profile = pb.profile
        }
    }

    PanelWindow {
        id: win
        screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
        anchors.top: true
        anchors.right: true
        margins.top: 6
        margins.right: 150
        exclusiveZone: 0
        implicitWidth: card.implicitWidth
        implicitHeight: card.implicitHeight
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "battery"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        // Hyprland clears a grab that is taken before the surface maps, so
        // only arm click-outside-to-close once the popup is on screen.
        Timer {
            interval: 150
            running: true
            onTriggered: grab.active = true
        }

        HyprlandFocusGrab {
            id: grab
            windows: [win]
            onCleared: Qt.quit()
        }

        Rectangle {
            id: card
            implicitWidth: 340
            implicitHeight: content.implicitHeight + 36
            radius: 16
            color: Qt.rgba(10 / 255, 10 / 255, 12 / 255, 1)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.06)
            focus: true
            Keys.onEscapePressed: Qt.quit()

            opacity: 0
            scale: 0.96
            transformOrigin: Item.Top
            Component.onCompleted: { opacity = 1; scale = 1; }
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }

            ColumnLayout {
                id: content
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 18
                spacing: 14

                // ---------- header ----------
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    Text {
                        text: "Battery"
                        color: root.fg
                        font.family: "monospace"
                        font.pixelSize: 16
                        font.bold: true
                        leftPadding: 10
                        Layout.fillWidth: true
                    }
                    Text {
                        text: root.statusText()
                        color: root.muted
                        font.pixelSize: 13
                        font.bold: true
                        rightPadding: 10
                    }
                }

                // ---------- big level readout + bar ----------
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 96
                    radius: 14
                    color: root.surface

                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 14
                        spacing: 12
                        Text {
                            text: root.batIcon()
                            font.family: root.iconFont
                            font.pixelSize: 30
                            color: root.levelColor
                        }
                        Text {
                            text: root.pct + "%"
                            color: root.fg
                            font.pixelSize: 28
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.timeText()
                            color: root.fg
                            opacity: 0.6
                            font.pixelSize: 12
                        }
                    }

                    Rectangle {
                        id: track
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 14
                        height: 8
                        radius: 4
                        color: Qt.rgba(1, 1, 1, 0.12)
                        Rectangle {
                            width: Math.max(height, track.width * root.frac)
                            height: parent.height
                            radius: 4
                            color: root.levelColor
                            Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

                            // gentle pulse while charging
                            SequentialAnimation on opacity {
                                running: root.charging
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.55; duration: 900; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1.0; duration: 900; easing.type: Easing.InOutSine }
                                onRunningChanged: if (!running) parent.opacity = 1
                            }
                        }
                    }
                }

                // ---------- stats ----------
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 10
                    rowSpacing: 10
                    Stat {
                        glyph: "\u{F140B}"
                        label: root.charging ? "Charge rate" : "Power draw"
                        value: root.dev ? Math.abs(root.dev.changeRate).toFixed(1) + " W" : "—"
                    }
                    Stat {
                        glyph: "\u{F04C5}"
                        label: "Health"
                        value: root.healthText
                    }
                    Stat {
                        glyph: "\u{F0079}"
                        label: "Energy"
                        value: root.dev ? root.dev.energy.toFixed(1) + " / " + root.dev.energyCapacity.toFixed(1) + " Wh" : "—"
                    }
                    Stat {
                        glyph: "\u{F06A5}"
                        label: "Source"
                        value: root.plugged ? "AC adapter" : "Battery"
                    }
                }

                // ---------- power profile ----------
                Text {
                    text: "Power profile"
                    color: root.fg
                    opacity: 0.55
                    font.pixelSize: 12
                    leftPadding: 4
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 36
                    radius: 10
                    color: root.surface
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 3
                        spacing: 4
                        ProfileButton { glyph: "\u{F032A}"; label: "Saver"; profile: PowerProfile.PowerSaver }
                        ProfileButton { glyph: "\u{F05D1}"; label: "Balanced"; profile: PowerProfile.Balanced }
                        ProfileButton {
                            visible: PowerProfiles.hasPerformanceProfile
                            glyph: "\u{F04C5}"; label: "Perform"; profile: PowerProfile.Performance
                        }
                    }
                }
            }
        }
    }
}
