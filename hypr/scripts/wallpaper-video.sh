#!/usr/bin/env bash
# wallpaper-video.sh — video wallpaper helper for wallpaper.sh (mpvpaper).
#   is-video FILE   exit 0 if FILE is a video wallpaper
#   frame FILE      print a cached still frame (PNG) used for awww + colour sync
#   start FILE      play FILE on every monitor (uses a cached 1080p H.264 copy)
#   stop            stop any running video wallpaper
#   restore         at login: resume the video if the current wallpaper is one
set -u

CACHE="$HOME/.cache/wallpaper-video"
CURRENT_FILE="$HOME/.cache/wallpaper-colors/current"
LOG="$CACHE/mpvpaper.log"
mkdir -p "$CACHE"

key() { printf '%s' "$1" | md5sum | cut -c1-16; }

is_video() {
    case "${1,,}" in *.mp4|*.webm|*.mkv|*.mov) return 0 ;; esac
    return 1
}

frame() {
    local src="$1" out
    out="$CACHE/$(key "$src").png"
    if [ ! -f "$out" ] || [ "$src" -nt "$out" ]; then
        ffmpeg -v error -y -ss 1 -i "$src" -frames:v 1 \
            -vf "scale='min(2560,iw)':-2" "$out" \
        || ffmpeg -v error -y -i "$src" -frames:v 1 -vf "scale='min(2560,iw)':-2" "$out"
    fi
    printf '%s\n' "$out"
}

# 4K HEVC decoded once per monitor is heavy; play a 1080p H.264 copy instead.
proxy() {
    local src="$1" out tmp
    out="$CACHE/$(key "$src").mp4"
    if [ ! -f "$out" ] || [ "$src" -nt "$out" ]; then
        tmp="$out.part.mp4"
        nice -n 10 ffmpeg -v error -y -i "$src" -an \
            -vf "scale=-2:'min(1080,ih)'" -c:v libx264 -preset veryfast -crf 20 \
            -pix_fmt yuv420p -movflags +faststart "$tmp" && mv -f "$tmp" "$out" \
        || { rm -f "$tmp"; printf '%s\n' "$src"; return; }
    fi
    printf '%s\n' "$out"
}

stop() { pkill -x mpvpaper 2>/dev/null; return 0; }

start() {
    local src="$1" play
    if ! command -v mpvpaper >/dev/null 2>&1; then
        echo "mpvpaper not installed; showing still frame only" >&2
        return 1
    fi
    play="$(proxy "$src")"
    # The user may have switched wallpapers while the proxy was encoding.
    [ "$(cat "$CURRENT_FILE" 2>/dev/null)" = "$src" ] || return 0
    stop
    sleep 0.2
    # -p: pause while the wallpaper is fully covered by windows.
    mpvpaper -f -p -o "no-audio loop hwdec=auto-safe panscan=1.0 really-quiet" \
        '*' "$play" >>"$LOG" 2>&1
}

case "${1:-}" in
    is-video) is_video "${2:-}" ;;
    frame)    frame "$2" ;;
    start)    start "$2" ;;
    stop)     stop ;;
    restore)
        cur="$(cat "$CURRENT_FILE" 2>/dev/null)"
        [ -f "$cur" ] && is_video "$cur" && start "$cur"
        ;;
    *) echo "usage: $0 is-video|frame|start FILE | stop | restore" >&2; exit 2 ;;
esac
