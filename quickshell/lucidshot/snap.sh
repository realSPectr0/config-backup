#!/usr/bin/env bash
# Open LucidShot whatever bar is running.  Usage: snap.sh [open|toggle|text|color|video|close|...]
# Full Lucid shell up -> ask it; otherwise use (starting if needed) the
# standalone ../lucid-snap.qml instance.
CMD="${1:-open}"
QS_DIR="$HOME/.config/quickshell"
ENTRY="$QS_DIR/lucid-snap.qml"
export PATH="$HOME/.config/lucid/bin:$PATH"

if qs -p "$QS_DIR" ipc show 2>/dev/null | grep -q 'target snap'; then
    exec qs -p "$QS_DIR" ipc call snap "$CMD"
fi

if ! qs -p "$ENTRY" ipc call snap status >/dev/null 2>&1; then
    [ "$CMD" = close ] && exit 0
    "$HOME/.config/lucid/recolour.sh" >/dev/null 2>&1
    qs -n -d -p "$ENTRY" >/dev/null 2>&1
    for _ in $(seq 50); do
        qs -p "$ENTRY" ipc call snap status >/dev/null 2>&1 && break
        sleep 0.05
    done
fi
MON=$(hyprctl -j monitors 2>/dev/null | jq -r '.[] | select(.focused) | .name' 2>/dev/null)
[ -n "$MON" ] && qs -p "$ENTRY" ipc call snapscreen set "$MON" >/dev/null 2>&1
exec qs -p "$ENTRY" ipc call snap "$CMD"
