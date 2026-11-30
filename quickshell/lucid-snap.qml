//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray

// LucidShot (Lucid's snip overlay) on its own, for when the full Lucid shell is
// not the running bar. lucidshot/snap.sh starts it with `qs -n -d -p` on this
// file and then calls it over IPC; it stays resident (recording, preview card)
// until the bar switcher starts Lucid, which has its own copy.
// Wiring mirrors the Screenshot/SnapOverlay/ShotPreview block in shell.qml.

import "./lucidosd"
import "./lucidshot"
import QtQuick
import Quickshell
import Quickshell.Io
import qs

ShellRoot {
    // a fresh instance has no focused monitor until Hyprland sends a
    // focusedmon event, so snap.sh names it; the overlay keeps this screen
    // whenever Monitors.focusedScreen is still unknown
    IpcHandler {
        target: "snapscreen"

        function set(name: string): void {
            const s = Quickshell.screens.find((x) => x.name === name);
            if (s && !snapMod.open)
                snapMod.screen = s;
        }
    }

    Screenshot {
        id: screenshotMod

        shotPreview: shotPreviewMod
        onCaptured: snapMod.open = false
        onSaved: (file, kind) => {
            return shotPreviewMod.show(file, kind, screenshotMod.screen);
        }
        onTextResult: (status) => {
            snapMod.finishTextRead();
            if (status === "copied")
                toastMod.popup("copy", "Text copied", false);
            else if (status === "notool")
                toastMod.popup("alert", "Install tesseract to copy text", true);
            else
                toastMod.popup("alert", "No text found", true);
        }
        onColorResult: (value, hex, status) => {
            if (status === "notool") {
                toastMod.popup("alert", "Install hyprpicker to pick colours", true);
            } else if (status === "ok") {
                snapMod.open = false;
                if (hex === "")
                    toastMod.popup("copy", value, false);
                else
                    toastMod.popupSwatch(hex, value);
            }
        }
    }

    SnapOverlay {
        id: snapMod

        shotPreview: shotPreviewMod
        onFullscreenRequested: screenshotMod.captureFull(false, snapMod.freezePath)
        onRegionRequested: (x, y, w, h) => {
            return screenshotMod.captureRegion(x, y, w, h, false, snapMod.freezePath, snapMod.freezeScale);
        }
        onTextRequested: (x, y, w, h) => {
            return screenshotMod.copyText(x, y, w, h, snapMod.freezePath, snapMod.freezeScale);
        }
        onColorPickRequested: (format) => screenshotMod.pickColor(format)
        onRecordingSaved: (file) => {
            return screenshotMod.announce(file, "video");
        }
        onFreezeFailed: (why) => toastMod.popup("alert", "Couldn't capture the screen", true)
    }

    ShotPreview {
        id: shotPreviewMod
    }

    Toast {
        id: toastMod
    }
}
