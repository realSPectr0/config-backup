// Caffyne-style flat scale: 6px primary trough at 20% alpha, solid
// highlight, round knob that grows on hover. `value` is 0..1.

import QtQuick
import QtQuick.Layouts

Item {
    id: s

    property real value: 0
    property color accent: "#bec2ff"
    signal moved(real value)

    implicitHeight: 24
    Layout.fillWidth: true

    function setFrom(x) {
        s.moved(Math.max(0, Math.min(1, (x - 8) / (width - 16))));
    }

    Rectangle {
        id: trough
        anchors.verticalCenter: parent.verticalCenter
        x: 8
        width: parent.width - 16
        height: 6
        radius: 3
        color: Qt.rgba(s.accent.r, s.accent.g, s.accent.b, 0.2)

        Rectangle {
            width: parent.width * Math.min(1, s.value)
            height: parent.height
            radius: 3
            color: s.accent
        }
    }

    Rectangle {
        property real size: mouse.pressed ? 6 : mouse.containsMouse ? 20 : 16
        width: size
        height: size
        radius: size / 2
        color: s.accent
        anchors.verticalCenter: parent.verticalCenter
        x: trough.x + trough.width * Math.min(1, s.value) - size / 2
        Behavior on size { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onPressed: e => s.setFrom(e.x)
        onPositionChanged: e => { if (pressed) s.setFrom(e.x); }
        onWheel: e => s.moved(Math.max(0, Math.min(1, s.value + (e.angleDelta.y > 0 ? 0.01 : -0.01))))
    }
}
