#!/usr/bin/env bash
set -euo pipefail

THEME="$HOME/.config/rofi/powermenu.rasi"
THEME_SYNC="$HOME/.config/hypr/scripts/rofi-wallpaper-theme.py"
LOCKER="$HOME/.local/share/quickshell-lockscreen/lock.sh"

if [ -x "$THEME_SYNC" ]; then
    python3 "$THEME_SYNC" >/dev/null 2>&1 || true
fi

SHUTDOWN="󰐥"
REBOOT="󰜉"
LOCK="󰌾"
LOGOUT="󰍃"
HIBERNATE="󰤾"
SUSPEND="󰤄"

choice="$(
    printf '%s\n' "$SHUTDOWN" "$REBOOT" "$LOCK" "$LOGOUT" "$HIBERNATE" "$SUSPEND" \
        | rofi -dmenu -i -no-custom -selected-row 2 -theme "$THEME" -p "Power" || true
)"

[ -z "${choice:-}" ] && exit 0

confirm() {
    # Same pill: the chosen action's icon on top, then confirm / cancel.
    local icon="$1"
    local answer

    answer="$(
        printf '%s\n%s\n' "󰄬" "󰅖" \
            | rofi -dmenu -i -no-custom -selected-row 0 -format i -theme "$THEME" \
                -theme-str 'mainbox { children: [ "inputbar", "listview" ]; } listview { lines: 2; }' \
                -p "$icon" || true
    )"

    [ "$answer" = "0" ]
}

lock_screen() {
    if [ -x "$LOCKER" ]; then
        "$LOCKER"
    elif command -v hyprlock >/dev/null 2>&1; then
        hyprlock
    else
        loginctl lock-session
    fi
}

case "$choice" in
    "$LOCK")
        lock_screen
        ;;
    "$SUSPEND")
        confirm "$SUSPEND" && systemctl suspend
        ;;
    "$LOGOUT")
        confirm "$LOGOUT" && hyprctl dispatch exit
        ;;
    "$HIBERNATE")
        confirm "$HIBERNATE" && systemctl hibernate
        ;;
    "$REBOOT")
        confirm "$REBOOT" && systemctl reboot
        ;;
    "$SHUTDOWN")
        confirm "$SHUTDOWN" && systemctl poweroff
        ;;
esac
