#!/usr/bin/env bash
# Launch wlogout as a centered single row, sized to the focused monitor.
pkill -x wlogout && exit 0

read -r W H < <(hyprctl monitors -j | jq -r '.[] | select(.focused) |
  "\((.width / .scale) | floor) \((.height / .scale) | floor)"')

BTN_W=170 BTN_H=200 N=6
ROW_W=$((BTN_W * N))
LR=$(( (W - ROW_W) / 2 )); (( LR < 0 )) && LR=0
TB=$(( (H - BTN_H) / 2 ))

exec wlogout -b "$N" -c 0 -r 0 -L "$LR" -R "$LR" -T "$TB" -B "$TB" "$@"
