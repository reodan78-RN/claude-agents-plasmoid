#!/usr/bin/env python3
"""Optionaler Claude-Code-Statusline-Helper für das Plasmoid.

Claude Code übergibt der Statusline per stdin ein JSON, das (bei Abos) die Rate-Limits
enthält. Dieses Skript legt sie für das Plasmoid ab und gibt eine kurze Zeile aus.

Einrichtung in ~/.claude/settings.json:
  "statusLine": {"type": "command", "command": "python3 /PFAD/ZU/statusline_tap.py"}
"""
import json
import os
import sys
import time

CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "claude-agents-plasmoid")


def main():
    try:
        d = json.load(sys.stdin)
    except Exception:
        return
    rl = d.get("rate_limits") or {}
    line = ""
    if rl:
        out = {"ts": time.time()}
        for k in ("five_hour", "seven_day"):
            if rl.get(k):
                out[k] = {"used_percentage": rl[k].get("used_percentage", 0), "resets_at": rl[k].get("resets_at", 0)}
        try:
            os.makedirs(CACHE, exist_ok=True)
            tmp = os.path.join(CACHE, f"claude-rate-limits.{os.getpid()}.tmp")
            json.dump(out, open(tmp, "w"))
            os.replace(tmp, os.path.join(CACHE, "claude-rate-limits.json"))
        except OSError:
            pass
        fh = out.get("five_hour")
        if fh:
            line = f"5h {fh['used_percentage']:.0f}%"
    print(f"{(d.get('model') or {}).get('display_name', 'Claude')} {line}".strip())


main()
