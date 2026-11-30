#!/usr/bin/env python3
"""Feed the Lucid shell/lock the SAME palette matugen-smart.py made for the rest
of the desktop, instead of Lucid's own matugen run (recolour.sh, disabled).

Reads  ~/.cache/wal/colors.json        (matugen-smart output, M3 roles in slots)
Writes ~/.cache/quickshell/matugen.json (the 36 roles Lucid's Theme.qml watches)

Roles matugen-smart already has are copied verbatim; lucid_palette only fills the
ones it doesn't keep (surface ladder, on_* roles, error, outline...).
"""
import json, os, sys

HOME = os.path.expanduser('~')
sys.path.insert(0, f'{HOME}/.config/lucid')
from lucid_palette import build_palette

src = json.load(open(f'{HOME}/.cache/wal/colors.json'))
s, c = src['special'], src['colors']

# slot -> role mapping, mirrors build_palette() in matugen-smart.py
exact = {
    'surface': s['background'],
    'on_surface': s['foreground'],
    'primary_container': c['color1'],
    'secondary_container': c['color2'],
    'tertiary_container': c['color3'],
    'on_surface_variant': c['color8'],
    'primary': c['color9'],
    'secondary': c['color10'],
    'tertiary': c['color11'],
    'on_primary_container': c['color14'],
}

pal = build_palette(
    s['background'], s['foreground'],
    [c[f'color{i}'] for i in (1, 2, 3, 9, 10, 11)],
    hints={k: exact[k] for k in ('primary', 'secondary', 'tertiary')},
)
pal.update(exact)
pal['source_color'] = exact['primary']
pal['surface_tint'] = exact['primary']

out = f'{HOME}/.cache/quickshell/matugen.json'
os.makedirs(os.path.dirname(out), exist_ok=True)
with open(out + '.tmp', 'w') as f:
    json.dump(pal, f, indent=2)
os.replace(out + '.tmp', out)
print(f"lucid <- wal: primary {pal['primary']} surface {pal['surface']}")
