import QtQuick
import QtQuick.Effects
import Quickshell

// One monitor's lock UI: blurred desktop, a greeting, a tall pill holding the
// stacked clock / date / password field, and a farewell line underneath.
// (The previous card-grid design lives in LockCaelestia.qml.)
Item {
    id: ui
    required property var shell
    property string screenName: ""

    signal closeRequested

    // Design is laid out at 1920x1080 and scaled to the surface.
    readonly property real s: Math.min(width / 1920, height / 1080)

    readonly property color fg: "#ffffff"
    readonly property color dim: "#d2d2d2"
    readonly property color hint: "#b4b4b4"
    readonly property string sans: "Noto Sans"
    readonly property string user: Quickshell.env("USER") ?? ""

    focus: true
    Component.onCompleted: forceActiveFocus()

    Keys.onPressed: event => {
        if (shell.unlocking) return;
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            shell.submit();
        } else if (event.key === Qt.Key_Backspace) {
            shell.buffer = (event.modifiers & Qt.ControlModifier) ? "" : shell.buffer.slice(0, -1);
        } else if (event.key === Qt.Key_Escape) {
            if (shell.testMode && shell.buffer === "") ui.closeRequested();
            shell.buffer = "";
        } else if (event.text.length > 0 && event.text.charCodeAt(0) >= 0x20) {
            shell.buffer += event.text;
            if (shell.authState === "fail") shell.authState = "";
        }
        event.accepted = true;
    }

    // Keys only reach the item with active focus. After a resume the output
    // (and with it this surface) can be recreated and Hyprland may hand
    // keyboard focus back late, so retake it whenever the surface goes active,
    // and on any click as a fallback.
    Connections {
        target: ui.Window.window
        function onActiveChanged() {
            console.info("lock: surface", ui.screenName, "active =", ui.Window.active);
            if (ui.Window.active) ui.forceActiveFocus();
        }
    }
    onActiveFocusChanged: console.info("lock: ui", ui.screenName, "activeFocus =", activeFocus)

    MouseArea {
        anchors.fill: parent
        onPressed: mouse => { ui.forceActiveFocus(); mouse.accepted = false; }
    }

    // ---- background: grim shot of this output taken by lock.sh ----
    Image {
        id: shot
        anchors.fill: parent
        source: "file://" + Quickshell.env("XDG_RUNTIME_DIR") + "/qslock-" + ui.screenName + ".png"
        fillMode: Image.PreserveAspectCrop
        cache: false
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: shot
        visible: shot.status === Image.Ready
        blurEnabled: true
        blur: 1
        blurMax: 64
        autoPaddingEnabled: false
    }
    Rectangle {
        anchors.fill: parent
        color: shot.status === Image.Ready ? "#8c000000" : "#101418"
    }

    // ---- content ----
    Item {
        id: content
        anchors.fill: parent

        opacity: 0
        scale: 0.97
        Component.onCompleted: { opacity = 1; scale = 1; }
        states: State {
            when: ui.shell.unlocking
            PropertyChanges { content.opacity: 0; content.scale: 1.03 }
        }
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.top
            anchors.verticalCenterOffset: 220 * ui.s
            text: `Hi there, ${ui.user}`
            color: ui.fg
            font.family: ui.sans
            font.pixelSize: 17 * ui.s
            font.weight: Font.Bold
        }

        // tall pill: hours / minutes / date / password
        Rectangle {
            id: pill
            anchors.horizontalCenter: parent.horizontalCenter
            y: 310 * ui.s
            width: 260 * ui.s
            height: 460 * ui.s
            radius: 64 * ui.s
            color: "#38000000"

            Text {
                id: hours
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.top
                anchors.verticalCenterOffset: 112 * ui.s
                text: Qt.formatTime(ui.shell.now, "HH")
                color: ui.fg
                font.family: ui.sans
                font.pixelSize: 120 * ui.s
                font.weight: Font.Bold
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.top
                anchors.verticalCenterOffset: 212 * ui.s
                text: Qt.formatTime(ui.shell.now, "mm")
                color: ui.dim
                font.family: ui.sans
                font.pixelSize: 120 * ui.s
                font.weight: Font.Bold
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.top
                anchors.verticalCenterOffset: 290 * ui.s
                text: Qt.formatDate(ui.shell.now, "d MMM dddd")
                color: ui.fg
                font.family: ui.sans
                font.pixelSize: 15 * ui.s
                font.weight: Font.Bold
            }

            // password field
            Rectangle {
                id: field
                anchors.horizontalCenter: parent.horizontalCenter
                y: 355 * ui.s
                width: 160 * ui.s
                height: 50 * ui.s
                radius: height / 2
                color: ui.shell.authState === "fail" ? "#59a04848" : "#30ffffff"
                Behavior on color { ColorAnimation { duration: 200 } }

                property real shakeX: 0
                transform: Translate { x: field.shakeX }
                SequentialAnimation {
                    id: shake
                    NumberAnimation { target: field; property: "shakeX"; to: 10 * ui.s; duration: 50 }
                    NumberAnimation { target: field; property: "shakeX"; to: -10 * ui.s; duration: 80 }
                    NumberAnimation { target: field; property: "shakeX"; to: 6 * ui.s; duration: 70 }
                    NumberAnimation { target: field; property: "shakeX"; to: -3 * ui.s; duration: 60 }
                    NumberAnimation { target: field; property: "shakeX"; to: 0; duration: 50 }
                }
                Connections {
                    target: ui.shell
                    function onAuthStateChanged() {
                        if (ui.shell.authState === "fail") shake.restart();
                    }
                }

                // placeholder / status
                Text {
                    anchors.centerIn: parent
                    visible: ui.shell.buffer.length === 0
                    text: ui.shell.authState === "busy" ? "Checking…"
                        : ui.shell.authState === "fail" ? "Nope ;("
                        : "Use Me ;)"
                    color: ui.shell.authState === "fail" ? "#f0b0b0" : ui.hint
                    font.family: ui.sans
                    font.pixelSize: 16 * ui.s
                    font.italic: true
                }

                // typed characters, shared across monitors via shell.buffer
                Row {
                    anchors.centerIn: parent
                    spacing: 6 * ui.s
                    Repeater {
                        model: Math.min(ui.shell.buffer.length, 10)
                        delegate: Rectangle {
                            width: 8 * ui.s
                            height: width
                            radius: width / 2
                            color: ui.fg
                            scale: 0
                            Component.onCompleted: scale = 1
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: ui.shell.submit()
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.top
            anchors.verticalCenterOffset: 860 * ui.s
            text: "Have a nice day!"
            color: ui.fg
            font.family: ui.sans
            font.pixelSize: 17 * ui.s
            font.weight: Font.Bold
        }
    }
}
