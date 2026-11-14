#!/usr/bin/env bash
# Lock the session with Lucid's lock screen (~/.config/quickshell/lucidlock).
# When the full Lucid shell is the running bar it owns the lock already, so it is
# asked over IPC; otherwise ../lucid-lock.qml runs it as its own instance.
# The previous caelestia/pill lock is in ./old.

QS_DIR="$HOME/.config/quickshell"
# Lucid's power buttons call hyprctl with Lua; this shim handles Hyprland < 0.55.
export PATH="$HOME/.config/lucid/bin:$PATH"
ENTRY="$QS_DIR/lucid-lock.qml"

# Lucid shell running (launched as plain `quickshell`/`qs` from launch-shell.sh)
if qs -p "$QS_DIR" ipc call lock isLocked >/dev/null 2>&1; then
    qs -p "$QS_DIR" ipc call lock lock
    exit 0
fi

# Only one client can hold the session lock.
pgrep -f "qs -n -p $ENTRY\$" >/dev/null && exit 0
# Already locked with the qylock theme: leave that one up.
pgrep -f "quickshell-lockscreen/lock_shell.qml" >/dev/null && exit 0

# Lucid draws the wallpaper behind the frost and colours itself from the
# chosen Lucid theme (wallpaper colours by default).
"$HOME/.config/lucid/recolour.sh" >/dev/null 2>&1

# If the lock ever crashes, this lets a relaunch (from a TTY) take the lock back over:
#   hyprctl --instance 0 dispatch exec ~/.config/quickshell/lock/lock.sh
hyprctl keyword misc:allow_session_lock_restore 1 >/dev/null

# Keep the log outside /run so it survives a reboot after a stuck lock.
LOG="$HOME/.cache/qslock.log"
[ -f "$LOG" ] && mv -f "$LOG" "$LOG.old"
qs -n -p "$ENTRY" >"$LOG" 2>&1
