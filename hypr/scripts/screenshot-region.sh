#!/usr/bin/env bash
# Region screenshot that never crosses monitors.
# The screen is captured *before* slurp opens (slurp grabs keyboard focus,
# which closes open popups/dropdowns), then frozen with hyprpicker while you
# select, so popups/menus stay visible and end up in the shot.
# The selection is clamped to the single monitor it overlaps most and cropped
# from that monitor's pre-captured frame, then saved and copied (like hyprshot).
set -euo pipefail

outdir="${1:-$HOME/Pictures/Screenshots}"
mkdir -p "$outdir"

tmp=$(mktemp -d)
freeze_pid=
# Drop the hyprpicker freeze, then poke the pointer in place: Hyprland keeps
# showing hyprpicker's crosshair until the next pointer event otherwise.
unfreeze() {
    [ -n "$freeze_pid" ] || return 0
    kill "$freeze_pid" 2>/dev/null || true
    wait "$freeze_pid" 2>/dev/null || true
    freeze_pid=
    for _ in $(seq 20); do
        [ "$(hyprctl layers -j | jq '[.. | .namespace? | select(. == "hyprpicker")] | length')" = 0 ] && break
        sleep 0.01
    done
    local px py
    read -r px py < <(hyprctl cursorpos | tr -d ,)
    hyprctl dispatch movecursor "$px" "$py" >/dev/null
}
cleanup() {
    unfreeze || true
    rm -rf "$tmp"
}
trap cleanup EXIT

mons=$(hyprctl monitors -j)

# 1) Grab every output right now, while popups are still open.
while read -r name; do
    grim -t ppm -o "$name" "$tmp/$name.ppm" &
done < <(jq -r '.[].name' <<<"$mons")
wait

# 2) Freeze the display so the selection happens over the captured frame.
if command -v hyprpicker >/dev/null; then
    hyprpicker -r -z -d -q >/dev/null 2>&1 &
    freeze_pid=$!
    # Wait until hyprpicker's freeze layer is mapped on every monitor, so
    # slurp maps *above* it. Otherwise the first click lands on hyprpicker
    # (which picks a colour and exits) and you have to drag twice.
    nmon=$(jq length <<<"$mons")
    for _ in $(seq 30); do       # ~0.5s max
        n=$(hyprctl layers -j | jq '[.. | .namespace? | select(. == "hyprpicker")] | length')
        [ "$n" -ge "$nmon" ] && break
        sleep 0.01
    done
    sleep 0.03
fi

# 3) Select. The patched slurp (~/.local/src/slurp, pointer-constraints patch)
# asks the compositor to confine the cursor to the monitor it starts on, so it
# physically can't leave that screen (Windows-snip style, no warping).
slurp_bin=$HOME/.local/src/slurp/build/slurp
[ -x "$slurp_bin" ] || slurp_bin=slurp
sel=$("$slurp_bin" -d) || exit 0     # Esc / cancel -> do nothing
unfreeze
read -r sx sy sw sh < <(sed -E 's/[,x]/ /g' <<<"$sel")

# Monitor rects in logical (compositor) coordinates, rotated sizes respected.
read -r mname mx my mscale gx gy gw gh < <(jq -r --argjson sx "$sx" --argjson sy "$sy" \
                                   --argjson sw "$sw" --argjson sh "$sh" '
  def lw: (if (.transform % 2) == 1 then .height else .width end) / .scale | floor;
  def lh: (if (.transform % 2) == 1 then .width else .height end) / .scale | floor;
  map({name, x, y, scale, w: lw, h: lh}
      | . + { ix0: ([.x, $sx] | max), iy0: ([.y, $sy] | max),
              ix1: ([.x + .w, $sx + $sw] | min), iy1: ([.y + .h, $sy + $sh] | min) }
      | . + { area: ((([.ix1 - .ix0, 0] | max)) * (([.iy1 - .iy0, 0] | max))) })
  | max_by(.area)
  | select(.area > 0)
  | "\(.name) \(.x) \(.y) \(.scale) \(.ix0) \(.iy0) \(.ix1 - .ix0) \(.iy1 - .iy0)"' <<<"$mons") || exit 1

[ -n "${gw:-}" ] || exit 1

file="$outdir/$(date +'%Y-%m-%d-%H%M%S_hyprshot.png')"
src="$tmp/$mname.ppm"
if [ -s "$src" ]; then
    # Logical -> physical pixels within that monitor's frame.
    crop=$(awk -v x="$gx" -v y="$gy" -v w="$gw" -v h="$gh" -v mx="$mx" -v my="$my" -v s="$mscale" \
        'BEGIN { printf "%dx%d+%d+%d", w*s+0.5, h*s+0.5, (x-mx)*s+0.5, (y-my)*s+0.5 }')
    magick "$src" -crop "$crop" +repage -define png:compression-level=1 "$file"
else
    kill "$freeze_pid" 2>/dev/null || true
    grim -l 1 -g "$gx,$gy ${gw}x$gh" "$file"
fi
wl-copy --type image/png < "$file"
notify-send "Screenshot saved" "Image saved in <i>$file</i> and copied to the clipboard." \
    -t 5000 -i "$file" -a Hyprshot
