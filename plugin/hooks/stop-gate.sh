#!/usr/bin/env bash
# stop-gate.sh - "stop" hook for the agentic workflow kit (Cursor and Claude Code).
#
# Runs after every agent turn (Cursor "stop", Claude Code "Stop") and after every subagent run
# (Cursor "subagentStop"). Does nothing unless a work item is in the build phase. Which event gates
# depends on BUILD_MODE in .workflow/config.env:
#   Cursor, BUILD_MODE nested or inline: only subagentStop from the slice-builder subagent (the run cap
#     is counted per slice in $WORK_DIR/.stop-runs-<SLICE>); the main chat's stop is silent.
#   Cursor, BUILD_MODE unset (repos set up before v1.5): the main agent's stop, and the slice-builder.
#   Claude Code: the main agent's Stop (its subagents cannot launch subagents; the chat builds).
#   A builder that is escalating writes $WORK_DIR/.builder-escalated-<SLICE> (older kits:
#     .builder-escalated) and is not gated.
# Parallel slices (v2): the builder's prompt starts with the tag [slice-builder <SLICE>]. The hook reads
#   $WORK_DIR/slices/<SLICE>.env (WORKTREE, LOCK_SHA) and runs the locked-test check, BUILD_CMD and
#   TEST_CMD inside that slice's worktree. While a wave runs (WAVE=... in active.env) a builder stop it
#   cannot tie to a slice and its worktree fails closed: the builder is told to escalate.
# When it gates it:
#   1. refuses edits to locked tests (asks the agent to restore them). One exception (LOCK_OVERRIDES=true,
#      the default): a test locked by ANOTHER slice may change when the builder recorded the override as
#      "<path>|<owning slice>|<reason>" in $WORK_DIR/slices/<SLICE>.overrides. A slice's own locked tests
#      never change.
#   2. runs BUILD_CMD, TEST_CMD, then LINT_CMD (from .workflow/config.env), logging the working-tree hash
#      ("# tree <hash>") so a later check can reuse a green run of the same tree,
#      then the diff guard (diff-guard.sh, beside this script; DIFF_GUARD=true): the lines this slice adds,
#      against its BASE_SHA, must not add a suppression, a skipped test, a weakened CI step or a loosened
#      lint config, unless $WORK_DIR/allowed-suppressions.txt lists it with the user's decision,
#   3. on failure, auto-submits a follow-up telling the agent to fix the code,
#   4. after MAX_STOP_RUNS failing runs, tells the agent to stop and /wf-escalate. It stops earlier when the
#      same failure (same failing lines, numbers ignored) comes back MAX_SAME_FAILURE runs in a row
#      (default 3): retrying an identical failure does not converge. State: ${COUNT_FILE}.same.
#
# Input  (stdin): JSON from Cursor, e.g. {"status":"completed","loop_count":0,"workspace_roots":[...]}
#                 (subagentStop adds "hook_event_name":"subagentStop" and "subagent_type":"slice-builder"),
#                 or from Claude Code, e.g. {"hook_event_name":"Stop","stop_hook_active":false,"cwd":"..."}.
# Output (stdout): nothing, or a message for the agent: {"followup_message":"..."} for Cursor,
#                 {"decision":"block","reason":"..."} for Claude Code. Always exits 0.
# Dependencies: bash, git, sed, grep, awk, tr, sort, paste, mktemp. No jq.

set -u
HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"

INPUT="$(cat 2>/dev/null || true)"
FLAT="$(printf '%s' "$INPUT" | tr -d '\r\n')"

STATUS="$(printf '%s' "$FLAT" | sed -n 's/.*"status"[[:space:]]*:[[:space:]]*"\([A-Za-z_]*\)".*/\1/p')"
LOOP_COUNT="$(printf '%s' "$FLAT" | sed -n 's/.*"loop_count"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p')"
case "$LOOP_COUNT" in ''|*[!0-9]*) LOOP_COUNT=0 ;; esac

# Claude Code sends hook_event_name "Stop" and stop_hook_active (true when Claude is already
# continuing because of this hook). It has no status or loop_count, so the run count is kept in a file.
HOST=cursor
case "$FLAT" in *'"stop_hook_active"'*|*'"hook_event_name"'*:*'"Stop"'*) HOST=claude ;; esac
# Cursor subagentStop: which subagent finished. Plugin agents may be namespaced (plugin:slice-builder).
EVENT=stop
SUBAGENT_TYPE=""
if [ "$HOST" = cursor ]; then
  SUBAGENT_TYPE="$(printf '%s' "$FLAT" | sed -n 's/.*"subagent_type"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
  if [ -n "$SUBAGENT_TYPE" ] || printf '%s' "$FLAT" | grep -q '"hook_event_name"[[:space:]]*:[[:space:]]*"subagentStop"'; then
    EVENT=subagentStop
  fi
fi
STOP_ACTIVE=false
if [ "$HOST" = claude ]; then
  STATUS=completed
  printf '%s' "$FLAT" | grep -q '"stop_hook_active"[[:space:]]*:[[:space:]]*true' && STOP_ACTIVE=true
fi

# Find the project: the first candidate folder (or one of its parents) that has .workflow/active.env.
# Candidates: Claude Code's CLAUDE_PROJECT_DIR, then every workspace root Cursor passes in, then the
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

# Read KEY=VALUE from active.env without executing it.
active_get() {
  sed -n "s/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}$1=//p" "$ACTIVE" | tail -n 1 \
    | sed -e 's/[[:space:]]*#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
          -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/"
}

PHASE="$(active_get PHASE)"
[ "$PHASE" = "build" ] || exit 0
[ "$STATUS" = "completed" ] || exit 0

WORK_DIR="$(active_get WORK_DIR)"
SLICE="$(active_get SLICE)"
LOCK_SHA="$(active_get LOCK_SHA)"
[ -n "$WORK_DIR" ] || WORK_DIR=".workflow"
mkdir -p "$WORK_DIR" 2>/dev/null || true

BUILD_CMD=""
TEST_CMD=""
LINT_CMD=""
DIFF_GUARD=""
DIFF_GUARD_EXCLUDE=""
DIFF_GUARD_EXTRA=""
MAX_STOP_RUNS=""
MAX_SAME_FAILURE=""
BUILD_MODE=""
LOCK_OVERRIDES=""
# shellcheck disable=SC1091
if [ -f ".workflow/config.env" ]; then . ".workflow/config.env"
elif [ -f ".cursor/workflow.env" ]; then . ".cursor/workflow.env"   # older copy-in installs
fi
case "${MAX_STOP_RUNS:-}" in ''|*[!0-9]*) MAX_STOP_RUNS=5 ;; esac
case "${MAX_SAME_FAILURE:-}" in ''|*[!0-9]*) MAX_SAME_FAILURE=3 ;; esac   # 0 turns the check off

# Which event gates: see the header.
IS_BUILDER=false
case "$SUBAGENT_TYPE" in slice-builder|*:slice-builder|*/slice-builder) IS_BUILDER=true ;; esac
# Fallback when Cursor reports no type or a generic one: the orchestrator starts every builder prompt
# with the tag [slice-builder], so look for it at the start of the task or description field.
if [ "$IS_BUILDER" = false ] && [ "$EVENT" = subagentStop ]; then
  printf '%s' "$FLAT" | grep -Eq '"(task|description)"[[:space:]]*:[[:space:]]*"[[:space:]]*\[slice-builder([[:space:]]+[A-Za-z0-9_.-]+)?\]' && IS_BUILDER=true
fi
# The slice this builder ran, from its prompt tag [slice-builder <SLICE>], and where it ran.
TAG_SLICE=""
LOCK_SRC=".workflow/active.env"
WAVE="$(active_get WAVE)"
RUN_DIR="$ROOT"
SLICE_TAGGED=false
if [ "$EVENT" = subagentStop ] && [ "$IS_BUILDER" = true ]; then
  TAG_SLICE="$(printf '%s' "$FLAT" | grep -Eo '"(task|description)"[[:space:]]*:[[:space:]]*"[[:space:]]*\[slice-builder[[:space:]]+[A-Za-z0-9_.-]+\]' | head -n 1 | sed -E 's/.*\[slice-builder[[:space:]]+([A-Za-z0-9_.-]+)\]$/\1/')"
  if [ -n "$TAG_SLICE" ]; then SLICE="$TAG_SLICE"; SLICE_TAGGED=true; fi
fi
if [ "$HOST" = claude ]; then
  :                                        # Claude Code registers only Stop: the main agent builds
elif [ "$EVENT" = subagentStop ]; then
  [ "$IS_BUILDER" = true ] || exit 0       # reviewers, verifier, orchestrators: never gated
  # The builder is handing back an escalation: do not push it into another fix.
  [ -e "$WORK_DIR/.builder-escalated-$(printf '%s' "${SLICE:-slice}" | tr -cd 'A-Za-z0-9_.-')" ] && exit 0
  [ -e "$WORK_DIR/.builder-escalated" ] && exit 0
else
  # Cursor main agent: gated only for repos set up before BUILD_MODE existed. With BUILD_MODE set
  # (nested or inline) the slice-builder subagent does the building and is gated instead.
  [ -z "${BUILD_MODE:-}" ] || exit 0
fi
# What the agent should do at the cap: the builder hands back to the orchestrator; the main agent escalates.
if [ "$EVENT" = subagentStop ]; then
  ESCALATE_HOW="Return RESULT: ESCALATE with reason \"stop-hook cap\" to the orchestrator"
  LOCK_ESCALATE="return RESULT: ESCALATE with reason \"locked test wrong\" (do not edit or loosen the test)"
  CAP_LOCK_HOW="Return RESULT: ESCALATE with reason \"locked tests edited\" and the diff; the user decides whether to restore them."
else
  CAP_LOCK_HOW="Tell the user the locked tests were edited, show the diff, and let them decide (restore, or /wf-escalate if a locked test is wrong)."
  LOCK_ESCALATE="run /wf-escalate (do not edit or loosen the test)"
  ESCALATE_HOW="Run /wf-escalate with reason \"stop-hook cap\""
fi
[ "$MAX_STOP_RUNS" -ge 1 ] || MAX_STOP_RUNS=1

ESC="$(printf '\033')"

# Print the message $1 as JSON on stdout, in the host's format. With $2=stop, Claude Code is told to
# stop the agent and show the message to the user (Cursor has no equivalent, so it gets a follow-up).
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
      if (host == "claude" && kind == "stop") printf "{\"continue\":false,\"stopReason\":\""
      else if (host == "claude") printf "{\"decision\":\"block\",\"reason\":\""
      else printf "{\"followup_message\":\"" }
    {
      gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, "\\t")
      if (NR > 1) printf "\\n"
      printf "%s", $0
    }
    END { print "\"}\n" }'
}

# Parallel slices: find the slice's worktree and lock commit. Fail closed when a wave is running and this
# builder cannot be tied to a slice and its worktree (the gate would otherwise test the wrong tree).
if [ "$EVENT" = subagentStop ]; then
  SAFE_SLICE="$(printf '%s' "${SLICE:-}" | tr -cd 'A-Za-z0-9_.-')"
  SLICE_ENV="$WORK_DIR/slices/${SAFE_SLICE}.env"
  if [ "$SLICE_TAGGED" = true ] && [ -f "$SLICE_ENV" ]; then
    WT="$(sed -n 's/^[[:space:]]*WORKTREE=//p' "$SLICE_ENV" | tail -n 1 | sed -e 's/^"\(.*\)"$/\1/' -e 's/[[:space:]]*$//')"
    SL="$(sed -n 's/^[[:space:]]*LOCK_SHA=//p' "$SLICE_ENV" | tail -n 1 | sed -e 's/^"\(.*\)"$/\1/' -e 's/[[:space:]]*$//')"
    SB="$(sed -n 's/^[[:space:]]*BASE_SHA=//p' "$SLICE_ENV" | tail -n 1 | sed -e 's/^"\(.*\)"$/\1/' -e 's/[[:space:]]*$//')"
    if [ -z "$WT" ] && [ -n "$WAVE" ]; then
      emit "stop-gate: ${SLICE_ENV} has no WORKTREE while a wave of slices is running (WAVE=${WAVE}), so the build cannot be checked in the right folder. Stop changing code and return RESULT: ESCALATE with reason \"hook cannot find worktree\"."
      exit 0
    fi
    if [ -n "$WT" ]; then
      if [ -d "$WT" ]; then RUN_DIR="$(cd "$WT" && pwd)"
      else
        emit "stop-gate: the worktree for ${SLICE} (${WT}, from ${SLICE_ENV}) does not exist, so the build cannot be checked. Stop changing code and return RESULT: ESCALATE with reason \"hook cannot find worktree\"."
        exit 0
      fi
    fi
    # Before this slice locks its tests, check the merged slices' locked tests against its base commit.
    LOCK_SHA="${SL:-$SB}"
    LOCK_SRC="$SLICE_ENV"
  elif [ -n "$WAVE" ]; then
    emit "stop-gate: a wave of slices is running (WAVE=${WAVE}) but this builder cannot be tied to one: its prompt must start with [slice-builder <SLICE>] and ${WORK_DIR}/slices/<SLICE>.env must exist. The build was not checked. Stop changing code and return RESULT: ESCALATE with reason \"hook cannot identify slice\"."
    exit 0
  fi
fi

# Claude Code: count this hook's consecutive runs in a file (reset when Claude stops on its own).
# Cursor subagentStop: count failing runs per slice in a file, across every slice-builder launched for
# it (fix rounds included), because each new subagent starts again at loop_count 0.
COUNT_FILE="$WORK_DIR/.stop-runs"
if [ "$EVENT" = subagentStop ]; then
  COUNT_FILE="$WORK_DIR/.stop-runs-$(printf '%s' "${SLICE:-slice}" | tr -cd 'A-Za-z0-9_.-')"
  LOOP_COUNT="$(cat "$COUNT_FILE" 2>/dev/null || echo 0)"
  case "$LOOP_COUNT" in ''|*[!0-9]*) LOOP_COUNT=0 ;; esac
  if ! { echo $((LOOP_COUNT + 1)) > "$COUNT_FILE"; } 2>/dev/null; then
    emit "stop-gate: cannot write ${COUNT_FILE}, so the run cap cannot be enforced. Stop changing code and return RESULT: ESCALATE with reason \"hook cannot count runs\" (check that ${WORK_DIR} is writable)."
    exit 0
  fi
elif [ "$HOST" = claude ]; then
  if [ "$STOP_ACTIVE" = true ]; then
    LOOP_COUNT="$(cat "$COUNT_FILE" 2>/dev/null || echo 0)"
    case "$LOOP_COUNT" in ''|*[!0-9]*) LOOP_COUNT=0 ;; esac
  else
    LOOP_COUNT=0
  fi
  if ! { echo $((LOOP_COUNT + 1)) > "$COUNT_FILE"; } 2>/dev/null; then
    # Without a run count there is no cap, so never keep the agent going: stop and tell the user.
    emit "stop-gate: cannot write ${COUNT_FILE}, so the run cap cannot be enforced. Stopping. Check that ${WORK_DIR} is writable, then continue." stop
    exit 0
  fi
fi
PAST_CAP=false
[ "$LOOP_COUNT" -ge "$MAX_STOP_RUNS" ] && PAST_CAP=true

RUN_NO=$((LOOP_COUNT + 1))
SLICE_LABEL="${SLICE:-current slice}"

# 1. Locked tests must not change (committed or uncommitted).
# Lines are "<SLICE>|<path>" (v2) or a bare "<path>" (older kits). Every merged slice's tests, plus this
# slice's own (written to slices/<SLICE>.locked until the slice is merged), are checked against this
# slice's lock commit: its branch starts from the development branch, which holds every merged lock.
# Overrides: a test locked by another slice may change only when this slice recorded it, with a reason, in
# slices/<SLICE>.overrides ("<path>|<owning slice>|<reason>"). This slice's own locked tests never change.
SAFE_LOCK_SLICE="$(printf '%s' "${SLICE:-}" | tr -cd 'A-Za-z0-9_.-')"
LOCK_LIST="$WORK_DIR/locked-tests.txt"
OWN_LIST="$WORK_DIR/slices/${SAFE_LOCK_SLICE}.locked"
OVR_LIST="$WORK_DIR/slices/${SAFE_LOCK_SLICE}.overrides"
trim() { printf '%s' "$1" | sed -e 's/\r$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'; }
if [ -n "$LOCK_SHA" ] && { [ -f "$LOCK_LIST" ] || [ -f "$OWN_LIST" ]; }; then
  LOCKED=()
  OWN_PATHS=""
  for f in "$LOCK_LIST" "$OWN_LIST"; do
    [ -f "$f" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      line="$(trim "$line")"
      case "$line" in ''|'#'*) continue ;; esac
      owner=""
      case "$line" in *'|'*) owner="$(trim "${line%%|*}")"; line="${line#*|}" ;; esac
      line="$(trim "$line")"
      [ -n "$line" ] || continue
      LOCKED+=("$line")
      if [ "$f" = "$OWN_LIST" ] || { [ -n "$owner" ] && [ "$owner" = "${SLICE:-}" ]; }; then
        OWN_PATHS="${OWN_PATHS}${line}
"
      fi
    done < "$f"
  done
  # Recorded overrides (path, owner and a reason all present; never one of this slice's own tests).
  OVR_PATHS=""
  if [ "${LOCK_OVERRIDES:-true}" != false ] && [ -f "$OVR_LIST" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      line="$(trim "$line")"
      case "$line" in ''|'#'*) continue ;; esac
      opath="$(trim "${line%%|*}")"; rest="${line#*|}"
      [ "$rest" != "$line" ] || continue
      oowner="$(trim "${rest%%|*}")"; oreason="${rest#*|}"
      [ "$oreason" != "$rest" ] || continue
      oreason="$(trim "$oreason")"
      { [ -n "$opath" ] && [ -n "$oowner" ] && [ -n "$oreason" ]; } || continue
      [ "$oowner" != "${SLICE:-}" ] || continue
      printf '%s' "$OWN_PATHS" | grep -Fxq -- "$opath" && continue
      OVR_PATHS="${OVR_PATHS}${opath}
"
    done < "$OVR_LIST"
  fi
  if [ "${#LOCKED[@]}" -gt 0 ]; then
    if ! git -C "$RUN_DIR" rev-parse -q --verify "${LOCK_SHA}^{commit}" >/dev/null 2>&1; then
      emit "stop-gate: LOCK_SHA=${LOCK_SHA} in ${LOCK_SRC} is not a commit in this repo, so locked tests cannot be checked. Stop and tell the user; do not edit tests. Fix ${LOCK_SRC} (LOCK_SHA = the 'test(<slice>): lock failing tests' commit) or run /wf-escalate."
      exit 0
    fi
    GIT_IN=""
    [ "$RUN_DIR" = "$ROOT" ] || GIT_IN="-C \"${RUN_DIR}\" "
    ALL_CHANGED="$(git -C "$RUN_DIR" diff --name-only "$LOCK_SHA" -- "${LOCKED[@]}" 2>&1)"
    # Drop the recorded overrides of other slices' tests; whatever is left must be restored.
    CHANGED=""
    BLOCKED=()
    while IFS= read -r cf; do
      [ -n "$cf" ] || continue
      if [ -n "$OVR_PATHS" ] && printf '%s' "$OVR_PATHS" | grep -Fxq -- "$cf"; then continue; fi
      CHANGED="${CHANGED}${cf}
"
      BLOCKED+=("$cf")
    done <<EOF_CHANGED
$ALL_CHANGED
EOF_CHANGED
    CHANGED="${CHANGED%
}"
    if [ -n "$CHANGED" ]; then
      FILES="$(printf '%s ' "${BLOCKED[@]}")"
      if [ "${LOCK_OVERRIDES:-true}" != false ]; then
        OVR_HOW="
If a test locked by an EARLIER slice truly conflicts with this slice's acceptance criteria (both cannot hold),
you may override it instead: keep the change minimal, never delete or skip the test, add the line
  <path>|<owning slice>|<why both cannot hold>
to ${OVR_LIST}, and list it under \"Lock overrides\" in the slice report. This slice's own locked tests can never be overridden."
      else
        OVR_HOW=""
      fi
      if [ "$PAST_CAP" = true ]; then
        emit "stop-gate: locked tests are still modified for ${SLICE_LABEL} after the run cap:
${CHANGED}
Restore them with (stash first, nothing is thrown away): git ${GIT_IN}stash push -- ${FILES% } && git ${GIT_IN}checkout ${LOCK_SHA} -- ${FILES% }
Stop now: do not change any more code. ${CAP_LOCK_HOW}" stop
        exit 0
      fi
      emit "Locked tests were modified for ${SLICE_LABEL}:
${CHANGED}

Locked tests define done. Restore them now, keeping your edit in a stash (nothing is thrown away):
  git ${GIT_IN}stash push -m \"wf: locked-test edit ${SLICE_LABEL}\" -- ${FILES% }
  git ${GIT_IN}checkout ${LOCK_SHA} -- ${FILES% }
Then fix the production code, not the tests. If a locked test itself seems wrong, stop and ${LOCK_ESCALATE}.${OVR_HOW}"
      exit 0
    fi
  fi
fi

# Past the cap the escalation message has already been sent: let the agent stop (and start the
# count again for the next attempt).
# (Cursor subagentStop keeps its per-slice count: the slice stays capped until it is escalated.)
if [ "$PAST_CAP" = true ]; then [ "$EVENT" = subagentStop ] || rm -f "$COUNT_FILE" 2>/dev/null; exit 0; fi

# Hash of the files in the working tree as they are now (tracked and untracked-not-ignored, .workflow/
# left out): the same content gives the same hash whether or not it is committed, so a merge that
# produces the same files can reuse the slice's green run. Read-only: the index is not touched. Logged as "# tree <hash>" so a later check can reuse a green run of the same
# tree instead of running the suite again (REUSE_GREEN_RUNS; wf-build scripts/green-run.sh).
tree_hash() {
  local dir="$1"
  ( cd "$dir" 2>/dev/null || exit 0
    lst="$(mktemp 2>/dev/null)" || exit 0
    trap 'rm -f "$lst"' EXIT
    { git ls-files -z -c -- . ':(exclude).workflow'; git ls-files -z -o --exclude-standard -- . ':(exclude).workflow'; } 2>/dev/null \
      | sort -zu | while IFS= read -r -d '' f; do [ -f "$f" ] && printf '%s\n' "$f"; done > "$lst"
    [ -s "$lst" ] || exit 0
    paste "$lst" <(git hash-object --stdin-paths < "$lst" 2>/dev/null) | git hash-object --stdin 2>/dev/null )
}

# 2. Build, test, then lint. Full output goes to last-run.log.
LOG="$WORK_DIR/last-run.log"
[ "$EVENT" = subagentStop ] && [ -n "${SLICE:-}" ] && LOG="$WORK_DIR/last-run-$(printf '%s' "$SLICE" | tr -cd 'A-Za-z0-9_.-').log"
TREE="$(tree_hash "$RUN_DIR")"
{
  echo "# stop-gate run ${RUN_NO} of ${MAX_STOP_RUNS} | slice ${SLICE_LABEL} | $(date '+%Y-%m-%d %H:%M:%S')"
  echo "# tree ${TREE:-unknown} | HEAD $(git -C "$RUN_DIR" rev-parse HEAD 2>/dev/null) | dir ${RUN_DIR}"
  echo "# cmd BUILD_CMD=${BUILD_CMD} | TEST_CMD=${TEST_CMD} | LINT_CMD=${LINT_CMD:-}"
} > "$LOG" 2>/dev/null || LOG="$(mktemp)"

if [ -z "$BUILD_CMD" ] && [ -z "$TEST_CMD" ]; then
  emit "stop-gate: PHASE=build but BUILD_CMD and TEST_CMD are both empty in .workflow/config.env. Ask the user to set them; do not continue the slice without a test command."
  exit 0
fi

RC=0
FAILED_STEP=""
if [ -n "$BUILD_CMD" ]; then
  echo "\$ $BUILD_CMD" >> "$LOG"
  ( cd "$RUN_DIR" && bash -c "$BUILD_CMD" ) >> "$LOG" 2>&1 </dev/null
  RC=$?
  [ "$RC" -ne 0 ] && FAILED_STEP="build"
fi
if [ "$RC" -eq 0 ] && [ -n "$TEST_CMD" ]; then
  echo "\$ $TEST_CMD" >> "$LOG"
  ( cd "$RUN_DIR" && bash -c "$TEST_CMD" ) >> "$LOG" 2>&1 </dev/null
  RC=$?
  [ "$RC" -ne 0 ] && FAILED_STEP="tests"
fi
if [ "$RC" -eq 0 ] && [ -n "${LINT_CMD:-}" ]; then
  echo "\$ $LINT_CMD" >> "$LOG"
  ( cd "$RUN_DIR" && bash -c "$LINT_CMD" ) >> "$LOG" 2>&1 </dev/null
  RC=$?
  [ "$RC" -ne 0 ] && FAILED_STEP="lint"
fi
# Diff guard: the slice must not get green by switching a check off. Base = the slice's BASE_SHA
# (slices/<SLICE>.env), else LOCK_SHA. No base or no diff-guard.sh beside this script: logged and skipped.
if [ "$RC" -eq 0 ] && [ "${DIFF_GUARD:-true}" != false ]; then
  GUARD_BASE="${SB:-}"
  if [ -z "$GUARD_BASE" ]; then
    GUARD_ENV="$WORK_DIR/slices/$(printf '%s' "${SLICE:-}" | tr -cd 'A-Za-z0-9_.-').env"
    [ -f "$GUARD_ENV" ] && GUARD_BASE="$(sed -n 's/^[[:space:]]*BASE_SHA=//p' "$GUARD_ENV" | tail -n 1 | sed -e 's/^"\(.*\)"$/\1/' -e 's/[[:space:]]*$//')"
  fi
  [ -n "$GUARD_BASE" ] || GUARD_BASE="${LOCK_SHA:-}"
  ALLOW_FILE="$ROOT/$WORK_DIR/allowed-suppressions.txt"
  if [ -z "$GUARD_BASE" ]; then
    echo "# diff-guard skipped: no BASE_SHA or LOCK_SHA for ${SLICE_LABEL}" >> "$LOG"
  elif [ ! -f "$HOOK_DIR/diff-guard.sh" ]; then
    echo "# diff-guard skipped: $HOOK_DIR/diff-guard.sh not found" >> "$LOG"
  else
    echo "\$ diff-guard.sh ${GUARD_BASE}" >> "$LOG"
    ( cd "$RUN_DIR" && DIFF_GUARD_EXCLUDE="${DIFF_GUARD_EXCLUDE:-}" DIFF_GUARD_EXTRA="${DIFF_GUARD_EXTRA:-}" \
        bash "$HOOK_DIR/diff-guard.sh" "$RUN_DIR" "$GUARD_BASE" "$ALLOW_FILE" ) >> "$LOG" 2>&1 </dev/null
    GRC=$?
    if [ "$GRC" -eq 1 ]; then RC=1; FAILED_STEP="diff-guard"
    elif [ "$GRC" -ne 0 ]; then echo "# diff-guard could not run (exit ${GRC}); not counted" >> "$LOG"
    fi
  fi
fi
echo "# exit ${RC}" >> "$LOG"

if [ "$RC" -eq 0 ]; then
  # A green run is not a failing run: Cursor subagentStop takes back its count; Claude Code resets.
  if [ "$EVENT" = subagentStop ]; then echo "$LOOP_COUNT" > "$COUNT_FILE" 2>/dev/null; else rm -f "$COUNT_FILE" 2>/dev/null; fi
  rm -f "${COUNT_FILE}.same" 2>/dev/null
  exit 0
fi

TAIL="$(tail -n 40 "$LOG")"

# Same failure again? Signature = the failing/error lines with numbers (times, counts, addresses) masked.
SAME_FILE="${COUNT_FILE}.same"
SIG="$(grep -v -e '^# ' -e '^\$ ' "$LOG" 2>/dev/null | grep -iE 'fail|error|assert|panic|exception|^(suppression|skipped-test|weakened-ci|loosened-lint|project-rule) ' \
  | sed -E 's/0x[0-9a-fA-F]+/H/g; s/[0-9]+/N/g' | sort -u | cksum | tr -d ' ')"
[ -n "$SIG" ] || SIG="none"
SIG="${FAILED_STEP}:${SIG}"
SAME_RUNS=1
if [ "$LOOP_COUNT" -gt 0 ] && [ -f "$SAME_FILE" ]; then
  read -r PREV_SIG PREV_N < "$SAME_FILE" 2>/dev/null || PREV_SIG=""
  case "${PREV_N:-}" in ''|*[!0-9]*) PREV_N=0 ;; esac
  [ "$PREV_SIG" = "$SIG" ] && SAME_RUNS=$((PREV_N + 1))
fi
echo "$SIG $SAME_RUNS" > "$SAME_FILE" 2>/dev/null || true

# 3. Failing: retry or escalate.
if [ "$MAX_SAME_FAILURE" -gt 0 ] && [ "$SAME_RUNS" -ge "$MAX_SAME_FAILURE" ] && [ "$LOOP_COUNT" -lt $((MAX_STOP_RUNS - 1)) ]; then
  emit "Same failure ${SAME_RUNS} runs in a row on ${SLICE_LABEL} (MAX_SAME_FAILURE=${MAX_SAME_FAILURE}): retrying the same fix is not converging. Stop changing code now and keep your work as it is (do not revert it). ${ESCALATE_HOW/stop-hook cap/same failure} and include what you tried and the failure below.
Failed step: ${FAILED_STEP} (exit ${RC}). Full log: ${LOG}
Last 40 lines:
${TAIL}"
elif [ "$FAILED_STEP" = diff-guard ] && [ "$LOOP_COUNT" -lt $((MAX_STOP_RUNS - 1)) ]; then
  emit "Diff guard (run ${RUN_NO} of ${MAX_STOP_RUNS}): this slice adds lines that switch a check off (a suppression, a skipped or focused test, a weakened CI step or a loosened lint config). Remove them and fix the cause the check points at. If a check is truly wrong here, do not keep the line. ${ESCALATE_HOW/stop-hook cap/check needs an exception}: only the user can allow it (decisions.md, then ${WORK_DIR}/allowed-suppressions.txt).
Full log: ${LOG}
Last 40 lines:
${TAIL}"
elif [ "$LOOP_COUNT" -lt $((MAX_STOP_RUNS - 1)) ]; then
  emit "Build/tests/lint failing (run ${RUN_NO} of ${MAX_STOP_RUNS}). Fix the code, not the tests. Do not silence a lint or type check.
Failed step: ${FAILED_STEP} (exit ${RC}). Full log: ${LOG}
Last 40 lines:
${TAIL}"
else
  emit "Stop-hook cap reached: build/tests still failing after ${RUN_NO} of ${MAX_STOP_RUNS} runs on ${SLICE_LABEL}. Stop changing code now. ${ESCALATE_HOW} and include what you tried and the failure below.
Failed step: ${FAILED_STEP} (exit ${RC}). Full log: ${LOG}
Last 40 lines:
${TAIL}"
fi
exit 0
