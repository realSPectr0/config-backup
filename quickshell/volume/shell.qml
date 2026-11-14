// Volume popup for the PHNexus waybar, modelled on Caffyne's quick-settings
// volume slider + Volume page (Output / Input tabs, one slider per device).
// Launched (and closed) by ~/.local/bin/volumepopup; the instance quits when
// the popup is dismissed.
//
// Uses a layer-shell PanelWindow rather than a PopupWindow: xdg_popup is the
// code path that segfaults when quickshell is out of step with system Qt.

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire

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

    // ---- pipewire ----
    PwObjectTracker { objects: Pipewire.nodes.values }

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var sinks: Pipewire.nodes.values.filter(n => n.isSink && !n.isStream && n.audio)
    readonly property var sources: Pipewire.nodes.values.filter(n => !n.isSink && !n.isStream && n.audio)

    function volIcon(node, mic) {
        const a = node?.audio;
        if (mic) return !a || a.muted ? "\u{F036D}" : "\u{F036C}";
        if (!a || a.muted || a.volume <= 0) return "\u{F075F}";
        if (a.volume < 0.34) return "\u{F057F}";
        if (a.volume < 0.67) return "\u{F0580}";
        return "\u{F057E}";
    }

    property string tab: "output"

    IpcHandler {
        target: "volume"
        function close(): void { Qt.quit(); }
    }

    // Square Caffyne "applet-misc-button".
    component IconButton: Rectangle {
        id: btn
        property string glyph
        property bool active: false
        signal clicked()
        implicitWidth: 36; implicitHeight: 36; radius: 10
        color: active ? root.accent : btnMouse.containsMouse ? root.surfaceHigh : root.surface
        Behavior on color { ColorAnimation { duration: 200 } }
        Text {
            anchors.centerIn: parent
            text: btn.glyph
            font.family: root.iconFont
            font.pixelSize: 16
            color: btn.active ? root.bg : root.fg
        }
        MouseArea {
            id: btnMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: btn.clicked()
        }
    }

    // One device: name label above [mute] [slider] [set-default].
    component DeviceItem: ColumnLayout {
        id: item
        required property var modelData
        property bool mic: false
        readonly property bool isDefault: (mic ? Pipewire.defaultAudioSource : Pipewire.defaultAudioSink) === modelData
        Layout.fillWidth: true
        spacing: 8
        Text {
            Layout.fillWidth: true
            leftPadding: 8
            text: item.modelData.description || item.modelData.nickname || item.modelData.name
            elide: Text.ElideRight
            color: root.fg
            opacity: 0.6
            font.pixelSize: 14
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            IconButton {
                glyph: root.volIcon(item.modelData, item.mic)
                onClicked: item.modelData.audio.muted = !item.modelData.audio.muted
            }
            VolSlider {
                accent: root.accent
                value: item.modelData.audio?.volume ?? 0
                onMoved: v => item.modelData.audio.volume = v
            }
            IconButton {
                glyph: "\u{F05E0}"
                active: item.isDefault
                onClicked: {
                    if (item.mic) Pipewire.preferredDefaultAudioSource = item.modelData;
                    else Pipewire.preferredDefaultAudioSink = item.modelData;
                }
            }
        }
    }

    PanelWindow {
        id: win
        screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
        anchors.top: true
        margins.top: 6
        exclusiveZone: 0
        implicitWidth: card.implicitWidth
        implicitHeight: card.implicitHeight
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "volume"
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
            implicitWidth: 360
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
            Behavior on implicitHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: content
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 18
                spacing: 14

                // ---------- header: title + live percentage ----------
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    Text {
                        text: "Volume"
                        color: root.fg
                        font.family: "monospace"
                        font.pixelSize: 16
                        font.bold: true
                        leftPadding: 10
                        Layout.fillWidth: true
                    }
                    Text {
                        text: root.sink?.audio ? Math.round(root.sink.audio.volume * 100) + "%" : ""
                        color: root.muted
                        font.pixelSize: 14
                        font.bold: true
                        rightPadding: 10
                    }
                }

                // ---------- master: [mute] [slider] (the bar widget) ----------
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    IconButton {
                        glyph: root.volIcon(root.sink, false)
                        active: root.sink?.audio?.muted ?? false
                        onClicked: root.sink.audio.muted = !root.sink.audio.muted
                    }
                    VolSlider {
                        accent: root.accent
                        value: root.sink?.audio?.volume ?? 0
                        onMoved: v => root.sink.audio.volume = v
                    }
                }

                // ---------- Output / Input switcher ----------
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 36
                    radius: 10
                    color: root.surface
                    RowLayout {
                        anchors.fill: parent
                        spacing: 6
                        Repeater {
                            model: [{ k: "output", l: "Output" }, { k: "input", l: "Input" }]
                            Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 10
                                color: root.tab === modelData.k ? Qt.rgba(1, 1, 1, 0.14)
                                       : tabMouse.containsMouse ? root.surfaceHigh : "transparent"
                                Behavior on color { ColorAnimation { duration: 200 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.l
                                    color: root.fg
                                    font.pixelSize: 14
                                }
                                MouseArea {
                                    id: tabMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.tab = modelData.k
                                }
                            }
                        }
                    }
                }

                // ---------- device lists ----------
                ColumnLayout {
                    visible: root.tab === "output"
                    Layout.fillWidth: true
                    spacing: 12
                    Repeater {
                        model: root.sinks
                        DeviceItem {}
                    }
                }
                ColumnLayout {
                    visible: root.tab === "input"
                    Layout.fillWidth: true
                    spacing: 12
                    Repeater {
                        model: root.sources
                        DeviceItem { mic: true }
                    }
                    Text {
                        visible: root.sources.length === 0
                        Layout.alignment: Qt.AlignHCenter
                        text: "No input devices"
                        color: root.muted
                        font.pixelSize: 13
                    }
                }
            }
        }
    }
}
