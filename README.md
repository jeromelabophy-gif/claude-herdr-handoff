# claude-herdr-handoff

A Claude Code skill that hands your work over to a fresh session **in the same terminal**: you approve a recap, then the context is cleared, the model is switched and the work picks up on its own.

![Demo: /handoff, recap approved, /clear, /model, /effort, settings restored, resume](assets/demo.gif)

*Animated reenactment: the log lines are the router's own, timings are shortened.* · [Version française](README.fr.md)

## Why not `/compact`?

| | `/compact` | `/handoff` |
|---|---|---|
| What is left | A summary of the conversation | An empty context and a short file |
| Control | The summary is written without your review | You approve the recap first |
| Model and effort | Unchanged | Chosen for the **next** task |
| What worked or failed | Up to the summary | `Works:` and `Ruled out:` lines, carried from one handoff to the next |

To keep going on the same task with the same model, `/compact` is enough.

## Requirements

- **Linux** (see [Known limitations](#known-limitations))
- **[Herdr](https://herdr.dev)**, with Claude Code running in a Herdr pane
- **Herdr's Claude Code integration**: `herdr integration install claude`. Its hook needs **`python3`**: without it, the hook does nothing and shows no error. In both cases the router refuses to start.
- `bash`, `git`, `jq`, `python3`, `flock` and `setsid` (util-linux), `stat` (GNU coreutils)

Tested with Claude Code 2.1.353 and Herdr 0.9.5 (Claude integration v10 and v11), on Fedora 44 and in a Debian 13 container. The router was also run on Ubuntu 24.04 and Alpine 3.24 against a simulated Herdr.

## Install

```bash
git clone https://github.com/jeromelabophy-gif/claude-herdr-handoff.git
mkdir -p ~/.claude/skills && cp -r claude-herdr-handoff/handoff ~/.claude/skills/
```

If `~/.claude/skills/handoff` already exists, rename it first: `cp` would mix the two skills.

In a new Claude Code session, type `/handoff`.

## What happens

1. Claude prepares a recap: git state, next action, suggested model. You pick **Launch**, **Edit** or **Cancel**.
2. After **Launch**, it commits the announced files (no push), writes `.herdr/handoff.json` and starts `router.sh` in the background.
3. `router.sh` waits until Claude is idle, then sends `/clear`, `/model` and `/effort` into the pane.
4. `/model` and `/effort` also change your defaults. So the script saves `model`, `effortLevel` and `modelSettings` from `~/.claude/settings.json` before, and puts them back after. A lock keeps two handoffs at the same time from getting in each other's way.
5. `handoff.json` becomes `resume.json`, and the new session is told to read it and carry on.

At the slightest doubt (agent busy, text being typed, `/clear` with no effect), the script stops and writes the reason to `.herdr/router.log`.

## Known limitations

- **Linux only.** `stat -c %Y` is GNU-specific (macOS: `stat -f %m`), and macOS ships neither `flock` nor `setsid`. Not tested on macOS.
- **The script types into your terminal.** Do not type in the pane during the switch (about ten seconds).
- **It depends on the Claude Code and Herdr interfaces.** An update can break it.
- **`/clear` is sometimes ignored.** The script tries once more, then aborts without losing anything.
- **`.herdr/` holds your paths and your work in progress.** The skill adds it to `.git/info/exclude`; do not publish it.
- The model names (`opus`, `sonnet`, `haiku`) are written in `SKILL.md`: adapt the table to your own use.

## Maintenance

A personal tool shared **as-is**, with no warranty and no support. Issues and forks are welcome; answers are not promised.

## License

[MIT](LICENSE)
