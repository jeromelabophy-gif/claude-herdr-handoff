#!/usr/bin/env bash
# router.sh — Herdr relay for the /handoff skill (Claude Code).
#
# Usage: bash router.sh <absolute path to .herdr/handoff.json> <Herdr pane id>
#
# Started detached by the skill just before its turn ends. Waits until the Claude
# agent in the pane is idle, then sends /clear, /model, /effort and the resume
# prompt. /model and /effort also save the choice as the global default in
# ~/.claude/settings.json: model, effortLevel and modelSettings are restored after.
#
# Behaviour checked on Claude Code 2.1.288 + herdr 0.9.3, then 2.1.353 + 0.9.5:
#   - `herdr pane run` does run slash commands (text + Enter).
#   - /model on a non-empty conversation opens a confirmation dialog (cache):
#     /clear must come before /model.
#   - /clear changes the session ref reported by `herdr agent get`. It comes from
#     the Herdr integration (`herdr integration install claude`), whose hook
#     exits silently when python3 is missing. Without it nothing could prove the
#     /clear, so nothing is sent.
#   - rewriting settings.json does not switch the running session back.
#   - /clear is sometimes swallowed with no effect (4 times out of 98, cause
#     unknown): a second try is enough. The screen is logged each time.
#   - the input is the last "❯" line on screen; a Claude Code suggestion shows
#     there as dimmed text (ESC[2m), real typing does not.

# shellcheck disable=SC2015  # "cmd && log … || log …": log cannot fail the rest
set -uo pipefail

HANDOFF="${1:?usage: router.sh <handoff.json> <pane_id>}"
PANE="${2:?usage: router.sh <handoff.json> <pane_id>}"
DIR="$(dirname "$HANDOFF")"
RESUME="$DIR/resume.json"
SETTINGS="$HOME/.claude/settings.json"
SETTINGS_LOCK="$HOME/.claude/.handoff-settings.lock"
LOG="$DIR/router.log"

log() { printf '%s [router %s] %s\n' "$(date '+%F %T')" "$$" "$*" >>"$LOG"; }
die() { log "ABORT: $*"; exit 1; }

status_of() { herdr agent get "$PANE" 2>/dev/null | jq -r '.result.agent.agent_status // "absent"'; }
session_of() { herdr agent get "$PANE" 2>/dev/null | jq -r '.result.agent.agent_session.value // ""'; }
kind_of() { herdr agent get "$PANE" 2>/dev/null | jq -r '.result.agent.agent // ""'; }
at_rest() { case "$(status_of)" in idle | done) return 0 ;; *) return 1 ;; esac; }

# Text actually typed in the input, without the dimmed suggestion. The bytes are
# passed to sed as they are: Alpine's sed does not understand \x1b.
input_of() {
  local esc=$'\x1b' nbsp=$'\xc2\xa0'
  herdr pane read "$PANE" --source visible --format ansi 2>/dev/null | grep -a '❯' | tail -n 1 | tr -d '\r' |
    LC_ALL=C sed -e "s/${esc}\[2m[^${esc}]*//g" -e "s/${esc}\[[0-9;]*m//g" \
      -e 's/^.*❯//' -e "s/${nbsp}/ /g" -e 's/^ *//' -e 's/ *$//'
}

exec 9>"$DIR/router.lock"
flock -n 9 || die "another router is already running on $DIR"

log "start (pane $PANE, file $HANDOFF)"
command -v herdr >/dev/null || die "herdr not found"
command -v jq >/dev/null || die "jq not found"
[ -f "$HANDOFF" ] || die "$HANDOFF not found"
jq -e . "$HANDOFF" >/dev/null 2>&1 || die "$HANDOFF is not valid JSON"

MODEL=$(jq -r '.recommended_model // ""' "$HANDOFF")
EFFORT=$(jq -r '.recommended_effort // ""' "$HANDOFF")
NEXT=$(jq -r '.next_action // ""' "$HANDOFF" | tr '\n' ' ')
[ -n "$NEXT" ] || die "next_action is empty"
if [ -n "$MODEL" ] && ! [[ "$MODEL" =~ ^(opus|sonnet|haiku|fable|claude-[a-z0-9-]+)(\[1m\])?$ ]]; then
  die "model rejected: $MODEL"
fi
if [ -n "$EFFORT" ] && ! [[ "$EFFORT" =~ ^(low|medium|high|xhigh|max)$ ]]; then
  die "effort rejected: $EFFORT"
fi

[ "$(kind_of)" = "claude" ] || die "pane $PANE does not host a claude agent"
SESSION_BEFORE=$(session_of)
[ -n "$SESSION_BEFORE" ] || die "no session ref for $PANE, nothing sent (Herdr integration missing, or python3 missing? herdr integration install claude)"

# 1. Wait for the turn to end: idle or done, stable for 2 s. Never blocked.
ready=0
for _ in 1 2 3 4 5; do
  herdr agent wait "$PANE" --until idle --until "done" --timeout 600000 >/dev/null 2>&1 || die "agent never became idle (10 min timeout)"
  sleep 2
  if at_rest; then ready=1; break; fi
done
[ "$ready" = 1 ] || die "agent unstable, nothing sent"
log "agent idle"

# 2. Snapshot of the settings /model and /effort overwrite. settings.json is shared
#    by every pane: one router at a time from here to the restore, otherwise one
#    takes the other's temporary setting for the default.
exec 8>"$SETTINGS_LOCK" || die "cannot open lock $SETTINGS_LOCK, nothing sent"
flock -w 120 8 || die "another router has held $SETTINGS for 2 min, nothing sent"
at_rest || die "agent went back to work while waiting for the lock, nothing sent"
SNAP=""
if [ -f "$SETTINGS" ]; then
  SNAP=$(jq -c '{has_model: has("model"), model, has_eff: has("effortLevel"), effortLevel,
                 has_ms: has("modelSettings"), modelSettings}' "$SETTINGS" 2>/dev/null) ||
    die "$SETTINGS cannot be read, nothing sent"
fi

restore_settings() {
  [ -n "$SNAP" ] || return 0
  # Wait until Claude Code has finished writing (mtime stable for 2 s, 10 s max).
  local prev now i
  prev=$(stat -c %Y "$SETTINGS")
  for i in $(seq 1 10); do
    sleep 1
    now=$(stat -c %Y "$SETTINGS")
    if [ "$now" = "$prev" ] && [ "$i" -ge 2 ]; then break; fi
    prev=$now
  done
  if jq --argjson s "$SNAP" '
      (if $s.has_model then .model = $s.model else del(.model) end)
    | (if $s.has_eff then .effortLevel = $s.effortLevel else del(.effortLevel) end)
    | (if $s.has_ms then .modelSettings = $s.modelSettings else del(.modelSettings) end)
  ' "$SETTINGS" >"$SETTINGS.handoff-tmp" 2>/dev/null && mv "$SETTINGS.handoff-tmp" "$SETTINGS"; then
    log "global default restored in $SETTINGS"
  else
    rm -f "$SETTINGS.handoff-tmp"
    log "FAILED to restore $SETTINGS (check model/effortLevel/modelSettings)"
  fi
}

# 3. /clear, proven by a new session ref. Two tries.
wait_cleared() {
  local _
  for _ in $(seq 1 15); do
    sleep 1
    s=$(session_of)
    if [ -n "$s" ] && [ "$s" != "$SESSION_BEFORE" ]; then return 0; fi
  done
  return 1
}
herdr pane run "$PANE" "/clear" >/dev/null 2>&1 || die "/clear not sent"
if ! wait_cleared; then
  typed=$(input_of)
  log "/clear had no effect, input \"$typed\", state $(status_of), bottom of screen: $(herdr pane read "$PANE" --source visible 2>/dev/null | grep -v '^[[:space:]]*$' | tail -n 8 | tr '\n' '|')"
  at_rest || die "/clear had no effect and the agent went back to work ($SESSION_BEFORE)"
  case "$typed" in
    "") herdr pane run "$PANE" "/clear" >/dev/null 2>&1 ;;
    /clear) herdr pane send-keys "$PANE" enter >/dev/null 2>&1 ;;
    *) die "/clear had no effect and text is being typed, left untouched ($SESSION_BEFORE)" ;;
  esac || die "second /clear not sent"
  wait_cleared || die "/clear had no effect after two tries, session ref unchanged ($SESSION_BEFORE)"
fi
log "context cleared (session $SESSION_BEFORE -> $s)"
sleep 1

# 4. Model, then effort (the session effort survives a model change).
if [ -n "$MODEL" ]; then
  herdr pane run "$PANE" "/model $MODEL" >/dev/null 2>&1 && log "/model $MODEL sent" || log "/model $MODEL not sent"
  sleep 2
fi
if [ -n "$EFFORT" ]; then
  herdr pane run "$PANE" "/effort $EFFORT" >/dev/null 2>&1 && log "/effort $EFFORT sent" || log "/effort $EFFORT not sent"
  sleep 2
fi
if [ "$(status_of)" = "blocked" ]; then
  log "dialog open after /model or /effort: Esc"
  herdr agent send-keys "$PANE" esc >/dev/null 2>&1
  sleep 1
fi
if [ -n "$MODEL$EFFORT" ]; then restore_settings; fi
exec 8>&-

# 5. Resume prompt, on one line. The file is renamed first so the prompt quotes
#    its final path. No "handoff" or "clear" in the prompt: the new session must
#    not start this skill again.
mv "$HANDOFF" "$RESUME" || die "cannot rename $HANDOFF -> $RESUME"
PROMPT="[RESUME] Continuing from a previous session. First read $RESUME (status, summary, pending_decisions, working_files), then run next_action: $NEXT"
if herdr agent prompt "$PANE" "$PROMPT" --wait --until working --until blocked --timeout 20000 >/dev/null 2>&1; then
  log "resume prompt submitted, agent working"
else
  log "resume prompt sent, start not confirmed (check the pane)"
fi
log "done"
