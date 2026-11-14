#!/usr/bin/env python3
"""Record desktop notifications for the lock screen's notification card.

swaync owns org.freedesktop.Notifications, so the lock can't be the server.
Instead this watches Notify calls with `busctl monitor` and keeps the most
recent ones in ~/.cache/lock-notifs.json, which lock/shell.qml watches.
"""

import json
import os
import subprocess

CACHE = os.path.expanduser("~/.cache/lock-notifs.json")
KEEP = 20

try:
    with open(CACHE) as f:
        notifs = json.load(f)
except (OSError, ValueError):
    notifs = []

mon = subprocess.Popen(
    ["busctl", "--user", "monitor", "--json=short",
     "--match", "type='method_call',interface='org.freedesktop.Notifications',member='Notify'"],
    stdout=subprocess.PIPE, text=True,
)

for line in mon.stdout:
    try:
        msg = json.loads(line)
        app, _rid, icon, summary, body = msg["payload"]["data"][:5]
    except (ValueError, KeyError, TypeError):
        continue
    notifs.insert(0, {
        "app": app or "unknown",
        "icon": icon,
        "summary": summary,
        "body": body,
        "time": msg.get("timestamp-realtime", 0) // 1_000_000,
    })
    del notifs[KEEP:]
    tmp = CACHE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(notifs, f)
    os.replace(tmp, CACHE)
