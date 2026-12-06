# Claude Agents – KDE Plasma 6 widget

A panel widget that shows your running Claude Code sessions: status (working / waiting / idle),
current activity, plan progress, active subagents and the original prompt.
Built with Claude Code. Free, open source (MIT), runs entirely locally, nothing is sent anywhere.

## Features

- Stacked status bar over all sessions (working / waiting / idle) plus a counter for running background jobs
- Per session: status dot, current activity, activity sparkline (tool calls per minute, last 30 min)
- Segmented plan progress bar (done / current / pending steps)
- Background jobs (`run_in_background` Bash commands and Monitors) as chips with a running/done/failed/stopped state, runtime and last output line
- Running subagents with their current activity

## Requirements

- KDE Plasma 6
- Python 3
- Claude Code sessions on the same machine

## Install

```bash
kpackagetool6 -t Plasma/Applet -i package   # first install
kpackagetool6 -t Plasma/Applet -u package   # update
```

Then right-click the panel → Add Widgets → "Claude Agents".
To try it in a window first: `plasmawindowed org.kde.plasma.claudeagents`

## How it works

A small Python script (`package/contents/code/claude_status.py`) runs every 2 s (configurable) and prints JSON:

- `~/.claude/sessions/*.json` → PID, status, session name (dead PIDs are skipped)
- `~/.claude/projects/*/<session>.jsonl` → latest tool call, plan, prompt (read incrementally, cached in `~/.cache/claude-agents-plasmoid/`)
- `~/.claude/projects/*/<session>/subagents/*.meta.json` → running subagents
- Background jobs: started via `run_in_background` tool calls in the transcript and finished via `<task-notification>` entries; last output line from `/tmp/claude-<uid>/*/<session>/tasks/<id>.output`

The QML UI in `package/contents/ui/` renders it.

## Caveats

These file formats are not a documented API and may change with Claude Code updates.
Linux only. The UI text is currently German.
