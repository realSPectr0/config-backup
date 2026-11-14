pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

// Lucid's Hyprland.dispatch() calls use the Lua dispatchers (hl.dsp.*) that
// only exist from Hyprland 0.55. Those go through ~/.config/lucid/bin/hyprctl,
// which turns them into classic dispatchers on older Hyprland and passes them
// straight through on newer. Anything else goes over the socket as before.
Singleton {
    readonly property string shim: Quickshell.env("HOME") + "/.config/lucid/bin/hyprctl"

    function dispatch(request) {
        if (String(request).indexOf("hl.dsp.") === 0)
            Quickshell.execDetached([shim, "dispatch", request]);
        else
            Hyprland.dispatch(request);
    }
}
