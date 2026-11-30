#!/usr/bin/env bash
# wallpaper.sh — switch wallpaper with awww + smart matugen color sync

WALLDIR="$HOME/Pictures/Wallpapers"
CURRENT_FILE="$HOME/.cache/wallpaper-colors/current"
COLORS_JSON="$HOME/.cache/wal/colors.json"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

if [ -z "${WAYLAND_DISPLAY:-}" ]; then
    WAYLAND_DISPLAY="$(
        find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name 'wayland-*' ! -name '*awww*' 2>/dev/null \
            | xargs -r -n1 basename \
            | sort \
            | head -n1
    )"
    [ -n "$WAYLAND_DISPLAY" ] && export WAYLAND_DISPLAY
fi

export XDG_RUNTIME_DIR

mkdir -p "$(dirname "$CURRENT_FILE")" "$HOME/.cache/wal"

mapfile -t WALLS < <(find "$WALLDIR" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.gif' -o -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' \) | sort)
[ ${#WALLS[@]} -eq 0 ] && exit 1

pick_wallpaper() {
    local current=""; [ -f "$CURRENT_FILE" ] && current=$(cat "$CURRENT_FILE")
    case "${1:-}" in
        --next) local idx=0; for i in "${!WALLS[@]}"; do [ "${WALLS[$i]}" = "$current" ] && idx=$((i+1)) && break; done
                [ $idx -ge ${#WALLS[@]} ] && idx=0; echo "${WALLS[$idx]}" ;;
        --prev) local idx=$((${#WALLS[@]}-1)); for i in "${!WALLS[@]}"; do [ "${WALLS[$i]}" = "$current" ] && idx=$((i-1)) && break; done
                [ $idx -lt 0 ] && idx=$((${#WALLS[@]}-1)); echo "${WALLS[$idx]}" ;;
        "") local pick="$current" n=0; while [ "$pick" = "$current" ] && [ $n -lt 20 ]; do
                pick="${WALLS[$((RANDOM % ${#WALLS[@]}))]}"; n=$((n+1)); done; echo "$pick" ;;
        *) echo "$1" ;;
    esac
}

WALLPAPER=$(pick_wallpaper "$1")
[ ! -f "$WALLPAPER" ] && exit 1
echo "$WALLPAPER" > "$CURRENT_FILE"

# Video wallpapers: awww shows a still frame (also used for colour sync) and
# mpvpaper plays the video on top. Images stop any running video.
VIDEO_HELPER="$SCRIPT_DIR/wallpaper-video.sh"
IMG="$WALLPAPER"
IS_VIDEO=0
if "$VIDEO_HELPER" is-video "$WALLPAPER"; then
    IS_VIDEO=1
    IMG="$("$VIDEO_HELPER" frame "$WALLPAPER")"
    [ -f "$IMG" ] || { echo "Could not extract a frame from $WALLPAPER" >&2; exit 1; }
else
    "$VIDEO_HELPER" stop
fi

# awww
if ! awww query >/dev/null 2>&1; then
    pkill -x awww-daemon >/dev/null 2>&1 || true
    awww-daemon >/dev/null 2>&1 &
    sleep 0.5
    if ! awww query >/dev/null 2>&1; then
        echo "awww daemon is not reachable on ${WAYLAND_DISPLAY:-unknown-display}" >&2
        exit 1
    fi
fi
resize_mode="crop"

if ! awww img "$IMG" --resize "$resize_mode" --transition-type grow --transition-pos 0.5,0.9 --transition-duration 2 --transition-fps 60; then
    echo "Failed to apply wallpaper with awww" >&2
    exit 1
fi

[ "$IS_VIDEO" = 1 ] && setsid -f "$VIDEO_HELPER" start "$WALLPAPER" >/dev/null 2>&1

# Generate colors with wallust (~/.config/wallust). Switched from matugen-smart.py
# on 2026-11-16: matugen's Material palettes came out pastel/dark with invented
# hues. To revert: swap these lines back (backup: wallpaper.sh.pre-wallust).
# python3 "$SCRIPT_DIR/matugen-smart.py" "$IMG"
# wallust's kmeans backend reads every pixel (15s+ on a 2.5K image), so feed it a
# cached 480px thumbnail instead (~1s, same palette).
THUMB_DIR="$HOME/.cache/wallust-thumbs"
mkdir -p "$THUMB_DIR"
THUMB="$THUMB_DIR/$(printf '%s' "$IMG" | md5sum | cut -c1-16).png"
if [ ! -f "$THUMB" ] || [ "$IMG" -nt "$THUMB" ]; then
    python3 -c "import sys;from PIL import Image;i=Image.open(sys.argv[1]).convert('RGB');i.thumbnail((480,480));i.save(sys.argv[2])" "$IMG" "$THUMB" 2>/dev/null || THUMB="$IMG"
fi
# Grayscale/B&W wallpapers: kmeans errors "Not enough colors!" (-> matugen invents
# blue/purple) and saturation=40 turns tint noise green/purple, so use a no-saturation
# fastresize config when the image has essentially no chroma.
WALLUST_CFG=()
if python3 -W ignore -c "import sys;from PIL import Image;p=Image.open(sys.argv[1]).convert('RGB').getdata();c=sorted(max(x)-min(x) for x in p);sys.exit(0 if c[int(len(c)*.95)]<8 else 1)" "$THUMB" 2>/dev/null; then
    WALLUST_CFG=(-C "$HOME/.config/wallust/wallust-gray.toml")
fi
# 2026-11-22: palette-from-image.py = real wallpaper hues only, muted (matugen invented pink/purple). matugen = fallback.
python3 "$SCRIPT_DIR/palette-from-image.py" "$THUMB" "$COLORS_JSON" || python3 "$SCRIPT_DIR/matugen-smart.py" "$THUMB"
# Hybrid (2026-11-20): snap invented hues back to ones in the image + bold matugen
# accent in color4/12. Revert: delete this line (backup: wallpaper.sh.pre-accentfix).
# python3 "$SCRIPT_DIR/wal-accent-fix.py" "$THUMB" "$COLORS_JSON" || true  # wallust-only fix
# point colors.json's "wallpaper" at the real image, not the thumbnail
python3 -c "import json,sys;p=sys.argv[1];d=json.load(open(p));d['wallpaper']=sys.argv[2];json.dump(d,open(p,'w'),indent=4)" "$COLORS_JSON" "$IMG" 2>/dev/null || true

# Regenerate Pywal-compatible outputs from the same palette. This keeps Kitty,
# legacy Rofi themes, shell colors, and other Pywal consumers in sync.
if command -v wal >/dev/null 2>&1; then
    wal --theme "$COLORS_JSON" -n >/dev/null 2>&1 || true
fi
bash "$HOME/.config/caffyne-shell/scripts/reload-kitty.sh"

# Waybar themes that @import ~/.cache/wal/colors-waybar.css only pick up the
# new palette on a style reload.
pkill -USR2 -x waybar 2>/dev/null || true

python3 "$SCRIPT_DIR/rofi-wallpaper-theme.py" "$IMG" >/dev/null 2>&1 || true

# Keep Cava on the same primary -> accent gradient as the Hyprland border.
if python3 "$SCRIPT_DIR/cava-wallpaper-theme.py" >/dev/null 2>&1; then
    pkill -USR2 -x cava 2>/dev/null || true
fi

# Generate Luminary quickshell bar colors
python3 "$SCRIPT_DIR/qs-matugen-colors.py" "$IMG" &>/dev/null &

# Keep Obsidian's Live Background and Matugen palette in sync.
OBSIDIAN_SYNC="$HOME/obsidian-vault/.obsidian/desktop-wallpaper/sync.py"
[ -x "$OBSIDIAN_SYNC" ] && "$OBSIDIAN_SYNC" "$IMG" "$IMG" image &>/dev/null &

# Derive quickshell bar theme from updated wal colors
python3 "$HOME/.config/quickshell/bar/derive-theme.py" &>/dev/null &

# Update hyprland borders
eval "$(python3 -c "
import json
d = json.load(open('$COLORS_JSON'))
c = d['colors']
print(f'C4={c[\"color4\"].lstrip(\"#\")}')
print(f'C5={c[\"color6\"].lstrip(\"#\")}')
print(f'C8={c[\"color1\"].lstrip(\"#\")}')
")"
GRAPHICS_CONF="$HOME/.config/hypr/modules/looknfeel.conf"
if [ -n "$C4" ] && [ -f "$GRAPHICS_CONF" ]; then
    sed -i \
        -e "s/col\.active_border = .*/col.active_border = rgba(${C4}ee) rgba(${C5}ee) 45deg/" \
        -e "s/col\.inactive_border = .*/col.inactive_border = rgba(${C8}aa)/" \
        "$GRAPHICS_CONF"
    hyprctl reload 2>/dev/null
fi

# Sync Tauon theme
bash ~/tauon/sync-theme.sh 2>/dev/null

# Sync swaync colors
# PHNexus swaync style in use; regenerating would overwrite it
# bash "$SCRIPT_DIR/swaync-colors.sh" 2>/dev/null
# Lucid's own recolour (scheme-tonal-spot) disabled 2026-11-16: it ran last and
# overrode the Hyprland borders. Only the matugen-smart palette above is used now.
# [ -x "$HOME/.config/lucid/recolour.sh" ] && "$HOME/.config/lucid/recolour.sh" "$IMG" &>/dev/null &
# Lucid shell + lock get the same matugen-smart palette as everything else.
python3 "$SCRIPT_DIR/lucid-from-wal.py" &>/dev/null &

echo "Wallpaper: $(basename "$WALLPAPER")"
