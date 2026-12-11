#!/usr/bin/env bash
# test-stop-gate.sh - self-test for stop-gate.sh (the plugin's hooks/stop-gate.sh)
#
# Builds a throwaway git repo in a temp dir, drops the hook in, and feeds it the
# stdin JSON that Cursor and Claude Code send. Checks each scenario and that every
# non-empty output is valid JSON in that host's format: {"followup_message"} for
# Cursor, {"decision":"block","reason"} or {"continue":false,"stopReason"} for
# Claude Code (python3 json.loads).
#
# Usage: bash plugin/hooks/test-stop-gate.sh     (from anywhere; needs bash, git, python3)

set -u

HOOK_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stop-gate.sh"
[ -f "$HOOK_SRC" ] || { echo "cannot find $HOOK_SRC"; exit 2; }
command -v python3 >/dev/null 2>&1 || { echo "python3 is required for JSON validation"; exit 2; }

TMP_BASE="$(mktemp -d 2>/dev/null || mktemp -d -t stopgate)"
trap 'rm -rf "$TMP_BASE"' EXIT
TMP="$TMP_BASE/repo dir"          # a space in the path on purpose
mkdir -p "$TMP" && cd "$TMP" || exit 2

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); echo "PASS  $1"; }
bad()  { FAIL=$((FAIL + 1)); echo "FAIL  $1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }

# ---- fixture repo ----------------------------------------------------------
git init -q .
git config user.email "test@example.invalid"
git config user.name "stop-gate test"
git config commit.gpgsign false
mkdir -p .cursor/hooks tests src .workflow/2026-01-01-demo
cp "$HOOK_SRC" .cursor/hooks/stop-gate.sh
chmod +x .cursor/hooks/stop-gate.sh

# Fake test runner: passes iff src/state says "pass". Prints awkward characters on failure.
cat > run-tests.sh <<'EOF'
#!/usr/bin/env bash
if [ "$(cat src/state 2>/dev/null)" = "pass" ]; then echo "all 3 tests passed"; exit 0; fi
for i in $(seq 1 60); do echo "noise line $i"; done
printf 'FAILED test_dose_limit: expected "10" got \\"12\\"\ttab\r\n'
printf 'ansi \033[31mRED\033[0m bell \007 done\n'
echo "TEST_TAIL_MARKER"
exit 1
EOF
chmod +x run-tests.sh
echo "fail" > src/state
echo 'def test_dose_limit(): assert False' > tests/test_dose.py

cat > .workflow/config.env <<'EOF'
BUILD_CMD="true"
TEST_CMD="./run-tests.sh"
MAX_STOP_RUNS=5
EOF

git add -A && git commit -qm "test(S1): lock failing tests"
LOCK="$(git rev-parse HEAD)"
echo "tests/test_dose.py" > .workflow/2026-01-01-demo/locked-tests.txt

write_active() { # $1 = PHASE, $2 = LOCK_SHA (optional)
  cat > .workflow/active.env <<EOF
WORK_DIR=.workflow/2026-01-01-demo
TRACK=feature
PHASE=$1
SLICE=S1
LOCK_SHA=${2:-}
EOF
}

run_hook() { # $1 = status, $2 = loop_count ; pretty-printed JSON on purpose
  printf '{\n  "conversation_id": "abc",\n  "generation_id": "g1",\n  "hook_event_name": "stop",\n  "status": "%s",\n  "loop_count": %s,\n  "workspace_roots": ["%s"]\n}\n' \
    "$1" "$2" "$TMP" | bash .cursor/hooks/stop-gate.sh
}

valid_json() { # stdin -> prints followup_message, exits non-zero if invalid
  python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); m=d["followup_message"]; assert isinstance(m,str) and m; sys.stdout.write(m)'
}

expect_silent() { # $1 name, $2 output
  if [ -z "$2" ]; then ok "$1"; else bad "$1" "expected no output, got: $(printf '%s' "$2" | head -c 200)"; fi
}

expect_followup() { # $1 name, $2 output, $3.. required substrings
  local name="$1" out="$2" msg; shift 2
  if [ -z "$out" ]; then bad "$name" "expected followup JSON, got nothing"; return; fi
  if ! msg="$(printf '%s' "$out" | valid_json 2>&1)"; then bad "$name" "invalid JSON: $msg"; return; fi
  local s
  for s in "$@"; do
    case "$msg" in *"$s"*) ;; *) bad "$name" "message missing: $s"; return ;; esac
  done
  ok "$name (valid JSON)"
}

# ---- scenarios -------------------------------------------------------------
OUT="$(run_hook completed 0)"
expect_silent "no active.env -> silent" "$OUT"

write_active plan "$LOCK"
OUT="$(run_hook completed 0)"
expect_silent "PHASE=plan (not build) -> silent" "$OUT"

write_active build "$LOCK"
OUT="$(run_hook aborted 0)"
expect_silent "PHASE=build, status=aborted -> silent" "$OUT"

echo "pass" > src/state
OUT="$(run_hook completed 0)"
expect_silent "build phase, tests passing -> silent" "$OUT"
if [ -f .workflow/2026-01-01-demo/last-run.log ] && grep -q "all 3 tests passed" .workflow/2026-01-01-demo/last-run.log; then
  ok "passing run saved to WORK_DIR/last-run.log"
else
  bad "passing run saved to WORK_DIR/last-run.log"
fi

echo "fail" > src/state
OUT="$(run_hook completed 0)"
expect_followup "failing tests, loop_count=0 -> retry followup" "$OUT" \
  "run 1 of 5" "Fix the code, not the tests." "TEST_TAIL_MARKER" 'expected "10"'
MSG="$(printf '%s' "$OUT" | valid_json 2>/dev/null)"
case "$MSG" in *"noise line 1"$'\n'*) bad "followup carries only the last ~40 lines" ;; *) ok "followup carries only the last ~40 lines" ;; esac
case "$MSG" in *$'\033'*|*$'\007'*|*$'\r'*) bad "control characters stripped" ;; *) ok "control characters stripped" ;; esac
if grep -q "noise line 1$" .workflow/2026-01-01-demo/last-run.log; then ok "full failing output in last-run.log"; else bad "full failing output in last-run.log"; fi

OUT="$(run_hook completed 3)"
expect_followup "failing tests, loop_count=3 -> still retry (run 4 of 5)" "$OUT" "run 4 of 5"

OUT="$(run_hook completed 4)"
expect_followup "failing tests, loop_count=4 -> cap reached, escalate" "$OUT" \
  "cap reached" "/wf-escalate" "stop-hook cap" "Stop changing code"

sed 's/MAX_STOP_RUNS=5/MAX_STOP_RUNS=2/' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
OUT="$(run_hook completed 1)"
expect_followup "MAX_STOP_RUNS=2 honoured (cap at loop_count=1)" "$OUT" "stop-hook cap"
OUT="$(run_hook completed 0)"
expect_followup "MAX_STOP_RUNS=2, loop_count=0 -> still retry" "$OUT" "run 1 of 2"
OUT="$(run_hook completed 2)"
expect_silent "MAX_STOP_RUNS=2, loop_count=2 (past the cap) -> silent" "$OUT"

set_max() { sed "s/^MAX_STOP_RUNS=.*/MAX_STOP_RUNS=$1/" .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env; }
set_max 1
OUT="$(run_hook completed 0)"
expect_followup "MAX_STOP_RUNS=1 -> first failure escalates" "$OUT" "stop-hook cap"
set_max 0
OUT="$(run_hook completed 0)"
expect_followup "MAX_STOP_RUNS=0 is treated as 1" "$OUT" "1 of 1 runs" "stop-hook cap"
set_max abc
OUT="$(run_hook completed 0)"
expect_followup "MAX_STOP_RUNS=abc falls back to 5" "$OUT" "run 1 of 5"
set_max 5
OUT="$(run_hook completed 5)"
expect_silent "loop_count=5 (past the cap) -> silent" "$OUT"
OUT="$(run_hook completed 7)"
expect_silent "loop_count=7 (well past the cap) -> silent" "$OUT"

sed 's/BUILD_CMD="true"/BUILD_CMD="echo compile error >\&2; exit 3"/' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
echo "pass" > src/state
OUT="$(run_hook completed 0)"
expect_followup "build failure reported before tests" "$OUT" "Failed step: build" "compile error"
sed 's/BUILD_CMD=.*/BUILD_CMD="true"/' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env

# Locked test edited but not committed.
echo 'def test_dose_limit(): assert True  # loosened' > tests/test_dose.py
OUT="$(run_hook completed 0)"
expect_followup "locked test edited (uncommitted) -> restore message" "$OUT" \
  "tests/test_dose.py" "git checkout $LOCK -- tests/test_dose.py" "/wf-escalate"

# Locked test edited and committed.
git add tests/test_dose.py && git commit -qm "oops"
OUT="$(run_hook completed 0)"
expect_followup "locked test edited (committed) -> restore message" "$OUT" "git checkout $LOCK -- tests/test_dose.py"

# Restore as instructed -> gate runs tests again and passes.
git checkout -q "$LOCK" -- tests/test_dose.py
OUT="$(run_hook completed 0)"
expect_silent "after restore + passing tests -> silent" "$OUT"

write_active build "deadbeefdeadbeef"
OUT="$(run_hook completed 0)"
expect_followup "bad LOCK_SHA -> stop and tell user" "$OUT" "not a commit"

write_active build ""
sed 's/^BUILD_CMD=.*/BUILD_CMD=""/; s/^TEST_CMD=.*/TEST_CMD=""/' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
OUT="$(run_hook completed 0)"
expect_followup "no BUILD_CMD/TEST_CMD configured -> ask user" "$OUT" "BUILD_CMD and TEST_CMD"

# Plugin install: the hook may start outside the project; it must use workspace_roots.
write_active build "$LOCK"
sed 's/^TEST_CMD=.*/TEST_CMD="exit 1"/' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
OUT="$( (cd / && printf '{"status":"completed","loop_count":0,"workspace_roots":["%s"]}' "$TMP" | bash "$TMP/.cursor/hooks/stop-gate.sh") )"
expect_followup "started outside the repo -> uses workspace_roots" "$OUT" "failing"

# Older copy-in installs keep settings in .cursor/workflow.env.
mv .workflow/config.env .cursor/workflow.env
OUT="$(run_hook completed 0)"
expect_followup "falls back to .cursor/workflow.env" "$OUT" "failing"
mv .cursor/workflow.env .workflow/config.env

# ---- Claude Code input/output ------------------------------------------------
run_claude() { # $1 = stop_hook_active (true|false); started outside the repo, finds it via cwd
  ( cd / && printf '{\n  "session_id": "s1",\n  "hook_event_name": "Stop",\n  "stop_hook_active": %s,\n  "cwd": "%s"\n}\n' \
    "$1" "$TMP" | bash "$TMP/.cursor/hooks/stop-gate.sh" )
}
claude_reason() { # stdin -> prints reason; fails unless {"decision":"block","reason":"..."}
  python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); assert d["decision"]=="block"; m=d["reason"]; assert isinstance(m,str) and m; sys.stdout.write(m)'
}
expect_block() { # $1 name, $2 output, $3.. required substrings
  local name="$1" out="$2" msg s; shift 2
  if [ -z "$out" ]; then bad "$name" "expected block JSON, got nothing"; return; fi
  if ! msg="$(printf '%s' "$out" | claude_reason 2>&1)"; then bad "$name" "invalid block JSON: $msg"; return; fi
  for s in "$@"; do
    case "$msg" in *"$s"*) ;; *) bad "$name" "reason missing: $s"; return ;; esac
  done
  ok "$name (valid JSON)"
}

write_active build "$LOCK"
sed 's/^TEST_CMD=.*/TEST_CMD="exit 1"/; s/^MAX_STOP_RUNS=.*/MAX_STOP_RUNS=3/' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
OUT="$(run_claude false)"
expect_block "claude: failing tests -> block, run 1" "$OUT" "run 1 of 3" "Fix the code, not the tests"
OUT="$(run_claude true)"
expect_block "claude: still failing -> run 2" "$OUT" "run 2 of 3"
OUT="$(run_claude true)"
expect_block "claude: cap reached -> escalate" "$OUT" "cap reached" "/wf-escalate"
OUT="$(run_claude true)"
expect_silent "claude: past the cap -> lets Claude stop" "$OUT"
OUT="$(run_claude false)"
expect_block "claude: new turn resets the count" "$OUT" "run 1 of 3"

printf 'x\n' >> tests/test_dose.py
OUT="$(run_claude false)"
expect_block "claude: locked test edited -> restore message" "$OUT" "git checkout $LOCK -- tests/test_dose.py"
git checkout -q "$LOCK" -- tests/test_dose.py

sed 's/^TEST_CMD=.*/TEST_CMD="true"/' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
OUT="$(run_claude false)"
expect_silent "claude: passing -> silent" "$OUT"
if [ -e .workflow/2026-01-01-demo/.stop-runs ]; then bad "claude: passing clears the run count" "file still there"; else ok "claude: passing clears the run count"; fi

write_active plan "$LOCK"
OUT="$(run_claude false)"
expect_silent "claude: PHASE=plan -> silent" "$OUT"

claude_stop() { # stdin -> prints stopReason; fails unless {"continue":false,"stopReason":"..."}
  python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); assert d["continue"] is False; m=d["stopReason"]; assert isinstance(m,str) and m; sys.stdout.write(m)'
}
expect_stop() { # $1 name, $2 output, $3.. required substrings
  local name="$1" out="$2" msg s; shift 2
  if [ -z "$out" ]; then bad "$name" "expected stop JSON, got nothing"; return; fi
  if ! msg="$(printf '%s' "$out" | claude_stop 2>&1)"; then bad "$name" "invalid stop JSON: $msg"; return; fi
  for s in "$@"; do
    case "$msg" in *"$s"*) ;; *) bad "$name" "stopReason missing: $s"; return ;; esac
  done
  ok "$name (valid JSON)"
}
run_claude_at() { # $1 = stop_hook_active, $2 = cwd to report, $3 = CLAUDE_PROJECT_DIR (may be empty)
  ( cd / && printf '{"hook_event_name":"Stop","stop_hook_active":%s,"cwd":"%s"}' "$1" "$2" \
    | CLAUDE_PROJECT_DIR="$3" bash "$TMP/.cursor/hooks/stop-gate.sh" )
}

# ---- locked tests past the cap, project discovery, counter failure ----------------
write_active build "$LOCK"
sed 's/^TEST_CMD=.*/TEST_CMD="exit 1"/; s/^MAX_STOP_RUNS=.*/MAX_STOP_RUNS=2/' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
rm -f .workflow/2026-01-01-demo/.stop-runs
printf 'x\n' >> tests/test_dose.py
OUT="$(run_hook completed 2)"
expect_followup "cursor: locked test edited past the cap -> still caught" "$OUT" "after the run cap" "git checkout $LOCK -- tests/test_dose.py"
OUT="$(run_claude false)"
expect_block "claude: locked test edited, run 1 -> restore" "$OUT" "Restore them now"
OUT="$(run_claude true)"
expect_block "claude: locked test still edited, run 2 -> restore" "$OUT" "Restore them now"
OUT="$(run_claude true)"
expect_stop "claude: locked test still edited past the cap -> stop and tell the user" "$OUT" "after the run cap" "/wf-escalate"
git checkout -q "$LOCK" -- tests/test_dose.py

mkdir -p "nested repo" && (cd "nested repo" && git init -q .)
OUT="$(run_claude_at false "$TMP/nested repo" "")"
expect_block "claude: cwd in a nested git repo -> finds the project above it" "$OUT" "run 1 of 2"
OUT="$(run_claude_at false "/" "$TMP")"
expect_block "claude: CLAUDE_PROJECT_DIR used when cwd is elsewhere" "$OUT" "run 1 of 2"
OUT="$(run_claude_at false 'C:\\Users\\nobody' "$TMP")"
expect_block "claude: unusable cwd falls through to CLAUDE_PROJECT_DIR" "$OUT" "run 1 of 2"
OUT="$( (cd / && printf '{"status":"completed","loop_count":0,"workspace_roots":["/nonexistent","%s/nested repo","%s"]}' "$TMP" "$TMP" | bash "$TMP/.cursor/hooks/stop-gate.sh") )"
expect_followup "cursor: multi-root workspace, project not first -> found" "$OUT" "run 1 of 2"

mkdir -p "$TMP_BASE/.workflow" "$TMP_BASE/other repo" && (cd "$TMP_BASE/other repo" && git init -q .)
printf 'WORK_DIR=.workflow\nPHASE=build\n' > "$TMP_BASE/.workflow/active.env"
OUT="$(run_claude_at false "$TMP_BASE/other repo" "")"
expect_silent "claude: never uses a .workflow/ above the repo's own git root" "$OUT"
rm -rf "$TMP_BASE/.workflow"

rm -f .workflow/2026-01-01-demo/.stop-runs && mkdir .workflow/2026-01-01-demo/.stop-runs
OUT="$(run_claude false)"
expect_stop "claude: run count cannot be written -> stop, never loop" "$OUT" "cannot write"
rmdir .workflow/2026-01-01-demo/.stop-runs

# ---- Cursor nested mode: the gate moves to subagentStop for the slice-builder ----------
run_sub() { # $1 = subagent_type, $2 = status, $3 = loop_count
  printf '{\n  "conversation_id": "abc",\n  "hook_event_name": "subagentStop",\n  "subagent_type": "%s",\n  "status": "%s",\n  "loop_count": %s,\n  "task": "build slice S1",\n  "modified_files": ["src/x.py"],\n  "workspace_roots": ["%s"]\n}\n' \
    "$1" "$2" "$3" "$TMP" | bash .cursor/hooks/stop-gate.sh
}
set_mode() { # $1 = nested | inline | "" (unset)
  grep -v '^BUILD_MODE=' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
  [ -n "$1" ] && echo "BUILD_MODE=$1" >> .workflow/config.env
}
write_active build "$LOCK"
sed 's/^TEST_CMD=.*/TEST_CMD=".\/run-tests.sh"/; s/^MAX_STOP_RUNS=.*/MAX_STOP_RUNS=5/' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
echo "fail" > src/state

CNT=.workflow/2026-01-01-demo/.stop-runs-S1
set_mode nested
rm -f "$CNT"
OUT="$(run_hook completed 0)"
expect_silent "nested: main agent stop -> silent (the builder is gated instead)" "$OUT"
OUT="$(run_sub slice-builder completed 0)"
expect_followup "nested: slice-builder subagentStop, failing -> retry followup" "$OUT" "run 1 of 5" "Fix the code, not the tests."
OUT="$(run_sub gated-agent-workflow:slice-builder completed 0)"
expect_followup "nested: a new builder for the same slice keeps the slice's count (namespaced name gated too)" "$OUT" "run 2 of 5"
echo "pass" > src/state
OUT="$(run_sub slice-builder completed 0)"
expect_silent "nested: builder green -> silent" "$OUT"
[ "$(cat "$CNT")" = "2" ] && ok "nested: a green run does not use up the slice's budget" || bad "nested: a green run does not use up the slice's budget" "count: $(cat "$CNT")"
echo "fail" > src/state
echo 4 > "$CNT"
OUT="$(run_sub slice-builder completed 0)"
expect_followup "nested: slice at the cap -> builder returns ESCALATE to the orchestrator" "$OUT" \
  "cap reached" "5 of 5" "RESULT: ESCALATE" "stop-hook cap" "Stop changing code"
case "$(printf '%s' "$OUT" | valid_json 2>/dev/null)" in *"Run /wf-escalate"*) bad "nested: builder is not told to run /wf-escalate itself" ;; *) ok "nested: builder is not told to run /wf-escalate itself" ;; esac
OUT="$(run_sub slice-builder completed 0)"
expect_silent "nested: past the slice's cap -> silent (builder hands back)" "$OUT"
rm -f "$CNT"
sed 's/^SLICE=S1/SLICE=S2/' .workflow/active.env > .workflow/active.env.tmp && mv .workflow/active.env.tmp .workflow/active.env
OUT="$(run_sub slice-builder completed 0)"
expect_followup "nested: the count is per slice (S2 starts at run 1)" "$OUT" "run 1 of 5"
[ -f .workflow/2026-01-01-demo/.stop-runs-S2 ] && ok "nested: per-slice count file" || bad "nested: per-slice count file"
rm -f .workflow/2026-01-01-demo/.stop-runs-S2
write_active build "$LOCK"
OUT="$(run_sub slice-builder aborted 0)"
expect_silent "nested: builder aborted -> silent" "$OUT"
for t in slice-reviewer acceptance-verifier slice-orchestrator pr-orchestrator lens-reviewer explore; do
  OUT="$(run_sub "$t" completed 0)"
  expect_silent "nested: $t subagentStop -> silent" "$OUT"
done
run_untyped() { # $1 = task text; no subagent_type, as a generic subagent might report
  printf '{"hook_event_name":"subagentStop","status":"completed","loop_count":0,"task":"%s","workspace_roots":["%s"]}' \
    "$1" "$TMP" | bash .cursor/hooks/stop-gate.sh
}
rm -f "$CNT"
OUT="$(run_untyped '[slice-builder] Build slice S1 of work item x')"
expect_followup "nested: no subagent_type but [slice-builder] task tag -> gated" "$OUT" "run 1 of 5"
rm -f "$CNT"
OUT="$(run_untyped 'Review slice S1 (the [slice-builder] said it is done)')"
expect_silent "nested: no subagent_type, tag not at the start (a reviewer) -> silent" "$OUT"
touch .workflow/2026-01-01-demo/.builder-escalated
OUT="$(run_sub slice-builder completed 0)"
expect_silent "nested: builder escalating (marker) -> not pushed back into fixing" "$OUT"
rm -f .workflow/2026-01-01-demo/.builder-escalated "$CNT"
printf 'x\n' >> tests/test_dose.py
OUT="$(run_sub slice-builder completed 0)"
expect_followup "nested: builder edited a locked test -> restore, escalate to orchestrator" "$OUT" \
  "git checkout $LOCK -- tests/test_dose.py" "locked test wrong"
echo 5 > "$CNT"
OUT="$(run_sub slice-builder completed 0)"
expect_followup "nested: locked test still edited past the cap -> ESCALATE, not 'tell the user'" "$OUT" "after the run cap" "RESULT: ESCALATE"
git checkout -q "$LOCK" -- tests/test_dose.py
rm -f "$CNT"
write_active plan "$LOCK"
OUT="$(run_sub slice-builder completed 0)"
expect_silent "nested: PHASE=plan -> silent" "$OUT"
write_active build "$LOCK"

set_mode inline
OUT="$(run_hook completed 0)"
expect_silent "inline (Cursor): main agent stop -> silent (the chat launches builders)" "$OUT"
OUT="$(run_sub slice-builder completed 0)"
expect_followup "inline (Cursor): slice-builder is gated" "$OUT" "run 1 of 5"
rm -f "$CNT"
set_mode ""
OUT="$(run_hook completed 0)"
expect_followup "BUILD_MODE unset (older repos): main agent stop is gated" "$OUT" "run 1 of 5"
OUT="$(run_sub slice-reviewer completed 0)"
expect_silent "BUILD_MODE unset: reviewer subagentStop -> silent" "$OUT"

set_mode nested
OUT="$(run_claude false)"
expect_block "claude: Stop is gated whatever BUILD_MODE says" "$OUT" "run 1 of 5"
set_mode ""

# ---- Parallel slices (v2): a tagged builder is gated in its own worktree ----------------
set_mode nested
write_active build "$LOCK"
echo "fail" > src/state                         # the main checkout is red ...
WT="$TMP_BASE/wt S2"
git worktree add -q -b wf/demo/S2 "$WT" "$LOCK" >/dev/null 2>&1
mkdir -p .workflow/2026-01-01-demo/slices
printf 'WORKTREE=%s\nBRANCH=wf/demo/S2\nLOCK_SHA=%s\n' "$WT" "$LOCK" > .workflow/2026-01-01-demo/slices/S2.env
echo "pass" > "$WT/src/state"                   # ... but S2's worktree is green
rm -f .workflow/2026-01-01-demo/.stop-runs-S2
OUT="$(run_untyped '[slice-builder S2] Build slice S2 of work item x')"
expect_silent "parallel: tagged builder is checked in its worktree (green there, red in main)" "$OUT"
echo "fail" > "$WT/src/state"
OUT="$(run_untyped '[slice-builder S2] Build slice S2 of work item x')"
expect_followup "parallel: worktree red -> retry followup" "$OUT" "run 1 of 5" "S2"
[ -f .workflow/2026-01-01-demo/last-run-S2.log ] && ok "parallel: per-slice log last-run-S2.log" || bad "parallel: per-slice log last-run-S2.log"
[ -f .workflow/2026-01-01-demo/.stop-runs-S2 ] && ok "parallel: per-slice count from the tag" || bad "parallel: per-slice count from the tag"
echo "pass" > "$WT/src/state"
printf 'x\n' >> "$WT/tests/test_dose.py"
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_followup "parallel: locked test edited in the worktree -> restore there" "$OUT" "-C \"$WT\" checkout $LOCK -- tests/test_dose.py"
git -C "$WT" checkout -q "$LOCK" -- tests/test_dose.py
touch .workflow/2026-01-01-demo/.builder-escalated-S2
echo "fail" > "$WT/src/state"
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_silent "parallel: per-slice escalation marker -> not gated" "$OUT"
rm -f .workflow/2026-01-01-demo/.builder-escalated-S2
echo "WAVE=S2,S3" >> .workflow/active.env
OUT="$(run_untyped '[slice-builder] Build a slice')"
expect_followup "parallel: wave running, untagged builder -> fail closed" "$OUT" "hook cannot identify slice" "RESULT: ESCALATE"
OUT="$(run_untyped '[slice-builder S3] Build slice S3')"
expect_followup "parallel: wave running, no slices/S3.env -> fail closed" "$OUT" "hook cannot identify slice"
printf 'WORKTREE=%s\nLOCK_SHA=%s\n' "$TMP_BASE/gone" "$LOCK" > .workflow/2026-01-01-demo/slices/S3.env
OUT="$(run_untyped '[slice-builder S3] Build slice S3')"
expect_followup "parallel: worktree missing -> fail closed" "$OUT" "hook cannot find worktree"
OUT="$(run_sub slice-reviewer completed 0)"
expect_silent "parallel: reviewers are never gated, even in a wave" "$OUT"
printf 'WORKTREE=\nLOCK_SHA=%s\n' "$LOCK" > .workflow/2026-01-01-demo/slices/S3.env
OUT="$(run_untyped '[slice-builder S3] Build slice S3')"
expect_followup "parallel: wave running, slice env without WORKTREE -> fail closed" "$OUT" "has no WORKTREE"
WT3="$TMP_BASE/wt S3"
git worktree add -q -b wf/demo/S3 "$WT3" "$LOCK" >/dev/null 2>&1
printf 'WORKTREE=%s\nBASE_SHA=%s\nLOCK_SHA=\n' "$WT3" "$LOCK" > .workflow/2026-01-01-demo/slices/S3.env
printf 'x\n' >> "$WT3/tests/test_dose.py"
OUT="$(run_untyped '[slice-builder S3] Build slice S3')"
expect_followup "parallel: no LOCK_SHA yet -> merged locked tests checked against BASE_SHA" "$OUT" "checkout $LOCK -- tests/test_dose.py"
git worktree remove --force "$WT3" >/dev/null 2>&1
write_active build "$LOCK"
rm -rf .workflow/2026-01-01-demo/slices
git worktree remove --force "$WT" >/dev/null 2>&1

# v2 locked-tests.txt lines carry the slice: "<SLICE>|<path>".
set_mode ""
echo "S1|tests/test_dose.py" > .workflow/2026-01-01-demo/locked-tests.txt
printf 'x\n' >> tests/test_dose.py
OUT="$(run_hook completed 0)"
expect_followup "locked-tests.txt '<SLICE>|<path>' lines are checked" "$OUT" "git checkout $LOCK -- tests/test_dose.py"
git checkout -q "$LOCK" -- tests/test_dose.py

# ---- Lock overrides (v2.1): an earlier slice's locked test may change only with a recorded override ----
set_mode nested
write_active build "$LOCK"
SD=.workflow/2026-01-01-demo/slices
WT="$TMP_BASE/wt ovr"
git worktree add -q -b wf/demo/S2o "$WT" "$LOCK" >/dev/null 2>&1
mkdir -p "$SD"
printf 'WORKTREE=%s\nBRANCH=wf/demo/S2o\nBASE_SHA=%s\nLOCK_SHA=%s\n' "$WT" "$LOCK" "$LOCK" > "$SD/S2.env"
echo "S1|tests/test_dose.py" > .workflow/2026-01-01-demo/locked-tests.txt
echo "pass" > "$WT/src/state"
rm -f .workflow/2026-01-01-demo/.stop-runs-S2 "$SD/S2.overrides" "$SD/S2.locked"
printf 'x\n' >> "$WT/tests/test_dose.py"
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_followup "override: earlier slice's test edited, nothing recorded -> restore, override explained" "$OUT" \
  "checkout $LOCK -- tests/test_dose.py" "S2.overrides" "override it instead"
echo "tests/test_dose.py|S1|" > "$SD/S2.overrides"
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_followup "override: a line with no reason does not count" "$OUT" "checkout $LOCK -- tests/test_dose.py"
echo "tests/test_dose.py|S1|S2 raises the dose cap to 12 (REQ-7); S1 asserted 10" > "$SD/S2.overrides"
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_silent "override: recorded with owner and reason -> allowed (tests green)" "$OUT"
echo "fail" > "$WT/src/state"
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_followup "override: allowed, but build + tests still gate" "$OUT" "Fix the code, not the tests."
echo "pass" > "$WT/src/state"
echo "LOCK_OVERRIDES=false" >> .workflow/config.env
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_followup "override: LOCK_OVERRIDES=false -> recorded override ignored" "$OUT" "checkout $LOCK -- tests/test_dose.py"
case "$(printf '%s' "$OUT" | valid_json 2>/dev/null)" in *"override it instead"*) bad "override: LOCK_OVERRIDES=false does not offer an override" ;; *) ok "override: LOCK_OVERRIDES=false does not offer an override" ;; esac
grep -v '^LOCK_OVERRIDES=' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
echo "tests/test_dose.py" > "$SD/S2.locked"
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_followup "override: a slice's own locked test can never be overridden (slices/<S>.locked)" "$OUT" "checkout $LOCK -- tests/test_dose.py"
rm -f "$SD/S2.locked"
echo "S2|tests/test_dose.py" > .workflow/2026-01-01-demo/locked-tests.txt
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_followup "override: own test listed as '<S>|path' in locked-tests.txt cannot be overridden" "$OUT" "checkout $LOCK -- tests/test_dose.py"
echo "S1|tests/test_dose.py" > .workflow/2026-01-01-demo/locked-tests.txt
echo "tests/test_dose.py|S2|naming myself as owner" > "$SD/S2.overrides"
OUT="$(run_untyped '[slice-builder S2] Build slice S2')"
expect_followup "override: a line naming this slice as owner does not count" "$OUT" "checkout $LOCK -- tests/test_dose.py"
git worktree remove --force "$WT" >/dev/null 2>&1
rm -rf "$SD" .workflow/2026-01-01-demo/.stop-runs-S2
set_mode ""

# Same failure again and again: escalate before MAX_STOP_RUNS (MAX_SAME_FAILURE, default 3).
set_mode nested
write_active build "$LOCK"
CNT=.workflow/2026-01-01-demo/.stop-runs-S1
rm -f "$CNT" "$CNT.same"
echo "fail" > src/state
OUT="$(run_sub slice-builder completed 0)"; OUT="$(run_sub slice-builder completed 0)"
expect_followup "same failure: twice -> still retry" "$OUT" "run 2 of 5" "Fix the code, not the tests."
OUT="$(run_sub slice-builder completed 0)"
expect_followup "same failure: three runs in a row -> escalate early, keep the work" "$OUT" \
  "Same failure 3 runs in a row" "RESULT: ESCALATE" "same failure" "do not revert"
rm -f "$CNT" "$CNT.same"
OUT="$(run_sub slice-builder completed 0)"; OUT="$(run_sub slice-builder completed 0)"
echo "pass" > src/state
OUT="$(run_sub slice-builder completed 0)"
[ -f "$CNT.same" ] && bad "same failure: a green run clears the streak" || ok "same failure: a green run clears the streak"
echo "fail" > src/state
OUT="$(run_sub slice-builder completed 0)"
expect_followup "same failure: streak starts again after green" "$OUT" "Fix the code, not the tests."
echo "MAX_SAME_FAILURE=0" >> .workflow/config.env
rm -f "$CNT" "$CNT.same"
OUT="$(run_sub slice-builder completed 0)"; OUT="$(run_sub slice-builder completed 0)"; OUT="$(run_sub slice-builder completed 0)"
expect_followup "same failure: MAX_SAME_FAILURE=0 turns the check off" "$OUT" "run 3 of 5"
grep -v '^MAX_SAME_FAILURE=' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
rm -f "$CNT" "$CNT.same"
set_mode ""

# LINT_CMD runs after green tests; a lint failure is reported as its own step. The log records the tree hash.
write_active build "$LOCK"
echo "pass" > src/state
echo 'LINT_CMD="echo LINT_MARKER unused import >&2; exit 1"' >> .workflow/config.env
OUT="$(run_hook completed 0)"
expect_followup "lint failure after green tests -> fix followup" "$OUT" "Failed step: lint" "LINT_MARKER" "Do not silence"
grep -v '^LINT_CMD=' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
echo 'LINT_CMD="true"' >> .workflow/config.env
OUT="$(run_hook completed 0)"
expect_silent "lint passing with green tests -> silent" "$OUT"
grep -v '^LINT_CMD=' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
LOGF=.workflow/2026-01-01-demo/last-run.log
if grep -Eq '^# tree [0-9a-f]{40}' "$LOGF"; then ok "run log records the working-tree hash"; else bad "run log records the working-tree hash" "$(head -3 "$LOGF")"; fi
GREEN="$(dirname "$HOOK_SRC")/../skills/wf-build/scripts/green-run.sh"
if [ -f "$GREEN" ]; then
  if bash "$GREEN" "$TMP" "$LOGF" | grep -q '^REUSE '; then ok "green-run.sh reuses a green run of the same tree"; else bad "green-run.sh reuses a green run of the same tree"; fi
  echo "extra" > src/extra.txt
  if bash "$GREEN" "$TMP" "$LOGF" | grep -q '^RUN$'; then ok "green-run.sh runs again after a change"; else bad "green-run.sh runs again after a change"; fi
  rm -f src/extra.txt
else
  ok "green-run.sh not shipped next to this hook (copy install): skipped"
fi

# Diff guard (v2.4): runs after green tests and lint when diff-guard.sh sits beside the hook.
GUARD_SRC="$(dirname "$HOOK_SRC")/diff-guard.sh"
if [ -f "$GUARD_SRC" ]; then
  cp "$GUARD_SRC" .cursor/hooks/diff-guard.sh
  write_active build "$LOCK"
  echo "pass" > src/state
  OUT="$(run_hook completed 0)"
  expect_silent "diff guard: nothing switched off -> silent" "$OUT"
  printf 'import os  # noqa: F401\n' > src/dose.py
  OUT="$(run_hook completed 0)"
  expect_followup "diff guard: added noqa -> fix followup" "$OUT" "Diff guard" "suppression src/dose.py:1" "only the user can allow it"
  ALLOWF=.workflow/2026-01-01-demo/allowed-suppressions.txt
  printf 'src/dose.py|# noqa: F401|decisions.md D1: user agreed\n' > "$ALLOWF"
  OUT="$(run_hook completed 0)"
  expect_silent "diff guard: allowed with a recorded decision -> silent" "$OUT"
  rm -f "$ALLOWF"
  echo 'DIFF_GUARD=false' >> .workflow/config.env
  OUT="$(run_hook completed 0)"
  expect_silent "diff guard: DIFF_GUARD=false turns it off" "$OUT"
  grep -v '^DIFF_GUARD=' .workflow/config.env > .workflow/config.env.tmp && mv .workflow/config.env.tmp .workflow/config.env
  write_active build ""
  OUT="$(run_hook completed 0)"
  expect_silent "diff guard: no BASE_SHA or LOCK_SHA -> skipped" "$OUT"
  if grep -q '^# diff-guard skipped: no BASE_SHA' .workflow/2026-01-01-demo/last-run.log; then ok "diff guard: skip is logged"; else bad "diff guard: skip is logged"; fi
  rm -f src/dose.py .cursor/hooks/diff-guard.sh
  rm -f .workflow/2026-01-01-demo/.stop-runs*
else
  ok "diff-guard.sh not shipped next to this hook: skipped"
fi

echo
echo "stop-gate tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
