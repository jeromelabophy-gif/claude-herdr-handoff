---
name: handoff
description: Use when the user invokes /handoff or asks to hand the session over automatically inside Herdr ("handoff", "hand over", "start fresh", "continue on another model"), so the context is cleared and the work resumes by itself in the same Herdr pane, possibly on another model.
---

# Handoff — automatic resume through Herdr

## Principle

You cannot type `/clear`, `/model` or `/effort` yourself. `router.sh` (in this skill's folder) does it from outside. It waits for your turn to end, then sends `/clear`, `/model` and `/effort`. Then it restores the global defaults in `~/.claude/settings.json`, which `/model` and `/effort` overwrite. Finally it submits a one-line resume prompt that points to `.herdr/resume.json`.

The user always approves a recap before the router starts.

## Procedure (strict order)

### 1. Guards
```bash
test "${HERDR_ENV:-}" = 1 && herdr agent get "$HERDR_PANE_ID" | jq -r '.result.agent.agent'
```
Any result other than `claude`: this skill does not apply. Offer to write the state of the work to a file so the user can run `/clear` themselves, and stop.

Session still busy: a subagent or a background task you started has not returned its result, or a `/goal` is active. Stop here, say what is blocking and offer the handoff for later. The router would wait for a turn end that never comes, or clear the context before you read the result. An agent in another Herdr pane does not block.

### 2. State
- Project root = `git rev-parse --show-toplevel`, otherwise the cwd (no commit outside a repository).
- `git status --short`: note the files to commit and prepare a conventional message. **Do not commit now.**
- If `<root>/.herdr/resume.json` exists and is about the same work, reread its `summary`: copy its `Works:` and `Ruled out:` lines that still hold into the new one. The file is replaced at each handoff, so a line that is not copied is lost.

### 3. Model and effort for the next session
Choose for the **next** task, not the one just finished:

| Next task | `recommended_model` | `recommended_effort` |
|---|---|---|
| Mechanical: docs, renames, touch-ups, bulk data checks | `haiku` | `low` |
| Standard dev: feature, tests, routine refactor | `sonnet` | `medium` |
| Hard: architecture, tough debugging, long plan, analysis | `opus` | `high` |

`fable` only if the user asked for it explicitly. Always fill in the effort: the session effort survives `/clear` and `/model`.

### 4. Recap, then confirmation
Call `AskUserQuestion` (header "Handoff") with three options: **Launch** / **Edit** / **Cancel**. The **question text** holds the full recap, filled in from this template:

```
Handoff ready. Launch?
- Git: <N files> -> commit "<message>"  |  clean working tree  |  outside a repository
- Model: <model> / effort <effort> (global default restored after)
- Status: <one line>
- Next action: <next_action>
- Pending decisions: <list or "none">
- Carry over: <Works: and Ruled out: lines>  |  nothing
- Memory: note <name> to write  |  none
```

The user may see only the question dialog: a recap written only in your reply is not approved.

- **Edit**: ask what to change, redo the recap, ask again.
- **Cancel**: write nothing, commit nothing, stop.

### 5. After "Launch", in this order
1. Commit the files announced in the recap, without pushing.
2. Memory note (`type: project`) **only** for durable facts that matter beyond the next session: pitfalls, decisions, conventions, `Works:` or `Ruled out:` lines that hold beyond this piece of work. Otherwise nothing.
3. Write `<root>/.herdr/handoff.json` (schema below). Add `.herdr/` to the local exclude file if it is missing:
   ```bash
   EX=$(git rev-parse --git-path info/exclude) && { grep -qxF '.herdr/' "$EX" || echo '.herdr/' >>"$EX"; }
   ```
4. **Last tool call**: start the router detached and read its first log line, in the same call:
   ```bash
   R="<root>"; setsid nohup bash ~/.claude/skills/handoff/router.sh "$R/.herdr/handoff.json" "$HERDR_PANE_ID" >/dev/null 2>&1 </dev/null &
   sleep 1; tail -n 1 "$R/.herdr/router.log"
   ```
   Expected line: `start` at the current time. An `ABORT` line: report the cause, do not start it again.
5. Final message, **text only, no tool call**: "Router started, `/clear` in a few seconds. Log: `<root>/.herdr/router.log`. If nothing happens within a minute, tell me."

## `.herdr/handoff.json` schema

```json
{
  "timestamp": "2026-10-03T08:10:00+02:00",
  "recommended_model": "sonnet",
  "recommended_effort": "medium",
  "status": "REST endpoints 70% done, integration tests remain.",
  "summary": "Token read from the cookie, not the header (/abs/src/api/auth.ts:42).\nWorks: npm test -- api (38 tests pass).\nRuled out: mocking Redis in tests, the locks pass when they should fail.",
  "pending_decisions": ["Zod or Valibot for validation"],
  "next_action": "Write the SQL migration in /abs/db/migrations/, then the tests in /abs/tests/api.test.ts.",
  "working_files": ["/abs/src/api/routes.ts"]
}
```

- `summary`, in this order:
  1. non-obvious facts and pitfalls, with file:line references;
  2. one `Works: <method or command> (<evidence>)` line per verified method the next steps need;
  3. one `Ruled out: <approach>, <observed reason>` line per approach that was tried and failed. An approach never tried, or a mere doubt, goes in 1, worded as a doubt: the next session will not try anything marked `Ruled out`.

  None of the three is required. `summary` holds only what git, `status` and `next_action` do not say.
- `next_action`: an imperative instruction that can be carried out without asking anything. If a decision blocks, `next_action` = "Ask the user to decide: …".
- Absolute paths, copied exactly (accents, spaces), never retyped from memory.

## Common mistakes

| Mistake | Fix |
|---|---|
| Typing `/clear` in a message | No effect. Only the router sends it. |
| A tool call after starting the router | The turn does not end, so `/clear` waits or fires at the wrong time. Start it last. |
| Starting the router without "Launch" | Always recap + `AskUserQuestion` first. |
| Committing before confirmation | The commit is part of what the user approves. |
| Recap in the `preview` field | Claude Code rejects the call. Put the recap in the question text. |
| Launching while a subagent runs or a `/goal` is active | `/clear` never comes, or comes before the result is read. Wait. |
| Effort left empty | The previous session effort would stay active. |

## Troubleshooting

Everything is in `<root>/.herdr/router.log`. The router aborts without sending anything if the agent is not `claude`, if Herdr's Claude Code integration is missing or lacks `python3` (`herdr integration install claude`), if the agent is not idle within 10 min, if the JSON or `~/.claude/settings.json` cannot be read, or if another router has held the settings for more than 2 min.

`/clear` is sometimes swallowed: the router tries it twice and writes the screen to the log. It aborts if the user is typing or if the agent went back to work.

After an abort, the conversation and `handoff.json` are intact: if the user asks for the handoff again, running step 5.4 again is enough. After success, `handoff.json` becomes `resume.json`.
