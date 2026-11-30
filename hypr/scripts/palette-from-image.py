#!/usr/bin/env python3
"""Wallpaper -> terminal palette using ONLY hues that exist in the image (2026-11-22).

matugen/Material You rotates the source hue to invent a "tertiary" accent (pink/purple on
a navy wallpaper); wallust over-saturates. This finds the real hue peaks in OKLCH space,
then places them at fixed, muted lightness/chroma so the result is dark, calm and
matches the wallpaper. Writes pywal-format ~/.cache/wal/colors.json.

usage: palette-from-image.py IMAGE [OUT.json]    tune: MAX_C / MIN_SHARE below
"""
import json, math, sys
from pathlib import Path
import numpy as np
from PIL import Image

MAX_C = 0.10       # chroma cap for accents (lower = more mono)
MIN_SHARE = 0.03   # a hue must cover >=3% of the colourful pixels to be used
GRAY_FRAC = 0.04   # under 4% colourful pixels -> treat wallpaper as grayscale


def srgb_to_oklab(rgb):
    c = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    M1 = np.array([[0.4122214708, 0.5363325363, 0.0514459929],
                   [0.2119034982, 0.6806995451, 0.1073969566],
                   [0.0883024619, 0.2817188376, 0.6299787005]])
    M2 = np.array([[0.2104542553, 0.7936177850, -0.0040720420],
                   [1.9779984951, -2.4285922050, 0.4505937099],
                   [0.0259040371, 0.7827717662, -0.8086757660]])
    return np.cbrt(c @ M1.T) @ M2.T


def oklch_to_hex(L, C, h):
    """OKLCH -> hex, shrinking chroma until it fits in sRGB."""
    for _ in range(40):
        a, b = C * math.cos(math.radians(h)), C * math.sin(math.radians(h))
        l_ = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3
        m_ = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3
        s_ = (L - 0.0894841775 * a - 1.2914855480 * b) ** 3
        rgb = [4.0767416621 * l_ - 3.3077115913 * m_ + 0.2309699292 * s_,
               -1.2684380046 * l_ + 2.6097574011 * m_ - 0.3413193965 * s_,
               -0.0041960863 * l_ - 0.7034186147 * m_ + 1.7076147010 * s_]
        if all(-1e-4 <= x <= 1.0001 for x in rgb):
            break
        C *= 0.9
    out = []
    for x in rgb:
        x = min(max(x, 0.0), 1.0)
        x = 12.92 * x if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055
        out.append(round(x * 255))
    return "#%02x%02x%02x" % tuple(out)


def hue_peaks(lab):
    C = np.hypot(lab[:, 1], lab[:, 2])
    H = np.degrees(np.arctan2(lab[:, 2], lab[:, 1])) % 360
    colourful = C > 0.025
    if colourful.mean() < GRAY_FRAC:
        return [], 0.0
    C, H = C[colourful], H[colourful]
    hist, _ = np.histogram(H, bins=72, range=(0, 360), weights=C)  # 5° bins
    k = np.array([1, 2, 3, 2, 1], float)
    smooth = np.convolve(np.r_[hist[-2:], hist, hist[:2]], k / k.sum(), "valid")
    total = smooth.sum()
    peaks = []
    for i in np.argsort(smooth)[::-1]:
        hue = i * 5 + 2.5
        if smooth[i] / total < MIN_SHARE / 6:
            break
        if any(min(abs(hue - p), 360 - abs(hue - p)) < 30 for p, _, _ in peaks):
            continue
        win = np.minimum(abs(H - hue), 360 - abs(H - hue)) < 15
        share = C[win].sum() / C.sum()
        if share < MIN_SHARE:
            continue
        # circular mean hue + typical chroma of that hue family
        mh = math.degrees(math.atan2(np.sin(np.radians(H[win])).mean(),
                                     np.cos(np.radians(H[win])).mean())) % 360
        peaks.append((mh, share, float(np.percentile(C[win], 75))))
        if len(peaks) == 6:
            break
    return peaks, float(colourful.mean())


def build(img_path):
    img = Image.open(img_path).convert("RGB")
    img.thumbnail((200, 200))
    lab = srgb_to_oklab(np.asarray(img, np.float64).reshape(-1, 3) / 255)
    peaks, _ = hue_peaks(lab)

    if not peaks:  # grayscale wallpaper: neutral greys only
        base_h, tint = 250.0, 0.0
        acc = [(250.0, 0.0)] * 6
    else:
        base_h, tint = peaks[0][0], 0.012
        acc = [(h, min(max(c, 0.04), MAX_C)) for h, _, c in peaks]

    def pick(i):  # cycle through the real hues if there are fewer than needed
        return acc[i % len(acc)]

    # slot -> (which hue, lightness). color4 = main accent (Hyprland active border),
    # color6 = second accent (border gradient), color1 = dim (inactive border).
    layout = {1: (0, 0.42), 2: (1, 0.60), 3: (2, 0.68), 4: (0, 0.66), 5: (3, 0.72), 6: (1, 0.74)}
    colors = {}
    for slot, (idx, L) in layout.items():
        h, c = pick(idx)
        if slot == 1:
            c *= 0.7
        colors[f"color{slot}"] = oklch_to_hex(L, c, h)
        colors[f"color{slot + 8}"] = oklch_to_hex(min(L + 0.12, 0.88), c * 0.9, h)

    colors["color0"] = oklch_to_hex(0.30, tint * 1.3, base_h)
    colors["color8"] = oklch_to_hex(0.58, tint * 1.3, base_h)
    colors["color7"] = colors["color15"] = oklch_to_hex(0.92, tint * 0.6, base_h)
    bg = oklch_to_hex(0.18, tint, base_h)
    fg = oklch_to_hex(0.94, tint * 0.5, base_h)
    return {
        "wallpaper": str(img_path),
        "alpha": "100",
        "special": {"background": bg, "foreground": fg, "cursor": fg},
        "colors": {f"color{i}": colors[f"color{i}"] for i in range(16)},
    }, peaks


if __name__ == "__main__":
    pal, peaks = build(sys.argv[1])
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else Path.home() / ".cache/wal/colors.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(pal, indent=4))
    print("hues:", ", ".join(f"{h:.0f}°({s:.0%})" for h, s, _ in peaks) or "grayscale", file=sys.stderr)
