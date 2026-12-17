#!/usr/bin/env python3
"""Codex-Sessions und Codex-/Claude-Quota für das Plasmoid.

Codex schreibt jede Session als Rollout-Datei nach ~/.codex/sessions/JJJJ/MM/TT/.
Darin stehen neben den Tool-Aufrufen auch die Rate-Limit-Stände (token_count-Events).
Alles bleibt lokal; es werden keine Tokens oder Netzwerkzugriffe verwendet.
"""
import calendar
import glob
import json
import os
import re
import subprocess
import time

HOME = os.path.expanduser("~")
CODEX = os.path.join(HOME, ".codex")
CACHE_DIR = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.join(HOME, ".cache")), "claude-agents-plasmoid")
CACHE_VERSION = 2
CLAUDE_QUOTA_FILE = os.path.join(CACHE_DIR, "claude-rate-limits.json")
SHOW_WINDOW = 3 * 3600  # Sessions, die länger still sind, werden nicht angezeigt


def short(s, n=90):
    s = " ".join(str(s).split())
    return s if len(s) <= n else s[: n - 1] + "…"


def codex_running():
    try:
        out = subprocess.run(["pgrep", "-f", r"user-data-dir=\S*/\.config/Codex|codex (app-server|exec|resume)"],
                             capture_output=True, timeout=2)
        return out.returncode == 0
    except Exception:
        return False


def classify_command(cmd):
    c = cmd.strip()
    first = re.split(r"[\s|;&]+", c, maxsplit=1)[0] if c else ""
    if first in ("rg", "grep", "find", "fd", "ag"):
        return "search", "Sucht: " + short(c, 70)
    if first in ("cat", "sed", "head", "tail", "ls", "nl", "wc", "stat", "tree", "less"):
        return "read", "Liest: " + short(c, 70)
    return "shell", "Shell: " + short(c, 70)


def describe_exec(js):
    """Aus dem JavaScript-Block eines exec-Aufrufs die erste Tool-Nutzung ableiten."""
    m = re.search(r"tools\.(\w+)\(", js)
    if not m:
        return "tool", "Orchestriert Werkzeuge"
    name = m.group(1)
    if name == "exec_command":
        cm = re.search(r"cmd:\s*(?:\"((?:[^\"\\]|\\.)*)\"|`([^`]*)`|'([^']*)')", js)
        cmd = next((g for g in (cm.groups() if cm else ()) if g), "")
        return classify_command(cmd.replace("\\n", " ").replace('\\"', '"'))
    if name == "apply_patch":
        f = re.search(r"\*\*\* (?:Update|Add|Delete) File: (\S+)", js)
        return "write", "Ändert " + os.path.basename(f.group(1)) if f else "Ändert Dateien"
    if name == "view_image":
        return "read", "Betrachtet ein Bild"
    if name.startswith("web"):
        return "web", "Recherchiert im Web"
    if name in ("write_stdin",):
        return "shell", "Interagiert mit Prozess"
    if "update_running_summary" in name:
        return "plan", "Aktualisiert die Zusammenfassung"
    if name.startswith("image_gen"):
        return "write", "Erzeugt ein Bild"
    return "tool", short(name.replace("__", " · "), 60)


def update(info, d):
    t = d.get("type")
    p = d.get("payload") or {}
    ts = d.get("timestamp")
    try:
        sec = calendar.timegm(time.strptime(ts[:19], "%Y-%m-%dT%H:%M:%S")) if ts else 0
    except Exception:
        sec = 0
    if sec:
        info["last"] = sec
    pt = p.get("type") if isinstance(p, dict) else None
    if t == "session_meta":
        info["cwd"] = p.get("cwd", info.get("cwd", ""))
        info["id"] = p.get("id", info.get("id", ""))
        info["started"] = sec
    elif t == "turn_context":
        info["model"] = p.get("model") or info.get("model", "")
    elif t == "event_msg":
        if pt == "task_started":
            info["open"] = True
            info["kind"], info["activity"], info["activityTs"] = "think", "Denkt nach", sec
        elif pt in ("task_complete", "turn_aborted"):
            info["open"] = False
            info["kind"], info["activity"], info["activityTs"] = "talk", "Fertig", sec
        elif pt == "thread_settings_applied":
            info["model"] = (p.get("thread_settings") or {}).get("model") or info.get("model", "")
        elif pt == "token_count":
            u = ((p.get("info") or {}).get("last_token_usage") or {})
            if u.get("input_tokens"):
                info["context"] = u["input_tokens"]
            if (p.get("info") or {}).get("model_context_window"):
                info["window"] = p["info"]["model_context_window"]
            rl = p.get("rate_limits")
            if rl and (rl.get("primary") or rl.get("secondary")):
                info["rate"] = {"ts": sec, "limits": rl}
        elif pt == "item_completed":
            item = p.get("item") or {}
            if item.get("type") == "UserMessage":
                txt = " ".join(c.get("text", "") for c in item.get("content", []) if isinstance(c, dict))
                if txt.strip():
                    info["prompt"] = short(txt, 160)
    elif t == "token_usage_record":
        u = (p.get("usage") or {})
        n = int(u.get("total_tokens", 0))
        if sec and n:
            k = str(int(sec // 60))
            info["buckets"][k] = info["buckets"].get(k, 0) + n
    elif t == "response_item":
        if pt == "custom_tool_call" and p.get("name") == "exec":
            info["kind"], info["activity"] = describe_exec(p.get("input", ""))
            info["activityTs"] = sec
        elif pt == "function_call":
            name = p.get("name", "")
            if name == "request_user_input_async":
                info["kind"], info["activity"] = "wait", "Wartet auf deine Antwort"
            elif name in ("wait",):
                info["kind"], info["activity"] = "shell", "Wartet auf einen Prozess"
            else:
                info["kind"], info["activity"] = "tool", short(name, 60)
            info["activityTs"] = sec
        elif pt == "message" and p.get("role") == "assistant":
            info["kind"], info["activity"], info["activityTs"] = "talk", "Antwortet", sec
        elif pt == "reasoning":
            info["kind"], info["activity"], info["activityTs"] = "think", "Denkt nach", sec


def read_new(path, state):
    try:
        size = os.path.getsize(path)
    except OSError:
        return []
    off = state.get("offset", 0)
    if size < off:
        off = 0
    if size - off > 8 * 1024 * 1024:  # riesige Rollouts: nur das Ende auswerten
        off = size - 2 * 1024 * 1024
    with open(path, "rb") as f:
        f.seek(off)
        data = f.read()
    end = data.rfind(b"\n")
    if end < 0:
        return []
    state["offset"] = off + end + 1
    out = []
    for line in data[:end].split(b"\n"):
        # teure Zeilen, die nichts Relevantes enthalten, gar nicht erst parsen
        if b'"reasoning"' in line and b'"encrypted_content"' in line:
            out.append({"type": "response_item", "payload": {"type": "reasoning"},
                        "timestamp": _ts_of(line)})
            continue
        if b'"world_state"' in line or b'"additional_tools"' in line or b'"custom_tool_call_output"' in line:
            continue
        try:
            out.append(json.loads(line))
        except Exception:
            pass
    return out


def _ts_of(line):
    m = re.search(rb'"timestamp":"([^"]+)"', line)
    return m.group(1).decode() if m else None


def rollout_info(path):
    os.makedirs(CACHE_DIR, exist_ok=True)
    cache_file = os.path.join(CACHE_DIR, "codex_" + os.path.basename(path) + ".json")
    try:
        state = json.load(open(cache_file))
    except Exception:
        state = {}
    if state.get("v") != CACHE_VERSION:
        state = {"v": CACHE_VERSION}
    info = state.get("info") or {"activity": "", "activityTs": 0, "kind": "think", "prompt": "", "model": "",
                                 "cwd": "", "open": False, "context": 0}
    info.setdefault("buckets", {})
    before = state.get("offset")
    for d in read_new(path, state):
        update(info, d)
    now = time.time()
    info["buckets"] = {k: v for k, v in info["buckets"].items() if int(k) * 60 > now - 3600}
    state["info"] = info
    if state.get("offset") != before:
        try:
            tmp = f"{cache_file}.{os.getpid()}.tmp"
            json.dump(state, open(tmp, "w"))
            os.replace(tmp, cache_file)
        except OSError:
            pass
    return info


def thread_names():
    names = {}
    try:
        for line in open(os.path.join(CODEX, "session_index.jsonl")):
            try:
                o = json.loads(line)
                names[o["id"]] = o.get("thread_name", "")
            except Exception:
                pass
    except OSError:
        pass
    return names


def window_view(w, now):
    """Ein Rate-Limit-Fenster; ist der Reset vorbei, gilt es als leer."""
    if not w:
        return None
    resets = w.get("resets_at") or 0
    used = float(w.get("used_percent", 0))
    if resets and resets < now:
        used = 0.0
    return {"used": round(used, 1), "resetsAt": resets, "minutes": w.get("window_minutes", 0)}


def collect(now):
    """Liefert (Sessions, Codex-Quota)."""
    files = []
    for f in glob.glob(os.path.join(CODEX, "sessions", "*", "*", "*", "rollout-*.jsonl")):
        try:
            files.append((os.path.getmtime(f), f))
        except OSError:
            pass
    files.sort(reverse=True)
    names = thread_names()
    running = codex_running()
    sessions = []
    best_rate = None
    for i, (mtime, f) in enumerate(files):
        recent = now - mtime < SHOW_WINDOW
        if not recent and best_rate is not None:
            break
        if i >= 12 and not recent:
            break
        info = rollout_info(f)
        r = info.get("rate")
        if r and (best_rate is None or r["ts"] > best_rate["ts"]):
            best_rate = r
        if not (recent and running):
            continue
        age = now - mtime
        if info.get("open") and age < 120:
            status = "busy"
        elif info.get("open") and age < 900:
            status = "waiting" if info.get("kind") == "wait" else "busy"
        else:
            status = "idle"
        cwd = info.get("cwd", "")
        sid = info.get("id") or os.path.basename(f)[-42:-6]
        k = int(now // 60)
        spark = [info["buckets"].get(str(k - j), 0) for j in range(29, -1, -1)]
        sessions.append({
            "agent": "codex",
            "pid": 0,
            "sessionId": sid,
            "name": names.get(sid) or os.path.basename(cwd) or sid[:8],
            "cwd": cwd.replace(HOME, "~", 1),
            "status": status,
            "statusSince": info.get("activityTs", 0),
            "startedAt": info.get("started", 0),
            "model": info.get("model", ""),
            "activity": info.get("activity", ""),
            "kind": "wait" if status == "waiting" else info.get("kind", "think"),
            "activityTs": info.get("activityTs", 0),
            "prompt": info.get("prompt", ""),
            "jobs": [],
            "spark": spark,
            "context": info.get("context", 0),
            "plan": [],
            "subagents": [],
            "used5h": 0,
        })
    quota = None
    if best_rate:
        rl = best_rate["limits"]
        quota = {
            "plan": rl.get("plan_type", ""),
            "primary": window_view(rl.get("primary"), now),
            "secondary": window_view(rl.get("secondary"), now),
            "asOf": best_rate["ts"],
            "limitReached": bool(rl.get("rate_limit_reached_type")),
        }
    return sessions, quota


def claude_quota(now):
    """Claude-Quota aus der Datei, die der optionale Statusline-Helper schreibt."""
    try:
        d = json.load(open(CLAUDE_QUOTA_FILE))
    except Exception:
        return None
    out = {"asOf": d.get("ts", 0), "primary": None, "secondary": None}
    for key, name, minutes in (("five_hour", "primary", 300), ("seven_day", "secondary", 10080)):
        w = d.get(key)
        if not w:
            continue
        resets = w.get("resets_at") or 0
        used = float(w.get("used_percentage", 0))
        if resets and resets < now:
            used = 0.0
        out[name] = {"used": round(used, 1), "resetsAt": resets, "minutes": minutes}
    return out if out["primary"] or out["secondary"] else None
