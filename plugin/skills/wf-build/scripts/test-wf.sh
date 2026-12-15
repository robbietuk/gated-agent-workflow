#!/usr/bin/env bash
# test-wf.sh - self-test for wf.sh. Builds a throwaway repo and walks one work item through every
# command: check-outline, slice-start, gate (red, cap, diff guard, green, reuse),
# evidence, verdict, note, commit, brief (and unfilled), pr (and pr-check), report and summary.
#
# Usage: bash plugin/skills/wf-build/scripts/test-wf.sh     (needs bash and git)
set -u

WF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/wf.sh"
[ -f "$WF" ] || { echo "cannot find $WF"; exit 2; }
TMP_BASE="$(mktemp -d 2>/dev/null || mktemp -d -t wftest)"
trap 'rm -rf "$TMP_BASE"' EXIT
# Same layout as a copy install, so wf.sh finds ../../../hooks/diff-guard.sh.
KIT="$TMP_BASE/kit"
mkdir -p "$KIT/skills/wf-build/scripts" "$KIT/hooks"
cp "$WF" "$KIT/skills/wf-build/scripts/wf.sh"
cp "$(dirname "$WF")/../../../hooks/diff-guard.sh" "$KIT/hooks/diff-guard.sh"
mkdir -p "$KIT/skills/wf-start/kit/templates"
cp "$(dirname "$WF")/../../wf-start/kit/templates/summary.md" "$KIT/skills/wf-start/kit/templates/summary.md"
PRT="$(dirname "$WF")/../../wf-start/kit/templates/pr-description.md"
W="bash $KIT/skills/wf-build/scripts/wf.sh"

R="$TMP_BASE/repo dir"           # a space in the path on purpose
mkdir -p "$R" && cd "$R" || exit 2
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "PASS  $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/      /' | head -n 20; }
expect() { # $1 name, $2 expected exit, $3 text the output must contain, then the command
  local name="$1" want="$2" text="$3"; shift 3
  local out rc
  out="$("$@" 2>&1)"; rc=$?
  if [ "$rc" = "$want" ] && { [ -z "$text" ] || printf '%s' "$out" | grep -qF -- "$text"; }; then ok "$name"
  else bad "$name (exit $rc, want $want, text '$text')" "$out"; fi
}

git init -q . && git config user.email t@example.invalid && git config user.name t && git config commit.gpgsign false
mkdir -p src tests .workflow/2026-01-01-demo
echo fail > src/state
cat > run-tests.sh <<'EOF'
#!/usr/bin/env bash
for t in tests/*.sh; do [ -f "$t" ] || continue; bash "$t" || { echo "FAILED $t"; exit 1; }; done
echo "all tests passed"
EOF
chmod +x run-tests.sh
cat > .workflow/config.env <<'EOF'
BUILD_CMD="true"
TEST_CMD="./run-tests.sh"
LINT_CMD=""
MAX_STOP_RUNS=3
MAX_SAME_FAILURE=0
MAX_VERIFY_ROUNDS=1
BASE_BRANCH="main"
EOF
printf 'WORK_DIR=.workflow/2026-01-01-demo\nTRACK=feature\nPHASE=plan\nSLICE=\n' > .workflow/active.env
D=.workflow/2026-01-01-demo
cat > $D/spec.md <<'EOF'
# Spec: demo
- **Requirement / hazard IDs:** SRS-1, HAZ-2
## Done when
- [ ] SRS-1 the state says pass
EOF
cat > $D/outline.md <<'EOF'
# Outline: demo
- **Status:** draft

### S1: make it pass
- **Goal:** the state says pass
- **Req IDs:** SRS-1
- **Risk:** low - demo
- **Depends on:** none
- **Files likely touched:** src/state
- **Acceptance criteria:**
  - AC1 (verify: test): Given the app, when tests run, then state is pass
  - AC2: the label looks right
  - AC3 (verify: run `test -f src/app-ok`): the app starts
  - AC4 (verify: run): it runs
- **Tests to write:**
  - tests/state_test.sh -> AC1
- **Status:** todo

### S2: second
- **Goal:** second change
- **Req IDs:** SRS-9
- **Risk:** medium
- **Depends on:** S3
- **Acceptance criteria:**
  - AC1 (verify: manual): looks fine
- **Tests to write:**
- **Status:** todo
EOF
printf '#!/usr/bin/env bash\n[ 1 -eq 1 ]\n' > tests/old_test.sh   # an existing test, from before the work item
git checkout -q -b main && git add -A && git commit -qm init

# ---- check-outline -------------------------------------------------------------------------------------
out="$($W check-outline 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "check-outline fails a bad outline" || bad "check-outline fails a bad outline" "$out"
for want in "S1: AC2 has no '(verify: test)'" "S1: AC4 is 'verify: run' but has no command" "S2 depends on S3" "HAZ-2 is in the spec but on no slice" "SRS-9 is on a slice but not in the spec"; do
  printf '%s' "$out" | grep -qF -- "$want" && ok "check-outline reports: $want" || bad "check-outline reports: $want" "$out"
done
sed -i.bak -e '/AC4 (verify: run): it runs/d' -e 's/  - AC2: the label/  - AC2 (verify: manual): the label/' -e 's/SRS-9/HAZ-2/' -e 's/Depends on:\*\* S3/Depends on:** S1/' $D/outline.md && rm -f $D/outline.md.bak
expect "check-outline passes a good outline" 0 "check-outline: OK (2 slices)" $W check-outline

# ---- slice-start ---------------------------------------------------------------------------------------
expect "slice-start refuses a draft outline" 1 "not approved" $W slice-start S1
sed -i.bak 's/^- \*\*Status:\*\* draft/- **Status:** approved 2026-01-02/' $D/outline.md && rm -f $D/outline.md.bak
expect "slice-start refuses outside the build phase" 1 "PHASE is not build" $W slice-start S1
sed -i.bak 's/^PHASE=plan/PHASE=build/' .workflow/active.env && rm -f .workflow/active.env.bak
expect "slice-start refuses a slice whose dependency is not done" 1 "S2 depends on S1" $W slice-start S2
echo scratch > stray.txt
expect "slice-start refuses a dirty tree" 1 "uncommitted changes" $W slice-start S1
rm -f stray.txt
expect "slice-start prints the slice block" 0 "### S1: make it pass" $W slice-start S1
grep -q '^SLICE=S1' .workflow/active.env && ok "slice-start sets SLICE in active.env" || bad "slice-start sets SLICE in active.env"

grep -q '^STATUS=implementing' $D/slices/S1.env && ok "slice-start marks the slice implementing" || bad "slice status after slice-start" "$(cat $D/slices/S1.env)"
grep -q 'Status:\*\* implementing' $D/outline.md && ok "slice-start marks the slice implementing in outline.md" || bad "outline status after slice-start"
expect "the removed lock command says so" 2 "removed in 4.0.0" $W lock S1 tests/state_test.sh
printf '#!/usr/bin/env bash\n[ "$(cat src/state)" = pass ]\n' > tests/state_test.sh

# ---- gate ----------------------------------------------------------------------------------------------
expect "gate is red while the code is wrong" 1 "RED S1: tests failed (run 1 of 3)" $W gate S1
echo pass > src/state
touch src/app-ok
echo 'x = 1  # noqa' > src/extra.py
out="$($W gate S1 2>&1)"
printf '%s' "$out" | grep -qF "RED S1: diff guard" && ! printf '%s' "$out" | grep -q PREMISE \
  && ok "gate runs the diff guard (no premise step: the cause is the line it names)" || bad "diff guard red" "$out"
rm -f src/extra.py
echo fail > src/state
out="$($W gate S1 2>&1)"; rc=$?
[ "$rc" = 4 ] && printf '%s' "$out" | grep -qF "CAP S1: red 3 runs in a row" && printf '%s' "$out" | grep -qF "your last fix did not make the gate green" \
  && printf '%s' "$out" | grep -qF "Do this before the brief" && ! printf '%s' "$out" | grep -q WARNING \
  && ok "gate stops at the red-run cap and asks for the premise before the brief (no warning after a diff guard red)" || bad "red-run cap (exit $rc)" "$out"
echo pass > src/state
sed -i.bak 's/^RED_RUNS=.*/RED_RUNS=0/' $D/slices/S1.env && rm -f $D/slices/S1.env.bak
rm -f src/app-ok
out="$($W gate S1 2>&1)"
printf '%s' "$out" | grep -qF "RED S1: run-check failed" && ! printf '%s' "$out" | grep -q PREMISE \
  && ok "gate runs the slice's verify: run commands; the first red run is a plain fix (no premise step)" || bad "first red run" "$out"
out="$($W gate S1 2>&1)"
printf '%s' "$out" | grep -qF "the same failure 2 runs in a row" && printf '%s' "$out" | grep -qF 'wf.sh note S1 premise "<premise> - <probe> - held|false"' \
  && ok "the second red run asks for the premise before another fix" || bad "second red run" "$out"
expect "note premise refuses a result other than held or false" 2 "held or false" $W note S1 premise "the app file is made by the build - ls src - maybe"
expect "note premise records a false premise" 0 "PREMISE recorded for S1: false" $W note S1 premise "the build creates src/app-ok - ls src after the build - false"
grep -q '	S1	premise	premise:false	the build creates src/app-ok' .workflow/failure-history.tsv && ok "a false premise goes into the failure history" || bad "premise history" "$(tail -n 2 .workflow/failure-history.tsv)"
! grep -q 'the build creates' $D/notes.md 2>/dev/null && ok "a premise is not parked as a PR note" || bad "premise in notes.md"
sed -i.bak 's/^MAX_SAME_FAILURE=0/MAX_SAME_FAILURE=3/' .workflow/config.env && rm -f .workflow/config.env.bak
sed -i.bak 's/^RED_RUNS=.*/RED_RUNS=1/' $D/slices/S1.env && rm -f $D/slices/S1.env.bak
out="$($W gate S1 2>&1)"; rc=$?
[ "$rc" = 4 ] && printf '%s' "$out" | grep -qF "Do this before the brief" && ! printf '%s' "$out" | grep -q WARNING \
  && ok "the same-failure cap asks for the premise before the brief (no warning: one was recorded)" || bad "same-failure cap (exit $rc)" "$out"
sed -i.bak 's/^RED_RUNS=.*/RED_RUNS=2/' $D/slices/S1.env && rm -f $D/slices/S1.env.bak
expect "a fix made without the asked-for premise gets a warning" 4 "WARNING S1: the last red run asked for the premise" $W gate S1
sed -i.bak 's/^MAX_SAME_FAILURE=3/MAX_SAME_FAILURE=0/' .workflow/config.env && rm -f .workflow/config.env.bak
sed -i.bak 's/^RED_RUNS=.*/RED_RUNS=0/' $D/slices/S1.env && rm -f $D/slices/S1.env.bak
touch src/app-ok
expect "gate is green when build, tests, run checks and guard pass" 0 "GREEN S1" $W gate S1
grep -q '^RED_RUNS=0' $D/slices/S1.env && ok "a green run resets the red count" || bad "red count reset"
expect "gate --reuse reuses a green run of the same tree" 0 "GREEN (reused" $W gate S1 --reuse

# ---- evidence, verdict, note, commit -------------------------------------------------------------------
expect "evidence says the gate is green on this tree" 0 "Gate: GREEN on this exact tree" $W evidence S1
expect "commit refuses without a PASS verdict" 1 "no PASS verdict" $W commit S1 "make it pass"
expect "verdict FIX counts a round" 0 "FIX round 1 of 1" $W verdict S1 FIX
expect "verdict FIX past the cap says brief" 4 "CAP S1: verifier still says FIX" $W verdict S1 FIX the test name is wrong
grep -q '	process:verifier-fix	the test name is wrong' .workflow/failure-history.tsv && ok "verdict keeps the whole unquoted reason" || bad "verdict reason" "$(tail -n 2 $H)"
expect "note parks a minor finding" 0 "NOTED" $W note S1 "rename x to state_value"
expect "verdict PASS" 0 "PASS recorded" $W verdict S1 PASS
echo "// later edit" >> src/state
expect "commit refuses when files changed after the green gate" 1 "not green on this exact tree" $W commit S1 "make it pass"
sed -i.bak '$d' src/state && rm -f src/state.bak
expect "commit succeeds when PASS and green on this tree" 0 "COMMITTED S1" $W commit S1 "make it pass"
git log -1 --format=%B | grep -q '^Gate: green on tree ' && ok "slice commit has the Gate trailer" || bad "Gate trailer" "$(git log -1 --format=%B)"
git log -1 --format=%B | grep -q '^Req-IDs: SRS-1' && ok "slice commit has the Req-IDs trailer" || bad "Req-IDs trailer"
[ -f $D/slice-S1-report.md ] && grep -q 'AC2 (verify: manual)' $D/slice-S1-report.md && ok "slice report lists the manual check" || bad "slice report" "$(cat $D/slice-S1-report.md 2>/dev/null)"

# ---- brief, pr, report ---------------------------------------------------------------------------------
expect "slice-start S2 once S1 is done" 0 "SLICE S2" $W slice-start S2
echo "half done" > src/second
$W verdict S2 STOP "AC1 contradicts the spec" > /dev/null 2>&1
$W note S2 premise "the spec allows two states - grep the spec for states - held" > /dev/null 2>&1
expect "brief keeps the work on a backup branch" 0 "Work kept on wf-backup/2026-01-01-demo/S2-1" $W brief S2 "plan issue"
git show wf-backup/2026-01-01-demo/S2-1:src/second 2>/dev/null | grep -q 'half done' && ok "the backup branch holds the uncommitted work" || bad "backup branch content"
[ -f src/second ] && ok "brief leaves the working tree as it was" || bad "brief changed the working tree"
grep -q '^PHASE=escalated' .workflow/active.env && ok "brief sets PHASE=escalated" || bad "brief PHASE"
grep -q 'Brief: S2 - plan issue' $D/decisions.md && ok "brief starts the decisions.md entry" || bad "decisions.md entry"
B="$(sed -n '/Brief: S2 - plan issue/,$p' $D/decisions.md)"
for want in "**What we're doing.** Work item 2026-01-01-demo (feature), slice S2 (2 of 2): second change." \
            "- S1: done (" "make it pass" "- S2: this slice, stopped here." "0 red gate run(s)" "1 STOP" \
            "Verifier's last finding: AC1 contradicts the spec" "Premise checked: the spec allows two states - grep the spec for states - held" "**What we're stuck on.**" "**Why we're stuck.**" \
            "3. <option 3>" "Or reply with your own instruction." "Safe: the work is kept on \`wf-backup/2026-01-01-demo/S2-1\`"; do
  printf '%s' "$B" | grep -qF -- "$want" && ok "brief has: $want" || bad "brief has: $want" "$B"
done
printf '%s' "$B" | awk '/What we.re doing/{a=NR} /What we.ve done/{b=NR} /What we.re stuck on/{c=NR} /What we need from you/{d=NR} END{exit !(a<b && b<c && c<d)}' \
  && ok "brief order: context, progress, blocker, decision last" || bad "brief order" "$B"
expect "unfilled lists the fields still to fill" 1 "<the blocker in one or two plain sentences>" $W unfilled brief
sed -i.bak -E '/Brief: S2/,$ { /^- Decision: /! s/<[a-z][^<>]* [^<>]*>/filled/g; }' $D/decisions.md && rm -f $D/decisions.md.bak
expect "unfilled passes a filled brief (Decision is left for /wf-escalate)" 0 "FILLED" $W unfilled brief
sed -i.bak 's/^- Decision: <filled by .*/- Decision: option 2, resume with the hint/' $D/decisions.md && rm -f $D/decisions.md.bak
sed -i.bak 's/^PHASE=.*/PHASE=build/' .workflow/active.env && rm -f .workflow/active.env.bak
expect "slice-start resumes an escalated slice with its work in place" 0 "RESUME S2" $W slice-start S2
grep -q '^RED_RUNS=0' $D/slices/S2.env && grep -q '^STATUS=implementing' $D/slices/S2.env && ok "resume gives a fresh budget" || bad "resume state" "$(cat $D/slices/S2.env)"
expect "pr refuses while a slice is not done" 1 "every slice must be done" $W pr
sed -i.bak '/^### S2/,$d' $D/outline.md && rm -f $D/outline.md.bak
rm -f src/second
git checkout -q -b feature/demo 2>/dev/null
expect "pr writes the traceability matrix" 0 "TRACEABILITY=" $W pr
grep -q '| SRS-1 | S1 | tests/state_test.sh |' $D/traceability.md && ok "traceability maps req -> slice -> test" || bad "traceability" "$(cat $D/traceability.md)"
grep -q 'rename x to state_value' $D/traceability.md && ok "pr lists parked notes" || bad "parked notes"
grep -q '^TEST-EDITS: none' <<<"$($W pr)" && grep -A2 '^## Test edits' $D/traceability.md | grep -qx 'None.' \
  && ok "pr: no test edits when each test is only written once" || bad "pr test edits (none)" "$(sed -n '/## Test edits/,$p' $D/traceability.md)"
printf '#!/usr/bin/env bash\n[ 2 -gt 1 ]\n' > tests/new_test.sh && git add tests && git commit -qm "feat(S9): add a branch test"
expect "pr: a test only written once is not an edit" 0 "TEST-EDITS: none" $W pr
printf '# relaxed\n' >> tests/new_test.sh; printf '#!/usr/bin/env bash\ntrue\n' > tests/old_test.sh
git add tests && git commit -qm "fix(review): relax the tests"
expect "pr counts test files changed after they were written" 0 "TEST-EDITS: 2 test file(s)" $W pr
TE="$(sed -n '/^## Test edits/,$p' $D/traceability.md)"
for want in '- `tests/new_test.sh`: added in' 'feat(S9): add a branch test, then changed by:' '  - ' 'fix(review): relax the tests' '+# relaxed' \
            '- `tests/old_test.sh`: an existing test, changed by:' '-[ 1 -eq 1 ]'; do
  printf '%s' "$TE" | grep -qF -- "$want" && ok "test edits show: $want" || bad "test edits show: $want" "$TE"
done
git revert --no-edit HEAD HEAD~1 >/dev/null && $W pr >/dev/null || bad "fixture: revert the test edits"
P=$D/pr-description.md
cp "$PRT" $P
expect "pr-check lists the template's open fields" 1 "UNFILLED" $W pr-check
{ sed -E '/^<summary>/! s/<[a-z][^<>]* [^<>]*>/filled/g; s/\(<how many> IDs\)/(1 ID)/' "$PRT" | sed '/^<\/details>/d'; cat $D/traceability.md; echo; echo '</details>'; } > $P
expect "pr-check passes a filled briefing that keeps every req ID" 0 "PR DESCRIPTION OK" $W pr-check
expect "pr-check reads a named file" 0 "PR DESCRIPTION OK" $W pr-check $P
sed 's/SRS-1/SRS-X/g' $P > $P.alt
expect "pr-check flags a req ID missing from the description" 1 "NO TRACE: SRS-1" $W pr-check $P.alt
awk '/^## Verification/{for(i=0;i<41;i++) print "- pasted log line " i} {print}' $P > $P.alt
expect "pr-check flags a briefing over 40 lines" 1 "LONG: " $W pr-check $P.alt
awk '/^## Why/{w=1} /^## What changed/{w=0; print "## What changed"; print "- moved"; print "## Why"; print "- moved"; skip=1; next} skip&&/^## /{skip=0} skip{next} w{next} {print}' $P > $P.alt
expect "pr-check flags headings out of order" 1 "ORDER: " $W pr-check $P.alt
sed 's/^## Tradeoffs/## Test evidence/' $P > $P.alt
expect "pr-check flags a heading the template does not have" 1 "UNKNOWN heading: ## Test evidence" $W pr-check $P.alt
sed '/^## Why/d' $P > $P.alt
expect "pr-check flags a missing required heading" 1 "MISSING heading: ## Why" $W pr-check $P.alt
rm -f $P.alt
expect "report counts gate runs and verdicts" 0 "| S1 | done |" $W report
expect "summary writes the closing summary from the template" 0 "SUMMARY=$D/summary.md" $W summary
for want in "# Work item summary: 2026-01-01-demo" "| S1 | the state says pass | make it pass |" "- 2026-" "Brief: S2 - plan issue: option 2, resume with the hint" \
            "Traceability: 1 requirement" "[S1] AC2 (verify: manual)" "## What we need from you"; do
  grep -qF -- "$want" $D/summary.md && ok "summary has: $want" || bad "summary has: $want" "$(cat $D/summary.md)"
done
grep -q '@@' $D/summary.md && bad "summary left a @@ token" "$(grep '@@' $D/summary.md)" || ok "summary replaces every @@ token"
expect "unfilled lists the summary's open fields" 1 "UNFILLED" $W unfilled summary
sed -i.bak -E 's/<[a-z][^<>]* [^<>]*>/filled/g' $D/summary.md && rm -f $D/summary.md.bak
expect "unfilled passes a filled summary" 0 "FILLED" $W unfilled summary
echo "# a later edit to an earlier slice's test" >> tests/state_test.sh
expect "an edited test is an ordinary change: the branch gate just runs it" 0 "GREEN PR" $W gate PR
git checkout -q -- tests/state_test.sh

# ---- failure history (read by /wf-retro) ---------------------------------------------------------------
H=.workflow/failure-history.tsv
[ -f $H ] && head -n 1 $H | grep -q '^date	work_item	slice	source	key	detail	snapshot$' && ok "failure history has its header" || bad "failure history header" "$(head -n 3 $H 2>/dev/null)"
grep -q '	gate-tests	' $H && ok "a red gate is recorded in the failure history" || bad "red gate not in history" "$(cat $H)"
grep -q '	verify-FIX	process:verifier-fix	' $H && ok "a FIX verdict is recorded" || bad "FIX not in history"
grep -q '	brief	process:brief	plan issue	$' $H && ok "a brief is recorded" || bad "brief not in history"
[ -f .workflow/.gitattributes ] && grep -qx '\*.tsv merge=union text eol=lf' .workflow/.gitattributes && ok "the history is union-merged (.workflow/.gitattributes)" || bad "no union merge for the history"
head -n 2 $H | tail -n 1 | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}	' && ok "history lines carry a timestamp" || bad "history timestamp" "$(head -n 2 $H)"
# Keys from real tool output (ruff full and concise, ast-grep, pyrefly, clang-tidy, pytest).
cat > keys.log <<'KEYS'
I001 [*] Import block is un-sorted or un-formatted
 --> t.py:1:1
E722 Do not use bare `except`
 --> t.py:4:1
src/a.py:10:5: S110 `try`-`except`-`pass` detected
error[py-no-sleep-in-tests]: Do not sleep in tests
ERROR Argument `int` is not assignable to parameter `x` [bad-argument-type]
foo.cpp:20:3: warning: use nullptr [modernize-use-nullptr]
FAILED tests/ui/test_screen.py::test_button - AssertionError
KEYS
keys="$($W keys keys.log lint | cut -f1 | tr '\n' ' ')"
[ "$keys" = "lint:I001 lint:E722 lint:S110 lint:py-no-sleep-in-tests types:bad-argument-type lint:modernize-use-nullptr test:tests/ui/test_screen.py::test_button " ] \
  && ok "failure keys from ruff (full + concise), ast-grep, pyrefly, clang-tidy, pytest" || bad "failure keys" "$keys"
# CRLF output (native Windows tools) gives the same keys as LF output.
sed 's/$/\r/' keys.log > keys-crlf.log
keyscr="$($W keys keys-crlf.log lint | cut -f1 | tr '\n' ' ')"
[ "$keyscr" = "$keys" ] && ok "CRLF tool output gives the same failure keys" || bad "CRLF keys" "$keyscr"
# Many errors: one key per distinct rule, at most 8, the first ones in the log.
for i in 1 2 3 4 5 6 7 8 9 10; do echo "src/m.py:$i:1: E70$i statement"; echo "src/n.py:$i:1: E70$i statement"; done > many.log
many="$($W keys many.log lint | cut -f1)"
[ "$(printf '%s\n' "$many" | wc -l | tr -d ' ')" = 8 ] && [ "$(printf '%s\n' "$many" | head -n 1)" = "lint:E701" ] \
  && ok "a long log gives at most 8 distinct keys, in log order" || bad "many keys" "$many"
rm -f keys-crlf.log many.log
echo "something odd" > odd.log
[ "$($W keys odd.log build | cut -f1)" = "build:unclassified" ] && ok "unknown output falls back to <step>:unclassified" || bad "fallback key"
rm -f keys.log odd.log
expect "observe records an agent observation" 0 "OBSERVED" $W observe S1 plan slice-too-big "split the slice twice"
grep -q '	S1	observe-plan	plan:slice-too-big	split the slice twice' $H && ok "observe writes source observe-<area>" || bad "observe line" "$(tail -n 2 $H)"
expect "observe refuses a key that is not kebab-case" 2 "kebab-case" $W observe S1 plan "Slice Too Big" "x"
expect "observe refuses an unknown area" 2 "usage" $W observe S1 feelings key text
# Master switch: SELF_AUDIT=false records nothing.
before="$(wc -l < $H)"
echo 'SELF_AUDIT=false' >> .workflow/config.env
expect "observe is skipped with SELF_AUDIT=false" 0 "SKIPPED: SELF_AUDIT=false" $W observe S1 plan off-key "should not land"
expect "record is skipped with SELF_AUDIT=false" 0 "SKIPPED: SELF_AUDIT=false" $W record ci off-check "should not land"
[ "$(wc -l < $H)" = "$before" ] && ! grep -q 'off-key\|off-check' $H && ok "SELF_AUDIT=false writes no history" || bad "history grew with SELF_AUDIT=false" "$(tail -n 3 $H)"
sed -i.bak '/^SELF_AUDIT=false$/d' .workflow/config.env && rm -f .workflow/config.env.bak
expect "record adds a CI failure" 0 "RECORDED" $W record ci qt-build "Qt build failed on Windows runner"
grep -q '	record-ci	ci:qt-build	Qt build failed' $H && ok "record writes area:key and text" || bad "record line" "$(tail -n 2 $H)"
expect "record refuses an unknown area" 2 "usage" $W record nonsense key text

# ---- snapshots and work items (for /wf-retro --replay and its measurements) -----------------------------
snap="$(awk -F'\t' '$4 == "gate-tests" && $7 != "" { s = $7 } END { print s }' $H)"
[ -n "$snap" ] && git cat-file -e "$snap^{commit}" 2>/dev/null && ok "a red gate keeps the failing code as a commit" || bad "red gate snapshot" "$(cat $H)"
git for-each-ref --format='%(refname)' refs/wf/snap | grep -q "/$snap\$" && ok "the snapshot is kept by a refs/wf/snap ref" || bad "snapshot ref" "$(git for-each-ref refs/wf/snap)"
[ -z "$(git status --porcelain -- . ':(exclude).workflow')" ] && ok "snapshots leave the working tree and index alone" || bad "snapshot changed the tree" "$(git status --porcelain)"
rsnap="$(awk -F'\t' '$5 == "ci:qt-build" { print $7 }' $H)"
[ "$rsnap" = "$(git rev-parse HEAD)" ] && ok "record on a clean tree points at HEAD" || bad "record snapshot" "$rsnap"
grep -q "^[0-9-]*	2026-01-01-demo	$(git rev-parse HEAD)	" .workflow/work-items.tsv 2>/dev/null && ok "pr writes the work item's head to work-items.tsv" || bad "work-items row" "$(cat .workflow/work-items.tsv 2>/dev/null)"
expect "usage records tokens" 0 "RECORDED 120000 tokens" $W usage 120000 "two verifier rounds"
awk -F'\t' '$2 == "2026-01-01-demo" && $4 == "120000" && $5 == "two verifier rounds"' .workflow/work-items.tsv | grep -q . && [ "$(grep -c 2026-01-01-demo .workflow/work-items.tsv)" = 1 ] \
  && ok "usage updates the same row" || bad "usage row" "$(cat .workflow/work-items.tsv)"
expect "usage refuses a non-number" 2 "usage" $W usage lots
$W usage 130000 'logs in C:\temp\new dir' > /dev/null
[ "$(grep -c 2026-01-01-demo .workflow/work-items.tsv)" = 1 ] && grep -qF 'C:\temp\new dir' .workflow/work-items.tsv && ok "a backslash in a usage note stays as written" || bad "backslash in usage note" "$(cat .workflow/work-items.tsv)"
# Master switch off (also with a Windows line ending and a capital F): nothing at all is written.
cp .workflow/config.env .workflow/config.env.on
printf 'SELF_AUDIT=False\r\n' >> .workflow/config.env
hb="$(cksum < $H)"; ib="$(cksum < .workflow/work-items.tsv)"; rb="$(git for-each-ref refs/wf | cksum)"
expect "usage is skipped with SELF_AUDIT=False (CRLF config)" 0 "SKIPPED: SELF_AUDIT=false" $W usage 5 "off"
expect "record is skipped with SELF_AUDIT=False (CRLF config)" 0 "SKIPPED" $W record ci off-crlf "should not land"
$W verdict S1 FIX "off" > /dev/null 2>&1; $W brief S1 "off brief" > /dev/null 2>&1
[ "$(cksum < $H)" = "$hb" ] && [ "$(cksum < .workflow/work-items.tsv)" = "$ib" ] && [ "$(git for-each-ref refs/wf | cksum)" = "$rb" ] \
  && ok "SELF_AUDIT off: verdict, brief, record and usage write no history, rows or refs" || bad "wrote with the audit off" "$(tail -n 3 $H)"
mv .workflow/config.env.on .workflow/config.env
[ "$(git rev-parse -q --verify refs/wf/head/2026-01-01-demo)" = "$(git rev-parse HEAD)" ] && ok "pr keeps the head under refs/wf/head/" || bad "head ref" "$(git for-each-ref refs/wf/head)"

# ---- banned-API keys name what is banned ---------------------------------------------------------------
cp .workflow/config.env .workflow/config.env.keep
printf '%s\n' 'LINT_CMD="printf \"%s\\n\" \"src/a.py:3:1: TID251 \\\`time.sleep\\\` is banned: use qtbot.waitUntil\" \"src/b.py:1:1: E501 Line too long\"; exit 1"' >> .workflow/config.env
expect "a red lint gate on the branch" 1 "" $W gate PR
grep -q '	gate-lint	lint:TID251:time.sleep	' $H && ok "a TID251 hit is keyed by the banned name" || bad "TID251 key" "$(grep gate-lint $H; cat $D/runs/gate-PR.log)"
grep -q '	gate-lint	lint:E501	' $H && ok "other ruff codes keep their plain key" || bad "E501 key" "$(grep gate-lint $H)"
mv .workflow/config.env.keep .workflow/config.env

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
