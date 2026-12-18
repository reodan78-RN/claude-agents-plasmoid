#!/usr/bin/env python3
"""Sammelt den Status laufender Claude-Code-Sessions und gibt JSON aus."""
import glob
import json
import os
import sys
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
    inp = inp if isinstance(inp, dict) else {}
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
        items = [i for i in (inp.get("items") or []) if isinstance(i, dict)]
        cur = next((i.get("content") for i in items if i.get("status") == "in_progress"), None)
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
    if not isinstance(inp, dict):
        return
    if isinstance(inp.get("items"), list) and inp["items"]:
        info["plan"] = [
            {"content": i.get("content", ""), "status": i.get("status", "")} if isinstance(i, dict)
            else {"content": str(i), "status": "pending"}
            for i in inp["items"]
        ]
        return
    for n in inp.get("done") or []:
        if isinstance(n, int) and 0 < n <= len(plan):
            plan[n - 1]["status"] = "completed"
    if inp.get("advance"):
        cur = next((i for i in plan if i["status"] == "in_progress"), None)
        if cur:
            cur["status"] = "completed"
        nxt = next((i for i in plan if i["status"] == "pending"), None)
        if nxt:
            nxt["status"] = "in_progress"
    if isinstance(inp.get("start"), int) and 0 < inp["start"] <= len(plan):
        for i in plan:
            if i["status"] == "in_progress":
                i["status"] = "completed"
        plan[inp["start"] - 1]["status"] = "in_progress"


CACHE_VERSION = 4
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
    info.setdefault("usage", {})
    info.setdefault("context", 0)
    before = state.get("offset")
    for d in read_new_lines(path, state):
        update_info(info, d)
    prune(info)
    state["info"] = info
    if state.get("offset") == before:  # nichts Neues: Cache nicht neu schreiben
        return info
    try:
        tmp = f"{cache_file}.{os.getpid()}.tmp"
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
        if msg.get("model") and msg["model"] != "<synthetic>":
            info["model"] = msg["model"]
        track_usage(info, d, msg, ts)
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


def track_usage(info, d, msg, ts):
    """Tokenverbrauch je Antwort. Eine Antwort steht in mehreren Zeilen, daher nach ID."""
    u = msg.get("usage")
    mid = msg.get("id")
    if not u or not mid or msg.get("model") == "<synthetic>":
        return
    n = lambda k, src=u: src.get(k) or 0
    fresh, write, read, out = (n("input_tokens"), n("cache_creation_input_tokens"),
                               n("cache_read_input_tokens"), n("output_tokens"))
    long_write = n("ephemeral_1h_input_tokens", u.get("cache_creation") or {})
    # Grob wie in der API-Preisliste gewichtet (Eingabe = 1)
    weighted = fresh + 1.25 * (write - long_write) + 2 * long_write + 0.1 * read + 5 * out
    info["usage"][mid] = [ts, msg.get("model", ""), fresh, write, read, out, round(weighted)]
    if fresh + write + read:
        info["context"] = fresh + write + read


def collect_usage(now):
    """Alle Antworten der letzten 24 h, auch aus beendeten Sessions und Subagenten."""
    root = os.path.join(CLAUDE, "projects")
    merged = {}  # message-id -> (Eintrag, Subagent?, sessionId); entfernt Duplikate
    for pattern, is_sub in (("*/*.jsonl", False), ("*/*/subagents/*.jsonl", True)):
        for path in glob.glob(os.path.join(root, pattern)):
            try:
                if os.path.getmtime(path) < now - 86400:
                    continue
            except OSError:
                continue
            sid = path.split(os.sep)[-3] if is_sub else os.path.basename(path)[:-len(".jsonl")]
            for mid, u in transcript_info(path)["usage"].items():
                if u[0] > now - 86400:
                    merged.setdefault(mid, (u, is_sub, sid))
    return list(merged.values())


def summarize(entries, now):
    def total(items):
        t = {"input": 0, "cacheWrite": 0, "cacheRead": 0, "output": 0, "weighted": 0, "requests": len(items)}
        for u, _, _ in items:
            for key, value in zip(("input", "cacheWrite", "cacheRead", "output", "weighted"), u[2:]):
                t[key] += value
        read_total = t["input"] + t["cacheWrite"] + t["cacheRead"]
        t["cacheHit"] = t["cacheRead"] / read_total if read_total else 0
        return t

    recent = [e for e in entries if e[0][0] > now - 5 * 3600]
    hours = [0] * 24
    for u, _, _ in entries:
        age = int((now - u[0]) // 3600)
        if 0 <= age < 24:
            hours[23 - age] += u[6]
    models, sessions = {}, {}
    sub = 0
    for u, is_sub, sid in recent:
        models[u[1]] = models.get(u[1], 0) + u[6]
        sessions[sid] = sessions.get(sid, 0) + u[6]
        sub += u[6] if is_sub else 0
    five = total(recent)
    w = five["weighted"] or 1
    return {
        "fiveHours": five,
        "day": total(entries),
        "hours": hours,
        "models": sorted(({"model": m.replace("claude-", ""), "share": v / w} for m, v in models.items()),
                         key=lambda x: -x["share"]),
        "subagentShare": sub / w,
        # Cache großteils neu geschrieben statt gelesen (Pause, Modellwechsel, Neustart)
        "rebuilds": sum(1 for u, is_sub, _ in recent if not is_sub and u[3] > 50000 and u[3] > u[4]),
        "bySession": sessions,
    }


def tips(usage, sessions):
    """Hinweise aus den gemessenen Werten, wichtigste zuerst."""
    out = []
    k = lambda n: f"{round(n / 1000)}k"
    for s in sorted(sessions, key=lambda x: -x["context"]):
        if s["context"] < 150000:
            break
        name = short(s["name"], 32)
        action = "vor dem Weitermachen /compact" if s["status"] == "idle" else "/compact beim nächsten Haltepunkt"
        out.append(f"„{name}“ trägt {k(s['context'])} Kontext, jeder Schritt liest ihn erneut: "
                   f"{action}, für neue Aufgaben eine neue Session.")
        if len(out) == 2:
            break
    if usage["rebuilds"] >= 3:
        out.append(f"{usage['rebuilds']}× wurde in 5 h ein großer Cache neu aufgebaut. Große Sessions nach "
                   "langen Pausen oder Modellwechsel lieber frisch beginnen.")
    if usage["subagentShare"] > 0.35:
        out.append(f"Subagenten machen {usage['subagentShare']:.0%} des Verbrauchs aus: nur für größere "
                   "Teilaufgaben einsetzen, wenn möglich mit kleinerem Modell.")
    big = sum(m["share"] for m in usage["models"] if m["model"].startswith(("opus", "fable", "mythos")))
    if big > 0.5:
        out.append(f"{big:.0%} laufen auf großen Modellen. Für Routinearbeit reicht oft Sonnet oder Haiku.")
    busy = sum(1 for s in sessions if s["status"] == "busy")
    if busy >= 3:
        out.append(f"{busy} Sessions arbeiten gleichzeitig, das leert das Limit entsprechend schneller.")
    return out


def prune(info):
    now = time.time()
    info["buckets"] = {k: v for k, v in info["buckets"].items() if int(k) * 60 > now - 3600}
    info["usage"] = {k: u for k, u in info["usage"].items() if u[0] > now - 86400}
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
        ti = {"activity": "", "activityTs": 0, "prompt": "", "plan": [], "model": "", "context": 0}
        subs = []
        if matches:
            try:  # ein defektes Transkript darf nicht die ganze Anzeige lahmlegen
                ti = transcript_info(matches[0])
                subs = subagents(matches[0][: -len(".jsonl")], now)
            except Exception:
                ti = dict(ti, activity="(Transkript nicht lesbar)")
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
            "context": ti.get("context", 0),
            "plan": finish_plan(ti["plan"]) if s.get("status") != "busy" else ti["plan"],
            "subagents": subs,
        })
    order = {"busy": 0, "waiting": 1, "idle": 2}
    sessions.sort(key=lambda x: (order.get(x["status"], 3), -x["activityTs"]))
    usage = summarize(collect_usage(now), now)
    by_session = usage.pop("bySession")
    for x in sessions:
        x["used5h"] = by_session.get(x["sessionId"], 0)
    usage["tips"] = tips(usage, sessions)
    for x in sessions:
        x["agent"] = "claude"
    codex_sessions, codex_quota = [], None
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import codex_status
        codex_sessions, codex_quota = codex_status.collect(now)
        claude_quota = codex_status.claude_quota(now)
    except Exception:
        claude_quota = None
    sessions += codex_sessions
    sessions.sort(key=lambda x: (order.get(x["status"], 3), -x["activityTs"]))
    quota = {"claude": claude_quota, "codex": codex_quota}
    print(json.dumps({"now": now, "sessions": sessions, "usage": usage, "quota": quota}, ensure_ascii=False))


if __name__ == "__main__":
    main()
