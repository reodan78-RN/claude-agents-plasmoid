#!/usr/bin/env python3
"""Sammelt den Status laufender Claude-Code-Sessions und gibt JSON aus."""
import glob
import json
import os
import time

HOME = os.path.expanduser("~")
CLAUDE = os.path.join(HOME, ".claude")


def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except PermissionError:
        return True
    except (OSError, TypeError):
        return False


def short(s, n=90):
    s = " ".join(str(s).split())
    return s if len(s) <= n else s[: n - 1] + "…"


def describe_tool(name, inp):
    inp = inp or {}
    base = lambda p: os.path.basename(str(p)) if p else ""
    if name == "Bash":
        return "Shell: " + short(inp.get("description") or inp.get("command", ""))
    if name in ("Read", "Edit", "Write", "NotebookEdit"):
        verb = {"Read": "Liest", "Edit": "Bearbeitet", "Write": "Schreibt", "NotebookEdit": "Bearbeitet"}[name]
        return f"{verb} {base(inp.get('file_path') or inp.get('notebook_path'))}"
    if name in ("Grep", "Glob"):
        return f"Sucht: {short(inp.get('pattern', ''), 60)}"
    if name in ("Agent", "Task"):
        return "Subagent: " + short(inp.get("description", ""))
    if name in ("WebSearch",):
        return "Websuche: " + short(inp.get("query", ""))
    if name in ("WebFetch",):
        return "Lädt Webseite"
    if name.endswith("update_plan"):
        items = inp.get("items") or []
        cur = next((i["content"] for i in items if i.get("status") == "in_progress"), None)
        return "Plan: " + short(cur) if cur else "Aktualisiert Plan"
    if name.startswith("mcp__"):
        parts = name.split("__")
        return "MCP: " + short(parts[-1].replace("_", " "))
    return name


def parse_ts(ts):
    if not ts:
        return 0
    try:
        from datetime import datetime
        return datetime.fromisoformat(ts.replace("Z", "+00:00")).timestamp()
    except Exception:
        return 0


def apply_plan(info, inp):
    plan = info["plan"]
    if inp.get("items"):
        info["plan"] = [{"content": i.get("content", ""), "status": i.get("status", "")} for i in inp["items"]]
        return
    for n in inp.get("done") or []:
        if 0 < n <= len(plan):
            plan[n - 1]["status"] = "completed"
    if inp.get("advance"):
        cur = next((i for i in plan if i["status"] == "in_progress"), None)
        if cur:
            cur["status"] = "completed"
        nxt = next((i for i in plan if i["status"] == "pending"), None)
        if nxt:
            nxt["status"] = "in_progress"
    if inp.get("start") and 0 < inp["start"] <= len(plan):
        for i in plan:
            if i["status"] == "in_progress":
                i["status"] = "completed"
        plan[inp["start"] - 1]["status"] = "in_progress"


CACHE_DIR = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.join(HOME, ".cache")), "claude-agents-plasmoid")


def read_new_lines(path, state):
    """Liest nur die seit dem letzten Lauf angehängten vollständigen Zeilen."""
    try:
        size = os.path.getsize(path)
    except OSError:
        return []
    off = state.get("offset", 0)
    if size < off:  # Datei neu geschrieben
        off = 0
        state.clear()
    if size - off > 64 * 1024 * 1024:  # riesige Datei: nur Ende lesen
        off = size - 4 * 1024 * 1024
    with open(path, "rb") as f:
        f.seek(off)
        data = f.read()
    end = data.rfind(b"\n")
    if end < 0:
        return []
    state["offset"] = off + end + 1
    out = []
    for l in data[:end].split(b"\n"):
        try:
            out.append(json.loads(l))
        except Exception:
            pass
    return out


def transcript_info(path):
    """Letzte Tätigkeit, letzter User-Prompt, Plan aus einem Transkript (inkrementell gecacht)."""
    os.makedirs(CACHE_DIR, exist_ok=True)
    cache_file = os.path.join(CACHE_DIR, path.replace("/", "_")[-200:] + ".json")
    try:
        state = json.load(open(cache_file))
    except Exception:
        state = {}
    info = state.get("info") or {"activity": "", "activityTs": 0, "prompt": "", "plan": [], "model": ""}
    for d in read_new_lines(path, state):
        update_info(info, d)
    state["info"] = info
    try:
        tmp = cache_file + ".tmp"
        json.dump(state, open(tmp, "w"))
        os.replace(tmp, cache_file)
    except OSError:
        pass
    return info


def update_info(info, d):
    t = d.get("type")
    ts = parse_ts(d.get("timestamp"))
    msg = d.get("message") or {}
    if t == "assistant":
        if msg.get("model"):
            info["model"] = msg["model"]
        for c in msg.get("content") or []:
            if not isinstance(c, dict):
                continue
            if c.get("type") == "tool_use":
                info["activity"] = describe_tool(c.get("name", ""), c.get("input"))
                info["activityTs"] = ts
                if str(c.get("name", "")).endswith("update_plan"):
                    apply_plan(info, c.get("input") or {})
            elif c.get("type") == "text" and c.get("text", "").strip():
                info["activity"] = "Antwortet: " + short(c["text"], 70)
                info["activityTs"] = ts
    elif t == "user" and not d.get("isMeta"):
        content = msg.get("content")
        text = ""
        if isinstance(content, str):
            text = content
        elif isinstance(content, list):
            for c in content:
                if isinstance(c, dict) and c.get("type") == "text":
                    cand = c.get("text", "").strip()
                    if cand and not cand.startswith("<"):
                        text = cand
                        break
        text = text.strip()
        if text and not text.startswith("<"):
            info["prompt"] = short(text, 120)


def subagents(session_dir, now):
    result = []
    for meta_path in glob.glob(os.path.join(session_dir, "subagents", "*.meta.json")):
        try:
            meta = json.load(open(meta_path))
        except Exception:
            continue
        if meta.get("finished"):
            continue
        jsonl = meta_path[: -len(".meta.json")] + ".jsonl"
        try:
            mtime = os.path.getmtime(jsonl)
        except OSError:
            mtime = os.path.getmtime(meta_path)
        if now - mtime > 1800:  # vermutlich verwaist
            continue
        ti = transcript_info(jsonl) if os.path.exists(jsonl) else {}
        result.append({
            "description": meta.get("description", ""),
            "type": meta.get("agentType", ""),
            "model": meta.get("model", ""),
            "activity": ti.get("activity", ""),
            "lastSeen": mtime,
        })
    return result


def finish_plan(plan):
    """Den letzten laufenden Schritt hakt die App am Turn-Ende ab, ohne Eintrag im
    Transkript. Ist die Session nicht mehr aktiv, gilt er deshalb als erledigt."""
    return [dict(p, status="completed") if p["status"] == "in_progress" else p for p in plan]


def main():
    now = time.time()
    sessions = []
    for path in glob.glob(os.path.join(CLAUDE, "sessions", "*.json")):
        try:
            s = json.load(open(path))
        except Exception:
            continue
        pid = s.get("pid")
        if not alive(pid):
            continue
        sid = s.get("sessionId", "")
        matches = glob.glob(os.path.join(CLAUDE, "projects", "*", sid + ".jsonl"))
        ti = {"activity": "", "activityTs": 0, "prompt": "", "plan": [], "model": ""}
        subs = []
        if matches:
            ti = transcript_info(matches[0])
            subs = subagents(matches[0][: -len(".jsonl")], now)
        cwd = s.get("cwd", "")
        sessions.append({
            "pid": pid,
            "sessionId": sid,
            "name": s.get("name") or os.path.basename(cwd) or sid[:8],
            "cwd": cwd.replace(HOME, "~", 1),
            "status": s.get("status", "unknown"),
            "statusSince": (s.get("statusUpdatedAt") or 0) / 1000,
            "startedAt": (s.get("startedAt") or 0) / 1000,
            "entrypoint": s.get("entrypoint", ""),
            "kind": s.get("kind", ""),
            "model": ti["model"],
            "activity": ti["activity"],
            "activityTs": ti["activityTs"],
            "prompt": ti["prompt"],
            "plan": finish_plan(ti["plan"]) if s.get("status") != "busy" else ti["plan"],
            "subagents": subs,
        })
    order = {"busy": 0, "waiting": 1, "idle": 2}
    sessions.sort(key=lambda x: (order.get(x["status"], 3), -x["activityTs"]))
    print(json.dumps({"now": now, "sessions": sessions}, ensure_ascii=False))


if __name__ == "__main__":
    main()
