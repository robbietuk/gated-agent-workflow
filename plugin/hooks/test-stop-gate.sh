#!/usr/bin/env bash
# test-stop-gate.sh - self-test for stop-gate.sh (the thin hook around `wf.sh gate`).
#
# Builds a throwaway repo, sets a slice up with wf.sh (slice-start, lock), and feeds the hook the stdin
# JSON that Grok Build and Claude Code send. Checks when it stays silent, when it gates, and that every
# message is valid JSON in that host's format (python3 json.loads).
#
# Usage: bash plugin/hooks/test-stop-gate.sh     (needs bash, git, python3)
set -u

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # the plugin folder
for f in hooks/stop-gate.sh hooks/diff-guard.sh skills/wf-build/scripts/wf.sh; do
  [ -f "$SRC/$f" ] || { echo "cannot find $SRC/$f"; exit 2; }
done
command -v python3 >/dev/null 2>&1 || { echo "python3 is required for JSON validation"; exit 2; }

TMP_BASE="$(mktemp -d 2>/dev/null || mktemp -d -t stopgate)"
trap 'rm -rf "$TMP_BASE"' EXIT
KIT="$TMP_BASE/kit"                       # same layout as the plugin and a copy install
mkdir -p "$KIT/hooks" "$KIT/skills/wf-build/scripts"
cp "$SRC/hooks/stop-gate.sh" "$SRC/hooks/diff-guard.sh" "$KIT/hooks/"
cp "$SRC/skills/wf-build/scripts/wf.sh" "$KIT/skills/wf-build/scripts/"
HOOK="$KIT/hooks/stop-gate.sh"
WF="bash $KIT/skills/wf-build/scripts/wf.sh"

R="$TMP_BASE/repo dir"                   # a space in the path on purpose
mkdir -p "$R" && cd "$R" || exit 2
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "PASS  $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/      /' | head -n 15; }

# ---- fixture: one approved slice with a locked failing test ---------------------------------------------
git init -q . && git config user.email t@example.invalid && git config user.name t && git config commit.gpgsign false
mkdir -p src tests sub/dir .workflow/2026-01-01-demo
D=.workflow/2026-01-01-demo
echo fail > src/state
cat > run-tests.sh <<'EOF'
#!/usr/bin/env bash
if [ "$(cat src/state)" = pass ]; then echo "all tests passed"; exit 0; fi
printf 'FAILED test_dose_limit: expected "10" got \\"12\\"\ttab\r\n'
printf 'ansi \033[31mRED\033[0m bell \007 done\n'
echo "TEST_TAIL_MARKER"
exit 1
EOF
chmod +x run-tests.sh
cat > .workflow/config.env <<'EOF'
BUILD_CMD="true"
TEST_CMD="./run-tests.sh"
MAX_STOP_RUNS=3
MAX_SAME_FAILURE=0
EOF
cat > $D/outline.md <<'EOF'
# Outline: demo
- **Status:** approved 2026-01-02

### S1: pass
- **Goal:** the state says pass
- **Req IDs:** SRS-1
- **Risk:** low
- **Depends on:** none
- **Acceptance criteria:**
  - AC1 (verify: test): state is pass
- **Tests to write:**
  - tests/state_test.sh -> AC1
- **Status:** todo
EOF
printf 'WORK_DIR=%s\nTRACK=feature\nPHASE=build\nSLICE=\n' "$D" > .workflow/active.env
git add -A && git commit -qm init

cursor_stop() { # $1 status (default completed), $2 extra JSON fields
  printf '{\n  "hook_event_name": "stop",\n  "status": "%s",\n  "loop_count": 0,\n  "workspace_roots": ["%s"]%s\n}\n' "${1:-completed}" "$R" "${2:-}" | bash "$HOOK"
}
cursor_substop() { # $1 subagent_type, $2 task
  printf '{"hook_event_name":"subagentStop","status":"completed","subagent_type":"%s","task":"%s","workspace_roots":["%s"]}' "$1" "${2:-}" "$R" | bash "$HOOK"
}
grok_stop() { # $1 hook_event_name (Stop|SubagentStop), $2 subagentType, $3 extra fields
  local snake=stop; [ "${1:-Stop}" = SubagentStop ] && snake=subagent_stop
  printf '{"hookEventName":"%s","hook_event_name":"%s","sessionId":"s1","cwd":"%s","workspaceRoot":"%s","stopHookActive":false,"subagentType":"%s"%s}' \
    "$snake" "${1:-Stop}" "$R" "$R" "${2:-}" "${3:-}" | bash "$HOOK"
}
claude_stop() { # $1 stop_hook_active
  printf '{"hook_event_name":"Stop","stop_hook_active":%s,"cwd":"%s/sub/dir"}' "${1:-false}" "$R" | bash "$HOOK"
}
silent() { # $1 name, $2 output
  [ -z "$2" ] && ok "$1" || bad "$1 (expected no output)" "$2"
}
cursor_msg() { # $1 name, $2 output, $3 text the message must contain
  local m
  if m="$(printf '%s' "$2" | python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); m=d["followup_message"]; assert isinstance(m,str) and m; sys.stdout.write(m)' 2>/dev/null)" \
     && printf '%s' "$m" | grep -qF -- "$3"; then ok "$1"; else bad "$1" "$2"; fi
}
claude_msg() { # $1 name, $2 output, $3 key (reason|stopReason), $4 text
  local m
  if m="$(printf '%s' "$2" | python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); k=sys.argv[1]; m=d[k]; assert m; assert (k!="reason" or d["decision"]=="block") and (k!="stopReason" or d["continue"] is False); sys.stdout.write(m)' "$3" 2>/dev/null)" \
     && printf '%s' "$m" | grep -qF -- "$4"; then ok "$1"; else bad "$1" "$2"; fi
}

# ---- silent cases ---------------------------------------------------------------------------------------
silent "no slice started: silent" "$(cursor_stop)"
$WF slice-start S1 >/dev/null || bad "fixture: slice-start"
silent "slice started but tests not locked: silent" "$(cursor_stop)"
printf '#!/usr/bin/env bash\n[ "$(cat src/state)" = pass ]\n' > tests/state_test.sh
$WF lock S1 tests/state_test.sh >/dev/null || bad "fixture: lock"
sed -i.bak 's/^PHASE=build/PHASE=plan/' .workflow/active.env && rm -f .workflow/active.env.bak
silent "PHASE=plan: silent" "$(cursor_stop)"
sed -i.bak 's/^PHASE=plan/PHASE=build/' .workflow/active.env && rm -f .workflow/active.env.bak
silent "aborted turn: silent" "$(cursor_stop aborted)"
silent "chat mode: a subagent stop (the verifier) is never gated" "$(cursor_substop verifier)"

# ---- red, Grok Build ----------------------------------------------------------------------------------------
out="$(cursor_stop)"
cursor_msg "chat mode: red tests send the chat back (valid JSON)" "$out" "The gate is red for S1"
cursor_msg "the message carries the test output tail" "$out" "TEST_TAIL_MARKER"
grep -q '^RED_RUNS=1' $D/slices/S1.env && ok "the red run is counted by wf.sh" || bad "red run counted"

# ---- locked test edited ---------------------------------------------------------------------------------
cp tests/state_test.sh "$TMP_BASE/keep" && echo 'exit 0' > tests/state_test.sh
cursor_msg "an edited locked test is refused" "$(cursor_stop)" "LOCKED-TEST-CHANGED S1"
cp "$TMP_BASE/keep" tests/state_test.sh

# ---- green ----------------------------------------------------------------------------------------------
echo pass > src/state
silent "green: silent" "$(cursor_stop)"
echo fail > src/state

# ---- Claude Code ----------------------------------------------------------------------------------------
claude_msg "Claude Code: red blocks the stop (decision block), project found from a subfolder" "$(claude_stop false)" reason "The gate is red for S1"
silent "Claude Code: a SubagentStop (the verifier) is never gated" "$(printf '{"hook_event_name":"SubagentStop","stop_hook_active":false,"agent_type":"verifier","cwd":"%s"}' "$R" | bash "$HOOK")"

reds() { sed -i.bak "s/^RED_RUNS=.*/RED_RUNS=$1/" $D/slices/S1.env && rm -f $D/slices/S1.env.bak; }

# ---- Grok Build engine (CLI/TUI) -------------------------------------------------------------------------
reds 0
claude_msg "Grok Build: red blocks the stop with a Claude-style decision" "$(grok_stop Stop)" reason "The gate is red for S1"
silent "Grok Build: the session-end Stop is not gated" "$(grok_stop Stop '' ',"reason":"shutdown"')"
silent "Grok Build chat mode: a subagent stop is not gated" "$(grok_stop SubagentStop explore)"

# ---- cap ------------------------------------------------------------------------------------------------
reds 2
out="$(claude_stop true)"
claude_msg "at the cap the agent is sent to write the brief" "$out" reason "wf.sh brief S1"
silent "past the cap the hook lets the agent stop" "$(cursor_stop)"
reds 0

# ---- BUILD_MODE=subagent --------------------------------------------------------------------------------
echo 'BUILD_MODE=subagent' >> .workflow/config.env
silent "subagent mode: the main chat's stop is not gated" "$(cursor_stop)"
silent "subagent mode: the verifier is not gated" "$(cursor_substop verifier)"
cursor_msg "subagent mode: the slice-builder is gated" "$(cursor_substop slice-builder)" "RESULT: ESCALATE"
reds 0
cursor_msg "subagent mode: a namespaced plugin builder is gated" "$(cursor_substop 'gated-agent-workflow:slice-builder')" "The gate is red"
reds 0
cursor_msg "subagent mode: a generic type with a [slice-builder S1] task is gated" "$(cursor_substop generalPurpose '[slice-builder S1] build it')" "The gate is red"
reds 0
claude_msg "Grok Build subagent mode: the slice-builder's SubagentStop is blocked" "$(grok_stop SubagentStop slice-builder)" reason "RESULT: ESCALATE"
silent "Grok Build subagent mode: the main Stop is not gated" "$(grok_stop Stop)"
sed -i.bak '/^BUILD_MODE=subagent/d' .workflow/config.env && rm -f .workflow/config.env.bak

# ---- escalated, done, broken install --------------------------------------------------------------------
sed -i.bak 's/^RED_RUNS=.*/RED_RUNS=0/' $D/slices/S1.env && rm -f $D/slices/S1.env.bak
$WF brief S1 "test" >/dev/null
silent "after wf.sh brief (PHASE=escalated): silent" "$(cursor_stop)"
sed -i.bak 's/^PHASE=escalated/PHASE=build/' .workflow/active.env && rm -f .workflow/active.env.bak
sed -i.bak 's/^STATUS=.*/STATUS=implementing/' $D/slices/S1.env && rm -f $D/slices/S1.env.bak
mv "$KIT/skills/wf-build/scripts/wf.sh" "$TMP_BASE/wf.sh.away"
claude_msg "a missing wf.sh stops the agent with a clear message" "$(claude_stop false)" stopReason "cannot find the wf-build script"
mv "$TMP_BASE/wf.sh.away" "$KIT/skills/wf-build/scripts/wf.sh"

# ---- no workflow at all ---------------------------------------------------------------------------------
E="$TMP_BASE/empty"; mkdir -p "$E" && git -C "$E" init -q
silent "a repo without .workflow/: silent" "$(cd "$E" && printf '{"status":"completed","workspace_roots":["%s"]}' "$E" | bash "$HOOK")"

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
