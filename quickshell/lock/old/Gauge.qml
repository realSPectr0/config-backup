import QtQuick
import QtQuick.Shapes

// Square tile with a circular progress ring around an icon, as in the
// caelestia lock's resource tiles. `label` is kept for callers but not shown.
Card {
    id: g
    property real value: 0          // 0..1
    property string icon: ""
    property string label: ""
    property color ring: "#d8d8d8"

    color: "#262626"

    Behavior on value { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }

    readonly property real r: Math.min(width, height) * 0.33
    readonly property real stroke: 4 * s

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: "#14ffffff"
            strokeWidth: g.stroke
            fillColor: "transparent"
            PathAngleArc {
                centerX: g.width / 2; centerY: g.height / 2
                radiusX: g.r; radiusY: g.r
                startAngle: 0; sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: g.ring
            strokeWidth: g.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: g.width / 2; centerY: g.height / 2
                radiusX: g.r; radiusY: g.r
                startAngle: -90; sweepAngle: 360 * Math.max(0.005, Math.min(1, g.value))
            }
        }
    }

    Text {
        anchors.centerIn: parent
        text: g.icon
        color: "#d0d0d0"
        font.family: "FiraCode Nerd Font Propo"
        font.pixelSize: 54 * g.s
    }
}
