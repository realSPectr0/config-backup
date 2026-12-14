#!/usr/bin/env bash
# Esc closes the swaync panel and the focused quickshell Settings window.
# Bound with bindn, so the key still reaches the focused app.
swaync-client -cp -sw >/dev/null 2>&1
if hyprctl activewindow -j | jq -e '.class == "org.quickshell" and .title == "Settings"' >/dev/null; then
    "$HOME/.local/bin/settings" hide >/dev/null 2>&1
fi
# Lucid Skydive: Escape twice within half a second stops a running session.
F="${XDG_RUNTIME_DIR:-/tmp}/lucid-skydive"
if [ -e "$F" ]; then
    now=$(date +%s%3N); last=$(cat "$F.esc" 2>/dev/null || echo 0); echo "$now" > "$F.esc"
    [ $((now - last)) -lt 500 ] && "$HOME/.local/bin/lucid" --skydive-stop >/dev/null 2>&1 &
fi
