#!/usr/bin/env bash
# Lucid's wallpaper picker calls this. Hand it to the normal wallpaper.sh so the
# usual awww transition and colour syncs run; wallpaper.sh recolours Lucid at the end.
# (WALL_DEMO is Lucid's transition preview: nothing to do here.)
[ -n "${WALL_DEMO:-}" ] && exit 0
[ -f "${1:-}" ] || exit 1
exec "$HOME/.config/hypr/scripts/wallpaper.sh" "$1"
