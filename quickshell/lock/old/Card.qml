import QtQuick

// Rounded tile used for every panel section.
Rectangle {
    property real s: 1
    radius: 18 * s
    color: "#1f1f1f"
    border.width: 1
    border.color: "#0affffff"
    clip: true
}
