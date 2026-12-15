#!/usr/bin/env bash
# stop-gate.sh - "stop" hook for the gated agent workflow (Grok Build and Claude Code).
#
# A thin wrapper: it decides whether this stop is one to gate, then runs `wf.sh gate` (the wf-build
# skill's script, which owns the checks, the logs and the red-run cap) and turns a red result into a
# message that sends the writer back to work. The real enforcement is `wf.sh commit`, which refuses to
# commit a slice that is not green on its exact tree; this hook is the backstop for a writer that stops
# mid-slice.
#
# Gates only when .workflow/active.env has PHASE=build and the current slice (SLICE) has
# STATUS=implementing in $WORK_DIR/slices/<SLICE>.env (set by `wf.sh lock`, cleared by commit or brief).
# Which stop is gated, by BUILD_MODE in .workflow/config.env:
#   chat (default; older values nested/inline count as chat): the main agent's stop (Grok Build "stop",
#     Claude Code "Stop"). Subagent stops (the verifier, researchers) are never gated.
#   subagent: the "subagentStop" of the slice-builder subagent (Grok Build). Claude Code always
#     gates its main Stop.
# Hosts: the Grok Build app (Cursor-style JSON from before the rename, answered with followup_message), the Grok
#   Build engine (CLI/TUI; "hookEventName" in the input, Claude-compatible "decision":"block" output; it
#   also loads .cursor/hooks.json and .claude/settings.json, and ends a turn after 8 continuations), and
#   Claude Code.
# Exit codes of `wf.sh gate`: 0 green (silent), 1 red, 3 locked test changed, 4 red-run cap reached,
#   2 cannot run. Past the cap the hook stays silent, so the agent can stop and run `wf.sh brief`.
#
# Input  (stdin): JSON from Grok Build, e.g. {"status":"completed","loop_count":0,"workspace_roots":[...]}
#                 (subagentStop adds "subagent_type"), or from Claude Code
#                 {"hook_event_name":"Stop","stop_hook_active":false,"cwd":"..."}.
# Output (stdout): nothing, or {"followup_message":"..."} (Grok Build) / {"decision":"block","reason":"..."}
#                 or {"continue":false,"stopReason":"..."} (Claude Code). Always exits 0.
# Dependencies: bash, git, sed, grep, awk, tr. No jq.

set -u
HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"

INPUT="$(cat 2>/dev/null || true)"
FLAT="$(printf '%s' "$INPUT" | tr -d '\r\n')"

STATUS="$(printf '%s' "$FLAT" | sed -n 's/.*"status"[[:space:]]*:[[:space:]]*"\([A-Za-z_]*\)".*/\1/p')"
HOST=cursor
case "$FLAT" in
  *'"hookEventName"'*) HOST=grok ;;      # Grok Build engine (CLI/TUI): camelCase common fields
  *'"stop_hook_active"'*|*'"hook_event_name"'*:*'"Stop"'*|*'"hook_event_name"'*:*'"SubagentStop"'*) HOST=claude ;;
esac
EVENT=stop
SUBAGENT_TYPE=""
if [ "$HOST" = grok ]; then
  # Grok sends both keys: hook_event_name "Stop"/"SubagentStop", hookEventName "stop"/"subagent_stop".
  SUBAGENT_TYPE="$(printf '%s' "$FLAT" | sed -n 's/.*"subagentType"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
  printf '%s' "$FLAT" | grep -Eqi '"hook_?event_?name"[[:space:]]*:[[:space:]]*"(subagent_?stop|subagent_?end)"' && EVENT=subagentStop
  # A Stop also fires at session end; there is no turn left to continue, so do not gate it.
  case "$FLAT" in *'"reason"'*:*'"channel_closed"'*|*'"reason"'*:*'"shutdown"'*) exit 0 ;; esac
  STATUS=completed
elif [ "$HOST" = cursor ]; then
  SUBAGENT_TYPE="$(printf '%s' "$FLAT" | sed -n 's/.*"subagent_type"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
  if [ -n "$SUBAGENT_TYPE" ] || printf '%s' "$FLAT" | grep -q '"hook_event_name"[[:space:]]*:[[:space:]]*"subagentStop"'; then
    EVENT=subagentStop
  fi
fi
if [ "$HOST" = claude ]; then
  # Claude Code gates only its main Stop: its subagents (the verifier, researchers) never write a slice.
  printf '%s' "$FLAT" | grep -q '"hook_event_name"[[:space:]]*:[[:space:]]*"SubagentStop"' && exit 0
  STATUS=completed
fi

# Find the project: the first candidate folder (or one of its parents) that has .workflow/active.env.
# Candidates: Claude Code's CLAUDE_PROJECT_DIR, then every workspace root Grok Build passes in, then the
# hook's "cwd" (Claude's follows the agent's cd, so it may be a subfolder or a nested repo), then
# the current directory. A candidate that does not exist is skipped.
CANDIDATES=()
[ "$HOST" = claude ] && [ -n "${CLAUDE_PROJECT_DIR:-}" ] && CANDIDATES+=("$CLAUDE_PROJECT_DIR")
ROOTS="$(printf '%s' "$FLAT" | sed -n 's/.*"workspace_roots"[[:space:]]*:[[:space:]]*\[\([^]]*\)\].*/\1/p')"
if [ -n "$ROOTS" ]; then
  ROOTS="$(printf '%s' "$ROOTS" | sed 's/"[[:space:]]*,[[:space:]]*"/","/g')"
  ROOTS_NL="${ROOTS//\",\"/\"$'\n'\"}"     # one root per line (bash, so it works with BSD sed too)
  while IFS= read -r r; do
    r="$(printf '%s' "$r" | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')"
    [ -n "$r" ] && CANDIDATES+=("$r")
  done <<EOF_ROOTS
${ROOTS_NL}
EOF_ROOTS
fi
CWD_IN="$(printf '%s' "$FLAT" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
[ -n "$CWD_IN" ] && CANDIDATES+=("$CWD_IN")
CANDIDATES+=("$(pwd)")

ROOT=""
for c in "${CANDIDATES[@]}"; do
  d="$(cd "$c" 2>/dev/null && pwd)" || continue
  while [ -n "$d" ]; do
    if [ -f "$d/.workflow/active.env" ]; then ROOT="$d"; break 2; fi
    [ "$d" = "/" ] && break
    # Stop at the top of the outermost git repo: never pick up a .workflow/ from an unrelated folder above it.
    if [ -e "$d/.git" ] && ! git -C "$(dirname "$d")" rev-parse --is-inside-work-tree >/dev/null 2>&1; then break; fi
    d="$(dirname "$d")"
  done
done
[ -n "$ROOT" ] || exit 0      # no work item in progress anywhere we can see
cd "$ROOT" || exit 0

ACTIVE=".workflow/active.env"
[ -f "$ACTIVE" ] || exit 0
active_get() { # KEY=VALUE from active.env, without executing it
  sed -n "s/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}$1=//p" "$ACTIVE" | tail -n 1 \
    | sed -e 's/[[:space:]]*#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/"
}
[ "$(active_get PHASE)" = build ] || exit 0
[ "$STATUS" = completed ] || exit 0
WORK_DIR="$(active_get WORK_DIR)"; [ -n "$WORK_DIR" ] || exit 0
SLICE="$(active_get SLICE | tr -cd 'A-Za-z0-9_.-')"; [ -n "$SLICE" ] || exit 0
SLICE_ENV="$WORK_DIR/slices/${SLICE}.env"
slice_get() { sed -n "s/^[[:space:]]*$1=//p" "$SLICE_ENV" 2>/dev/null | tail -n 1 | sed -e 's/^"\(.*\)"$/\1/' -e 's/[[:space:]]*$//'; }
[ "$(slice_get STATUS)" = implementing ] || exit 0

BUILD_MODE=""; MAX_STOP_RUNS=""
# shellcheck disable=SC1091
[ -f .workflow/config.env ] && . .workflow/config.env
case "${MAX_STOP_RUNS:-}" in ''|*[!0-9]*) MAX_STOP_RUNS=3 ;; esac

# Which stop gates (see the header).
if [ "$HOST" != claude ]; then
  if [ "${BUILD_MODE:-chat}" = subagent ]; then
    [ "$EVENT" = subagentStop ] || exit 0
    case "$SUBAGENT_TYPE" in slice-builder|*:slice-builder|*/slice-builder) ;;
      *) printf '%s' "$FLAT" | grep -Eq '"(task|description)"[[:space:]]*:[[:space:]]*"[[:space:]]*\[slice-builder' || exit 0 ;;
    esac
  else
    [ "$EVENT" = stop ] || exit 0
  fi
fi

ESC="$(printf '\033')"

# Print the message $1 as JSON on stdout, in the host's format. With $2=stop, Claude Code is told to
# stop the agent and show the message to the user (Grok Build has no equivalent, so it gets a follow-up).
emit() {
  local kind="${2:-continue}"
  local cleaned
  cleaned="$(printf '%s' "$1" \
    | sed "s/${ESC}\[[0-9;?]*[A-Za-z]//g" \
    | LC_ALL=C tr -d '\000-\010\013-\037\177')"
  if command -v iconv >/dev/null 2>&1; then
    cleaned="$(printf '%s' "$cleaned" | iconv -c -f UTF-8 -t UTF-8 2>/dev/null || printf '%s' "$cleaned")"
  fi
  printf '%s' "$cleaned" | awk -v host="$HOST" -v kind="$kind" '
    BEGIN { ORS = ""
      if (host != "cursor" && kind == "stop") printf "{\"continue\":false,\"stopReason\":\""
      else if (host != "cursor") printf "{\"decision\":\"block\",\"reason\":\""
      else printf "{\"followup_message\":\"" }
    {
      gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, "\\t")
      if (NR > 1) printf "\\n"
      printf "%s", $0
    }
    END { print "\"}\n" }'
}

# Past the cap the agent has been told to stop and brief: let it stop.
REDS="$(slice_get RED_RUNS)"; case "$REDS" in ''|*[!0-9]*) REDS=0 ;; esac
[ "$REDS" -ge "$MAX_STOP_RUNS" ] && exit 0

WF="$HOOK_DIR/../skills/wf-build/scripts/wf.sh"
if [ ! -f "$WF" ]; then
  emit "stop-gate: cannot find the wf-build script at ${WF}, so ${SLICE} was not checked. Tell the user the kit install is incomplete (re-install or /wf-update)." stop
  exit 0
fi
OUT="$(bash "$WF" gate "$SLICE" 2>&1)"; RC=$?
if [ "$EVENT" = subagentStop ]; then
  NEXT_STEP="Fix it and end your run again; at a cap, return RESULT: ESCALATE with the reason."
else
  NEXT_STEP="Fix it, then carry on with the slice (wf.sh gate, verify, commit)."
fi
case "$RC" in
  0) exit 0 ;;
  1|3) emit "The gate is red for ${SLICE} (wf.sh gate). ${NEXT_STEP}
${OUT}" ;;
  4) emit "${OUT}
Stop changing code now. Run wf.sh brief ${SLICE} with the reason above, fill in the brief and show it to the user." ;;
  *) emit "stop-gate: wf.sh gate could not run for ${SLICE} (exit ${RC}). Stop and tell the user:
${OUT}" stop ;;
esac
exit 0
