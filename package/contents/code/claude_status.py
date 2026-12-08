#!/usr/bin/env python3
"""Sammelt den Status laufender Claude-Code-Sessions und gibt JSON aus."""
import glob
import json
import os
import re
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


def tool_kind(name):
    """Grobe Tätigkeitsart, bestimmt die Pose der Agentenfigur."""
    if name == "Read":
        return "read"
    if name in ("Edit", "Write", "NotebookEdit"):
        return "write"
    if name in ("Bash", "Monitor", "TaskStop"):
        return "shell"
    if name in ("Grep", "Glob", "ToolSearch"):
        return "search"
    if name in ("WebSearch", "WebFetch") or "rowser" in name or "chrome" in name:
        return "web"
    if name in ("Agent", "Task", "SendMessage"):
        return "delegate"
    if name.endswith("update_plan") or name.startswith("Task") or name == "TodoWrite":
        return "plan"
    return "tool"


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


CACHE_VERSION = 3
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
    if state.get("v") != CACHE_VERSION:
        state = {"v": CACHE_VERSION}
    info = state.get("info") or {"activity": "", "activityTs": 0, "prompt": "", "plan": [], "model": ""}
    info.setdefault("jobs", {})
    info.setdefault("buckets", {})
    for d in read_new_lines(path, state):
        update_info(info, d)
    prune(info)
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
                info["kind"] = tool_kind(c.get("name", ""))
                info["buckets"][str(int(ts // 60))] = info["buckets"].get(str(int(ts // 60)), 0) + 1
                if str(c.get("name", "")).endswith("update_plan"):
                    apply_plan(info, c.get("input") or {})
                track_job(info, c, ts)
            elif c.get("type") == "text" and c.get("text", "").strip():
                info["activity"] = "Antwortet: " + short(c["text"], 70)
                info["kind"] = "talk"
                info["activityTs"] = ts
    note = None
    if t == "queue-operation" and d.get("operation") == "enqueue":
        note = d.get("content")
    elif (d.get("attachment") or {}).get("type") == "queued_command":
        note = d["attachment"].get("prompt")
    if isinstance(note, str) and "<task-notification>" in note:
        apply_notification(info, note, ts)
    if t == "user" and isinstance(msg.get("content"), list):
        for c in msg["content"]:
            if isinstance(c, dict) and c.get("type") == "tool_result":
                job = info["jobs"].get(c.get("tool_use_id"))
                if job:
                    txt = c.get("content")
                    if isinstance(txt, list):
                        txt = " ".join(x.get("text", "") for x in txt if isinstance(x, dict))
                    m = re.search(r"(?:ID|id|task)[: ]+([a-z0-9]{6,})", str(txt))
                    if m:
                        job["taskId"] = m.group(1)
    if t == "user" and not d.get("isMeta"):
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
            info["kind"] = "think"


def track_job(info, c, ts):
    """Hintergrundjobs: Bash/Monitor mit run_in_background; TaskStop beendet sie."""
    name, inp = c.get("name", ""), c.get("input") or {}
    if name in ("Agent", "Task"):
        return  # Subagenten werden separat über subagents/ erfasst
    if name == "TaskStop":
        tid = inp.get("task_id") or inp.get("shell_id")
        for j in info["jobs"].values():
            if j.get("taskId") == tid and j["status"] == "running":
                j["status"], j["end"] = "stopped", ts
        return
    if inp.get("run_in_background") or name == "Monitor":
        info["jobs"][c.get("id")] = {
            "kind": "monitor" if name == "Monitor" else "bash",
            "title": short(inp.get("description") or inp.get("command") or name, 80),
            "start": ts, "status": "running", "taskId": "",
        }


def apply_notification(info, text, ts):
    for block in re.findall(r"<task-notification>(.*?)</task-notification>", text, flags=re.S):
        get = lambda tag: (re.search(rf"<{tag}>(.*?)</{tag}>", block, flags=re.S) or [None, ""])[1].strip()
        status = get("status")
        for key, j in info["jobs"].items():
            if key == get("tool-use-id") or (j.get("taskId") and j["taskId"] == get("task-id")):
                if status in ("completed", "failed", "killed", "stopped", "cancelled"):
                    j["status"] = {"completed": "done", "failed": "failed"}.get(status, "stopped")
                    j["end"] = ts


def prune(info):
    now = time.time()
    info["buckets"] = {k: v for k, v in info["buckets"].items() if int(k) * 60 > now - 3600}
    info["jobs"] = {
        k: j for k, j in info["jobs"].items()
        if not (j["status"] != "running" and j.get("end", 0) < now - 6 * 3600)
        and not (j["status"] == "running" and j["start"] < now - 24 * 3600)
    }


def job_list(info, session_id, now):
    out = []
    for j in info.get("jobs", {}).values():
        j = dict(j)
        # Letzte Zeile der Ausgabe als Lebenszeichen
        if j.get("taskId"):
            for f in glob.glob(f"/tmp/claude-{os.getuid()}/*/{session_id}/tasks/{j['taskId']}.output"):
                try:
                    with open(f, "rb") as fh:
                        fh.seek(max(0, os.path.getsize(f) - 400))
                        lines = fh.read().decode("utf-8", "replace").strip().splitlines()
                    j["lastOutput"] = short(lines[-1], 80) if lines else ""
                except OSError:
                    pass
        out.append(j)
    out.sort(key=lambda x: (x["status"] != "running", -x["start"]))
    return out[:12]


def sparkline(info, now, minutes=30):
    cur = int(now // 60)
    return [info.get("buckets", {}).get(str(cur - i), 0) for i in range(minutes - 1, -1, -1)]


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
            "kind": ti.get("kind", "think"),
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
            "kind": ti.get("kind", "think"),
            "activityTs": ti["activityTs"],
            "prompt": ti["prompt"],
            "jobs": job_list(ti, sid, now),
            "spark": sparkline(ti, now),
            "plan": finish_plan(ti["plan"]) if s.get("status") != "busy" else ti["plan"],
            "subagents": subs,
        })
    order = {"busy": 0, "waiting": 1, "idle": 2}
    sessions.sort(key=lambda x: (order.get(x["status"], 3), -x["activityTs"]))
    print(json.dumps({"now": now, "sessions": sessions}, ensure_ascii=False))


if __name__ == "__main__":
    main()
