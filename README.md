# Claude Agents – KDE Plasma 6 widget

A panel widget that shows your running Claude Code and Codex sessions: status (working / waiting / idle),
current activity, plan progress, active subagents and the original prompt.
Built with Claude Code. Free, open source (MIT), runs entirely locally, nothing is sent anywhere.

## Features

- Stacked status bar over all sessions (working / waiting / idle) plus a counter for running background jobs
- Per session: status dot, current activity, activity sparkline (tool calls per minute, last 30 min)
- Segmented plan progress bar (done / current / pending steps)
- Background jobs (`run_in_background` Bash commands and Monitors) as chips with a running/done/failed/stopped state, runtime and last output line
- Running subagents with their current activity, shown as small helper figures
- Usage panel: weighted token consumption (5 h / 24 h), output, cache hit rate, 24 h history, model and subagent share, context size per session, and data-driven tips to save tokens. This is computed from local transcripts; it is not your plan limit.
- Codex sessions (Codex desktop app / CLI) appear next to Claude Code sessions, read from `~/.codex/sessions`
- Quota bars for Claude and Codex (5 h window and weekly limit, with time until reset). Codex limits are read from its local session files. Claude limits need the optional statusline helper (see below).
- Every session is a little animated agent acting out what it does (reading, typing, terminal, searching, web, planning, talking, waiting, sleeping)

## Settings

Right-click the widget → Configure: layout (office tiles / list / mini), detail level (minimal / normal / full),
figure style (robot / blob / cat), colors, figure size, desk, animations, status bar, idle sessions, refresh interval.
Click a card to expand it to full detail. After an update, restart the shell:
`systemctl --user restart plasma-plasmashell.service`

## Claude quota (optional)

Claude Code does not store your plan limits on disk, but it passes them to a configured status line.
`package/contents/code/statusline_tap.py` saves them to `~/.cache/claude-agents-plasmoid/claude-rate-limits.json`
for the widget. Add this to `~/.claude/settings.json` (adjust the path):

```json
"statusLine": { "type": "command", "command": "python3 /path/to/statusline_tap.py" }
```

The values update whenever Claude Code redraws its status line. Without the helper the Claude row says "unknown".
No account token is read and nothing is sent over the network.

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
