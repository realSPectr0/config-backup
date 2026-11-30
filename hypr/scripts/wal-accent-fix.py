#!/usr/bin/env python3
"""Post-process wallust's ~/.cache/wal/colors.json (added 2026-11-20).

1. Hue snap: any accent (color1-6, 9-14) whose hue isn't actually in the
   wallpaper gets rotated to the nearest hue that is (kills invented greens).
2. Main accent (color4/color12, used by Hyprland borders, bars, rofi) comes from
   matugen's primary hue -- it always finds the hero colour -- but with the
   saturation pushed back up so it's bold, not Material-pastel.
3. Grayscale wallpapers: keep wallust's grays, accent = $WAL_GRAY_ACCENT.

usage: wal-accent-fix.py <thumb.png> [colors.json]
"""
import colorsys, json, os, subprocess, sys, warnings
warnings.filterwarnings("ignore")
from PIL import Image

GRAY_ACCENT = os.environ.get("WAL_GRAY_ACCENT", "#c9ced6")
MIN_SHARE = 0.02     # a hue must cover >=2% of coloured pixels to count as "present"
MAX_DRIFT = 25       # degrees an accent may sit away from a present hue

thumb = sys.argv[1]
path = sys.argv[2] if len(sys.argv) > 2 else os.path.expanduser("~/.cache/wal/colors.json")

def hex2hls(h):
    h = h.lstrip("#"); return colorsys.rgb_to_hls(*(int(h[i:i+2], 16) / 255 for i in (0, 2, 4)))

def hls2hex(h, l, s):
    return "#" + "".join(f"{round(max(0, min(1, v)) * 255):02X}" for v in colorsys.hls_to_rgb(h % 1, l, s))

def hue_dist(a, b):
    d = abs(a - b) % 360; return min(d, 360 - d)

# chroma-weighted hue histogram, 10-degree bins
bins = [0.0] * 36
img = Image.open(thumb).convert("RGB")
for r, g, b in img.getdata():
    c = max(r, g, b) - min(r, g, b)
    if c > 12:
        bins[int(colorsys.rgb_to_hls(r / 255, g / 255, b / 255)[0] * 36) % 36] += c
total = sum(bins)

d = json.load(open(path)); cols = d["colors"]
accents = [f"color{i}" for i in (*range(1, 7), *range(9, 15))]

if total == 0:  # grayscale wallpaper
    cols["color4"] = cols["color12"] = GRAY_ACCENT.upper()
else:
    present = [i * 10 + 5 for i, v in enumerate(bins) if v / total >= MIN_SHARE]
    for k in accents:
        h, l, s = hex2hls(cols[k]); deg = h * 360
        near = min(present, key=lambda p: hue_dist(p, deg))
        if s > 0.08 and hue_dist(near, deg) > MAX_DRIFT:
            cols[k] = hls2hex(near / 360, l, s)
    try:
        out = subprocess.run(["matugen", "image", thumb, "-m", "dark", "--dry-run", "-j", "hex", "-q",
                              "--prefer", "saturation"], capture_output=True, text=True, timeout=20).stdout
        h, _, s = hex2hls(json.loads(out)["colors"]["primary"]["dark"]["color"])
        cols["color4"] = hls2hex(h, 0.62, max(s, 0.70))
        cols["color12"] = hls2hex(h, 0.74, max(s, 0.70))
    except Exception as e:
        print(f"matugen accent skipped: {e}", file=sys.stderr)

json.dump(d, open(path, "w"), indent=4)
