//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray

// Lucid Skydive overlay: a glowing border on every screen while the agent drives the desktop,
// and a status pill (type a task, Stop) with the agent's latest reply above it.
// Started and driven by the Lucid app (src-tauri/src/skydive.rs) over IPC:
//   qs -p ~/.config/quickshell/lucid-skydive.qml ipc call skydive <show|hide|status|say|confirm>
// Its buttons talk back by running `lucid --skydive-stop|--skydive-cancel|--skydive-say TEXT`.
// Standalone on purpose: it works whatever bar is running.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

ShellRoot {
    id: root

    property bool shown: false
    property string mode: "ready" // ready | working | paused | confirm
    property string label: ""
    property string reply: ""
    property string confirmText: ""
    property int countdown: 0
    property string pillScreen: ""
    property bool micOn: true
    readonly property string lucid: Quickshell.env("HOME") + "/.local/bin/lucid"

    function tell(args) {
        Quickshell.execDetached([root.lucid].concat(args));
    }

    IpcHandler {
        target: "skydive"

        function ping(): string {
            return "ok";
        }
        // `screen`: the focused monitor's name (a fresh instance doesn't know it yet).
        function open(screen: string): void {
            const f = Hyprland.focusedMonitor;
            root.pillScreen = screen !== "" ? screen : (f ? f.name : "");
            root.reply = "";
            root.micOn = true;
            root.mode = "ready";
            root.shown = true;
        }
        // "on" | "off": Lucid is / isn't listening (the mic button's look).
        function mic(state: string): void {
            root.micOn = state !== "off";
        }
        function hide(): void {
            root.shown = false;
            root.reply = "";
            countdownTimer.stop();
        }
        function status(mode: string, text: string): void {
            if (mode !== "confirm")
                countdownTimer.stop();
            root.mode = mode;
            root.label = text;
        }
        function say(text: string): void {
            root.reply = text;
            replyCard.opacity = 1;
            // Time to read it: 6 s plus ~60 ms a character, at most 25 s.
            replyTimer.interval = Math.min(25000, 6000 + text.length * 60);
            replyTimer.restart();
        }
        function confirm(text: string, secs: string): void {
            root.confirmText = text;
            root.countdown = parseInt(secs) || 3;
            root.mode = "confirm";
            countdownTimer.restart();
        }
    }

    // The reply card fades out on its own (held while the mouse is over it).
    Timer {
        id: replyTimer
        onTriggered: replyFade.start()
    }
    NumberAnimation {
        id: replyFade
        target: replyCard
        property: "opacity"
        to: 0
        duration: 600
        onFinished: root.reply = ""
    }

    Timer {
        id: countdownTimer
        interval: 1000
        repeat: true
        onTriggered: {
            root.countdown -= 1;
            if (root.countdown <= 0)
                stop();
        }
    }

    // ---------- the border on every screen ----------
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            visible: root.shown
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "lucid-skydive-border"
            mask: Region {}

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            Item {
                id: glow
                anchors.fill: parent
                property real pulse: 0.55
                opacity: root.mode === "paused" ? 0.35 : 1

                SequentialAnimation on pulse {
                    running: root.shown && root.mode === "working"
                    loops: Animation.Infinite
                    NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.45; duration: 700; easing.type: Easing.InOutSine }
                    onRunningChanged: if (!running) glow.pulse = 0.6
                }

                Repeater {
                    model: 6
                    Rectangle {
                        required property int index
                        anchors.fill: parent
                        anchors.margins: index * 2
                        color: "transparent"
                        border.width: 2
                        border.color: Qt.rgba(1, 1, 1, glow.pulse * (index === 0 ? 0.9 : 0.32 / index))
                        radius: 10 + index * 2
                    }
                }
            }
        }
    }

    // ---------- the pill and the reply card ----------
    PanelWindow {
        id: pill
        screen: Quickshell.screens.find(s => s.name === root.pillScreen) ?? Quickshell.screens[0]
        visible: root.shown
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        WlrLayershell.namespace: "lucid-skydive"
        implicitWidth: 560
        implicitHeight: col.implicitHeight + 8
        mask: Region { item: col }

        anchors.bottom: true
        margins.bottom: 34

        Column {
            id: col
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            spacing: 8
            width: 540

            // The agent's latest reply.
            Rectangle {
                id: replyCard
                visible: root.reply !== ""
                width: parent.width
                height: replyText.implicitHeight + 24
                radius: 16
                color: Qt.rgba(0.05, 0.05, 0.06, 0.92)
                border.color: Qt.rgba(1, 1, 1, 0.12)

                Text {
                    id: replyText
                    anchors.fill: parent
                    anchors.margins: 12
                    text: root.reply
                    color: "#ececec"
                    font.pixelSize: 14
                    wrapMode: Text.Wrap
                    maximumLineCount: 8
                    elide: Text.ElideRight
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: { replyTimer.stop(); replyFade.stop(); root.reply = ""; }
                    onContainsMouseChanged: {
                        if (containsMouse) {
                            replyTimer.stop();
                            replyFade.stop();
                            replyCard.opacity = 1;
                        } else if (root.reply !== "") {
                            replyTimer.interval = 3000;
                            replyTimer.restart();
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 52
                radius: 26
                color: Qt.rgba(0.05, 0.05, 0.06, 0.94)
                border.color: root.mode === "confirm" ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(1, 1, 1, 0.14)

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 8
                    spacing: 12

                    // status light
                    Rectangle {
                        id: led
                        anchors.verticalCenter: parent.verticalCenter
                        width: 10
                        height: 10
                        radius: 5
                        color: root.mode === "paused" ? "#9a9a9a" : "#ffffff"
                        SequentialAnimation on opacity {
                            running: root.shown && (root.mode === "working" || root.mode === "ready")
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.25; duration: root.mode === "working" ? 420 : 1100 }
                            NumberAnimation { to: 1; duration: root.mode === "working" ? 420 : 1100 }
                            onRunningChanged: if (!running) led.opacity = 1
                        }
                    }

                    Item {
                        width: parent.width - 10 - 12 * 3 - actions.width
                        height: parent.height

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            visible: root.mode !== "ready"
                            text: root.mode === "confirm" ? root.confirmText + " in " + root.countdown + "…" : root.label
                            color: "#ececec"
                            font.pixelSize: 14
                            elide: Text.ElideRight
                        }

                        TextInput {
                            id: input
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            visible: root.mode === "ready"
                            color: "#ffffff"
                            font.pixelSize: 14
                            clip: true
                            selectByMouse: true
                            onAccepted: {
                                const t = text.trim();
                                if (t !== "") {
                                    root.tell(["--skydive-say", t]);
                                    root.mode = "working";
                                    root.label = "Thinking…";
                                }
                                text = "";
                            }
                            Keys.onEscapePressed: focus = false

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: input.text === ""
                                text: !root.micOn ? "Mic is off. Click here and type a task" : root.label !== "" ? root.label + " — click here to type" : "Type a task, or just say it"
                                color: "#8c8c8c"
                                font.pixelSize: 14
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }
                    }

                    Row {
                        id: actions
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        // Cancel during the countdown.
                        Rectangle {
                            visible: root.mode === "confirm"
                            width: cancelText.implicitWidth + 28
                            height: 36
                            radius: 18
                            color: cancelArea.containsMouse ? "#ffffff" : "#e8e8e8"
                            Text {
                                id: cancelText
                                anchors.centerIn: parent
                                text: "Cancel"
                                color: "#0b0b0c"
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            MouseArea {
                                id: cancelArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    root.tell(["--skydive-cancel"]);
                                    countdownTimer.stop();
                                    root.mode = "paused";
                                    root.label = "Cancelled";
                                }
                            }
                        }

                        // Mute / unmute the mic (the agent keeps working; type instead).
                        Rectangle {
                            width: 36
                            height: 36
                            radius: 18
                            color: !root.micOn ? (micArea.containsMouse ? "#ffffff" : "#e8e8e8") : (micArea.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.07))
                            readonly property color ink: root.micOn ? "#ececec" : "#0b0b0c"
                            Accessible.role: Accessible.Button
                            Accessible.name: root.micOn ? "Mute microphone" : "Unmute microphone"

                            Item {
                                id: micGlyph
                                anchors.centerIn: parent
                                width: 14
                                height: 18
                                Rectangle { // capsule
                                    x: 3.5; y: 0; width: 7; height: 11; radius: 3.5
                                    color: parent.parent.ink
                                }
                                Rectangle { // cup
                                    x: 0.5; y: 4; width: 13; height: 10; radius: 6.5
                                    color: "transparent"; border.width: 1.6; border.color: parent.parent.ink
                                    Rectangle { x: -1; y: -1; width: 15; height: 6; color: parent.parent.parent.color }
                                }
                                Rectangle { // stand
                                    x: 6.2; y: 14; width: 1.6; height: 3.5
                                    color: parent.parent.ink
                                }
                                Rectangle { // slash when muted
                                    visible: !root.micOn
                                    anchors.centerIn: parent
                                    width: 2; height: 22; radius: 1
                                    rotation: -40
                                    color: parent.parent.ink
                                    border.width: 0
                                }
                            }
                            MouseArea {
                                id: micArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    root.micOn = !root.micOn; // instant feedback; the app confirms
                                    root.tell(["--skydive-mute"]);
                                }
                            }
                        }

                        // Stop the session.
                        Rectangle {
                            width: 36
                            height: 36
                            radius: 18
                            color: stopArea.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.07)
                            Rectangle {
                                anchors.centerIn: parent
                                width: 11
                                height: 11
                                radius: 2
                                color: "#ececec"
                            }
                            MouseArea {
                                id: stopArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.tell(["--skydive-stop"])
                            }
                        }
                    }
                }
            }
        }
    }
}
