//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray

// Lucid's lock screen on its own, for when the full Lucid shell is not the
// running bar. lock/lock.sh starts it with `qs -p` on this file; it locks at
// once and quits after the unlock animation has played out.

import "./lucidlock"
import QtQuick
import Quickshell
import qs

ShellRoot {
    id: root

    property bool wasLocked: false

    Lock {}

    Connections {
        target: Lockscreen
        function onLockedChanged() {
            if (Lockscreen.locked)
                root.wasLocked = true;
            else if (root.wasLocked)
                // after Lockscreen's own 400ms xray restore
                quitTimer.start();
        }
    }

    Timer {
        id: quitTimer
        interval: 700
        onTriggered: Qt.quit()
    }

    Component.onCompleted: {
        // the stack the old lock and hyprlock already use on this machine
        Lockscreen.pamConfig = "hyprlock";
        Lockscreen.lock(0);
    }
}
