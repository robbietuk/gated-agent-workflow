#!/usr/bin/env bash
# test-retro.sh - self-test for retro.sh (/wf-retro). Builds a throwaway repo with a failure history, a
# findings ledger and earlier decisions, and checks the ranking, the areas, the work-item view, the
# quiet/reopened/regressed logic and --decide.
#
# Usage: bash plugin/skills/wf-retro/scripts/test-retro.sh     (needs bash and git)
set -u
RETRO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/retro.sh"
[ -f "$RETRO" ] || { echo "cannot find $RETRO"; exit 2; }
TMP="$(mktemp -d 2>/dev/null || mktemp -d -t retrotest)"
trap 'rm -rf "$TMP"' EXIT
R="$TMP/repo dir"; mkdir -p "$R" && cd "$R" || exit 2
git init -q . && git config user.email t@example.invalid && git config user.name t && git config commit.gpgsign false
git commit -q --allow-empty -m init
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "PASS  $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/      /' | head -n 40; }
has() { printf '%s\n' "$2" | grep -qF -- "$3" && ok "$1" || bad "$1 (want: $3)" "$2"; }
hasnt() { printf '%s\n' "$2" | grep -qF -- "$3" && bad "$1 (did not want: $3)" "$2" || ok "$1"; }
section() { printf '%s\n' "$1" | awk -v h="## $2" 'index($0, h) == 1 { on = 1; next } on && /^## / { exit } on'; }

out="$(bash "$RETRO" 2>&1)"; rc=$?
[ $rc -eq 0 ] && ok "runs with no history" || bad "no history exit $rc" "$out"
has "says there is no history yet" "$out" "History: none yet"

mkdir -p .workflow
T="$(printf '\t')"
{
  printf 'date\twork_item\tslice\tsource\tkey\tdetail\n'
  printf '2026-11-01\twi-a\tS1\tgate-lint\tlint:E501\tsrc/a.py:1:1: E501 too long\n'
  printf '2026-11-02\twi-b\tS1\tgate-lint\tlint:E501\tsrc/b.py:1:1: E501 too long\n'
  printf '2026-11-03\twi-b\tS2\tgate-tests\ttest:tests/ui/test_x.py::test_btn\tFAILED tests/ui/test_x.py::test_btn\n'
  printf '2026-11-04\twi-c\tS1\tgate-tests\ttest:tests/ui/test_x.py::test_btn\tFAILED tests/ui/test_x.py::test_btn\n'
  printf '2026-11-04\twi-c\tS1\tgate-tests\ttest:tests/ui/test_x.py::test_btn\tFAILED tests/ui/test_x.py::test_btn\n'
  printf '2026-11-04\twi-c\tS1\trecord-ci\tci:windows-build\tQt build failed\n'
  printf '2026-11-05\twi-d\tS1\trecord-ci\tci:windows-build\tQt build failed\n'
  printf '2026-11-05\twi-d\tS1\tgate-types\ttypes:bad-assignment\tERROR x\n'
  printf '2026-11-05\twi-d\tPR\trecord-review\treview:missing-error-log\tno logging on the error path\n'
  printf '2026-11-06\twi-e\tS1\trecord-review\treview:missing-error-log\tno logging again\n'
  printf '2026-11-06\twi-e\tS1\tgate-tests\ttest:tests/core/test_once.py::test_a\tFAILED once\n'
  printf '2026-11-06\twi-e\tS1\tgate-tests\ttest:tests/core/test_three.py::test_b\tFAILED\n'
  printf '2026-11-06\twi-e\tS1\tgate-tests\ttest:tests/core/test_three.py::test_b\tFAILED\n'
  printf '2026-11-06\twi-e\tS1\tgate-tests\ttest:tests/core/test_three.py::test_b\tFAILED\n'
  printf '2026-11-07\twi-f\tS1\tgate-build\tbuild:-Wunused-variable\tunused\n'
  printf '2026-11-08\twi-g\tS1\tgate-build\tbuild:-Wunused-variable\tunused\n'
  printf '2026-11-08\twi-g\tS1\tverify-FIX\tprocess:verifier-fix\tmissing check\n'
  printf '2026-11-08\twi-f\tS1\tverify-FIX\tprocess:verifier-fix\tmissing check\n'
  printf 'garbage line without tabs\n'
} > .workflow/failure-history.tsv
# First retro in a new repo: no retro-decisions.tsv yet. The history must still be read (it once read as decisions).
first="$(bash "$RETRO" 2>&1)"
has "first run with no decisions file reads the history" "$first" "History: 18 failure lines"
has "first run with no decisions file lists offenders" "$(section "$first" OFFENDERS)" "| ci:windows-build | ci | 2 | 2 |"
has "first run: the gate check waits for GATE_AUDIT_EVERY work items" "$(section "$first" "GATE CHECK")" "Not due: never done, 7 of 10"
printf 'date\tkey\tdecision\tseen_items\tremedy\n2026-11-02\tlint:E501\trejected\t2\tline length is fine here\n2026-11-06\tbuild:-Wunused-variable\taccepted\t0\t-Werror=unused-variable\n' > .workflow/retro-decisions.tsv
cat > .workflow/findings-ledger.md <<'L'
# Findings ledger
| Pattern | Tool - rule idea | Seen | Last seen (work item, date) | Examples (file:line) | Rule |
|---|---|---|---|---|---|
| sleeps in the UI thread | ruff TID251 - ban time.sleep in ui/ | 3 | wi-e, 2026-11-06 | ui/a.py:3 | |
| bare except in alarm code | ruff BLE001 | 2 | wi-d, 2026-11-05 | alarm.py:9 | ruff:BLE001 (abc123) |
| one-off naming | none | 1 | wi-a, 2026-11-01 | a.py:1 | |
L

out="$(bash "$RETRO" --item wi-d 2>&1)"; rc=$?
[ $rc -eq 0 ] && ok "runs on a history" || bad "exit $rc" "$out"
has "counts lines and work items" "$out" "History: 18 failure lines (+0 agent observations), 7 work items"
has "names the last retro" "$out" "Last retro: 2026-11-06"
off="$(section "$out" OFFENDERS)"
has "a UI test in two work items is an offender, area ui" "$off" "| test:tests/ui/test_x.py::test_btn | ui | 2 | 3 |"
has "a CI check failing in two work items is an offender" "$off" "| ci:windows-build | ci | 2 | 2 |"
has "a code-read finding in two work items is an offender" "$off" "| review:missing-error-log | review | 2 | 2 |"
has "three hits in one work item is an offender" "$off" "| test:tests/core/test_three.py::test_b | test | 1 | 3 |"
hasnt "a one-off is not an offender" "$off" "test_once"
hasnt "process keys (verdicts, briefs, caps) are never offenders" "$off" "process:"
has "process keys are counted in the summary" "$(section "$out" SUMMARY)" "process | 2 | 2"
hasnt "a rejected key stays quiet until it spreads again" "$off" "lint:E501"
has "an accepted key that fails again is REGRESSED" "$off" "REGRESSED (accepted 2026-11-06, 2 hits since)"
first="$(printf '%s\n' "$off" | sed -n '2p')"
case "$first" in "1 | "*) ok "offenders are numbered from 1" ;; *) bad "numbering" "$off" ;; esac
printf '%s\n' "$off" | awk -F' [|] ' 'NR > 1 && p != "" && $4 + 0 > p { bad = 1 } NR > 1 { p = $4 + 0 } END { exit bad }' \
  && ok "offenders are ranked by work items" || bad "ranking" "$off"
has "marks hits in the given work item" "$off" "| ci:windows-build | ci | 2 | 2 | 2026-11-05 | 1 | open |"
this="$(section "$out" "THIS WORK ITEM")"
has "lists the work item's own failures" "$this" "types:bad-assignment | types | 1 | 1"
dec="$(section "$out" DECIDED)"
has "a quiet decision is listed, with the work items since" "$dec" "lint:E501 | rejected | 2026-11-02 | 0 | 5"
led="$(section "$out" LEDGER)"
has "ledger rows at the threshold with no rule are listed" "$led" "sleeps in the UI thread | 3"
hasnt "ledger rows with a rule are not" "$led" "bare except"
hasnt "ledger rows under the threshold are not" "$led" "one-off naming"

# A rejected key that spreads to RETRO_MIN_ITEMS more work items is reopened.
printf '2026-11-09\twi-h\tS1\tgate-lint\tlint:E501\tlong\n2026-11-10\twi-i\tS1\tgate-lint\tlint:E501\tlong\n' >> .workflow/failure-history.tsv
out="$(bash "$RETRO" 2>&1)"
has "a rejected key that spreads again is REOPENED" "$(section "$out" OFFENDERS)" "REOPENED (rejected 2026-11-02, 2 work items since)"

# Config: RETRO_MIN_ITEMS and --since.
printf 'RETRO_MIN_ITEMS=3\n' > .workflow/config.env
out="$(bash "$RETRO" 2>&1)"
hasnt "RETRO_MIN_ITEMS=3 drops keys seen in 2 work items" "$(section "$out" OFFENDERS)" "ci:windows-build"
rm .workflow/config.env
out="$(bash "$RETRO" --since 2026-11-05 2>&1)"
hasnt "--since leaves out older history" "$(section "$out" OFFENDERS)" "test_x.py"
expect_rc() { "$@" > /dev/null 2>&1; echo $?; }
[ "$(expect_rc bash "$RETRO" --since 5-11-2026)" = 2 ] && ok "--since refuses a bad date" || bad "--since bad date"

# --decide
out="$(bash "$RETRO" --decide ci:windows-build accepted "add the Windows Qt build to CI_CMD" 2>&1)"
has "--decide records a decision" "$out" "DECIDED ci:windows-build: accepted (seen in 2 work items)"
tail -n 1 .workflow/retro-decisions.tsv | grep -q "	ci:windows-build	accepted	2	add the Windows Qt build" && ok "--decide writes the row" || bad "decide row" "$(cat .workflow/retro-decisions.tsv)"
[ "$(expect_rc bash "$RETRO" --decide x maybe because)" = 2 ] && ok "--decide refuses an unknown decision" || bad "--decide bad decision"
out="$(bash "$RETRO" 2>&1)"
hasnt "an accepted key with no new hits leaves the offenders" "$(section "$out" OFFENDERS)" "ci:windows-build"

# ---- adaptive rule ledger (## RULES) --------------------------------------------------------------------
{
  printf 'added\tid\tfires\ttargets\tstatus\tsummary\n'
  printf '2026-11-05\terror-log\tlint:E501\treview:missing-error-log\tactive\tlog errors with the alarm id\n'
  printf '2026-11-06\tunused-var\tlint:NOPE\tbuild:-Wunused-variable\tactive\tno unused variables\n'
  printf '2026-11-08\tline-length\tlint:E501\t-\tactive\tshort lines\n'
  printf '2026-11-01\tquiet-one\tlint:NEVER\t-\tactive\tnever fires\n'
  printf '2026-11-01\told-one\tlint:OLD\t-\tretired:2026-11-02:Robert\tgone\n'
} > .workflow/rules.tsv
out="$(bash "$RETRO" 2>&1)"; rules="$(section "$out" RULES)"
has "RULES counts active rules only" "$out" "## RULES (adaptive ledger, 4 active"
has "a rule whose target dropped is WORKING" "$rules" "error-log | 2026-11-05 | 5 | 2 / 2 | 0.25 -> 0.20 | WORKING"
has "a rule whose target did not drop is NOT WORKING" "$rules" "unused-var | 2026-11-06 | 4 | 0 / 0 | 0.00 -> 0.50 | NOT WORKING"
has "a rule that trips in most work items is COSTLY" "$rules" "line-length | 2026-11-08 | 2 | 2 / 2 | - -> - | COSTLY"
has "a rule with no hits is QUIET" "$rules" "quiet-one | 2026-11-01 | 8 | 0 / 0 | - -> - | QUIET"
hasnt "a retired rule is not evaluated" "$rules" "old-one"
out="$(bash "$RETRO" --rule-add sleep-ui lint:TID251 review:sleep-in-ui "no time.sleep in ui/" 2>&1)"
has "--rule-add adds a rule" "$out" "RULE ADDED sleep-ui"
has "--rule-add starts it as a candidate" "$out" "as a candidate"
has "a new rule is TOO EARLY" "$(section "$(bash "$RETRO" 2>&1)" RULES)" "sleep-ui | $(date '+%Y-%m-%d') | 0 | 0 / 0 |"
[ "$(expect_rc bash "$RETRO" --rule-add sleep-ui lint:X - again)" = 2 ] && ok "--rule-add refuses a duplicate id" || bad "duplicate rule"
expect_rc bash "$RETRO" --rule-edit sleep-ui "Use qtbot.waitUntil, not time.sleep, in ui/" >/dev/null
grep -q '	sleep-ui	.*	candidate	Use qtbot.waitUntil' .workflow/rules.tsv && ok "--rule-edit rewords a rule" || bad "rule edit" "$(cat .workflow/rules.tsv)"
expect_rc bash "$RETRO" --rule-merge line-length error-log >/dev/null
grep -q '	line-length	.*	merged:error-log	' .workflow/rules.tsv && ok "--rule-merge marks the merged rule" || bad "merge status" "$(cat .workflow/rules.tsv)"
awk -F'\t' '$2 == "error-log" { print $3 "|" $4 }' .workflow/rules.tsv | grep -qx 'lint:E501|review:missing-error-log' && ok "--rule-merge keeps keys without duplicates" || bad "merge keys" "$(cat .workflow/rules.tsv)"
[ "$(expect_rc bash "$RETRO" --rule-retire quiet-one "no longer needed")" = 2 ] && ok "--rule-retire refuses without --approved-by" || bad "retire without approval"
grep -q '	quiet-one	.*	active	' .workflow/rules.tsv && ok "the rule stays active after a refused retire" || bad "refused retire changed the rule"
printf 'WORK_DIR=.workflow/wi-x\nPHASE=build\n' > .workflow/active.env
[ "$(expect_rc bash "$RETRO" --rule-retire quiet-one --approved-by Robert "during a build")" = 2 ] && ok "--rule-retire refuses during PHASE=build" || bad "retire during build"
rm .workflow/active.env
out="$(bash "$RETRO" --rule-retire quiet-one --approved-by Robert "the type now makes it impossible" 2>&1)"
has "--rule-retire with a named approval retires it" "$out" "RULE RETIRED quiet-one (approved by Robert)"
has "--rule-retire prints the line for the person to confirm" "$out" "rule quiet-one: never fires | fires lint:NEVER"
grep -q 'RETIRED rule quiet-one, approved by Robert' .workflow/rules-log.md && ok "the retirement is logged" || bad "rules-log" "$(cat .workflow/rules-log.md)"

# A fires key covers its sub-keys: lint:TID251 counts lint:TID251:time.sleep.
cp .workflow/rules.tsv "$TMP/rules.keep"
printf '2026-11-08\tban-sleep\tlint:TID251\t-\tactive\tno sleeps\n' >> .workflow/rules.tsv
printf '2026-11-09\twi-h\tS1\tgate-lint\tlint:TID251:time.sleep\tsleep\n' >> .workflow/failure-history.tsv
has "a fires key matches its sub-keys" "$(section "$(bash "$RETRO" 2>&1)" RULES)" "ban-sleep | 2026-11-08 | 2 | 1 / 1 |"
printf '2026-11-08\tban-pickle\tlint:TID251:pickle\t-\tactive\tno pickle\n' >> .workflow/rules.tsv
has "a narrower fires key does not count another ban" "$(section "$(bash "$RETRO" 2>&1)" RULES)" "ban-pickle | 2026-11-08 | 2 | 0 / 0 |"
cp "$TMP/rules.keep" .workflow/rules.tsv
sed -i.bak '/lint:TID251:time.sleep/d' .workflow/failure-history.tsv && rm -f .workflow/failure-history.tsv.bak

# A candidate rule (trial stage): shown with its trial, promoted only after RULE_TRIAL_ITEMS work items without false alarms.
printf '2026-11-09\tcand\tlint:CAND\t-\tcandidate\ttrial rule\n' >> .workflow/rules.tsv
has "RULES shows a candidate in its trial" "$(section "$(bash "$RETRO" 2>&1)" RULES)" "cand | 2026-11-09 | 1 | 0 / 0 | - -> - | CANDIDATE, trial 1 of 3"
[ "$(expect_rc bash "$RETRO" --rule-promote cand)" = 2 ] && ok "--rule-promote refuses during the trial" || bad "promote too early"
printf 'RULE_TRIAL_ITEMS=1\n' > .workflow/config.env
has "RULES says when a candidate is ready" "$(section "$(bash "$RETRO" 2>&1)" RULES)" "CANDIDATE, READY TO PROMOTE"
printf '2026-11-10\twi-i\tS1\trecord-review\treview:false-alarm-cand\tflagged a log call\n' >> .workflow/failure-history.tsv
has "RULES shows false alarms in a trial" "$(section "$(bash "$RETRO" 2>&1)" RULES)" "CANDIDATE, 1 FALSE ALARMS"
[ "$(expect_rc bash "$RETRO" --rule-promote cand)" = 2 ] && ok "--rule-promote refuses a candidate with false alarms" || bad "promote with false alarm"
sed -i.bak '/review:false-alarm-cand/d' .workflow/failure-history.tsv && rm -f .workflow/failure-history.tsv.bak
has "--rule-promote promotes after the trial" "$(bash "$RETRO" --rule-promote cand 2>&1)" "RULE PROMOTED cand"
grep -q '	cand	lint:CAND	-	active	' .workflow/rules.tsv && ok "a promoted rule is active" || bad "promote status" "$(cat .workflow/rules.tsv)"
rm .workflow/config.env; cp "$TMP/rules.keep" .workflow/rules.tsv

# Revise: a candidate rewritten to fit its intent goes back into a fresh trial; its history is kept.
printf '2026-11-09\trev\tlint:REV\treview:rev-target\tcandidate\tfirst try\n' >> .workflow/rules.tsv
printf 'RULE_TRIAL_ITEMS=1\n' > .workflow/config.env
printf '2026-11-10\twi-i\tS1\trecord-review\treview:false-alarm-rev\tflagged a log call in tests/\n' >> .workflow/failure-history.tsv
has "--rule-show lists the false alarms of the current trial" "$(bash "$RETRO" --rule-show rev 2>&1)" "2026-11-10 | wi-i | flagged a log call in tests/ | yes"
[ "$(expect_rc bash "$RETRO" --rule-revise rev "no note")" = 2 ] && ok "--rule-revise needs a --note" || bad "revise without note"
[ "$(expect_rc bash "$RETRO" --rule-revise error-log --note "x" "y")" = 2 ] && ok "--rule-revise refuses an active rule" || bad "revise active"
out="$(bash "$RETRO" --rule-revise rev --fires lint:REV2 --note "only src/, never tests/" "second try: src/ only" 2>&1)"
has "--rule-revise starts a fresh trial" "$out" "RULE REVISED rev (revision 1)"
awk -F'\t' '$2 == "rev" { print $3 "|" $4 "|" $5 "|" $6 "|" $8 }' .workflow/rules.tsv | grep -qx 'lint:REV2|review:rev-target|candidate|second try: src/ only|1' \
  && ok "--rule-revise rewrites the rule, keeps it a candidate and counts the revision" || bad "revise row" "$(cat .workflow/rules.tsv)"
grep -q 'REVISED rule rev (revision 1).*Was: first try | fires lint:REV | targets review:rev-target; 1 false alarms.*Why: only src/, never tests/' .workflow/rules-log.md \
  && ok "--rule-revise logs the old version, its false alarms and the reason" || bad "revise log" "$(cat .workflow/rules-log.md)"
r="$(section "$(bash "$RETRO" 2>&1)" RULES)"
has "a revised candidate's counters restart (no false alarms, trial 0 of 1)" "$r" "rev | 2026-11-09 | 0 | 0 / 0 | 0.00 -> - | CANDIDATE (revision 1), trial 0 of 1"
[ "$(expect_rc bash "$RETRO" --rule-promote rev)" = 2 ] && ok "--rule-promote refuses a revised rule before its fresh trial" || bad "promote right after revise"
has "--rule-show keeps the earlier false alarm, marked as an earlier trial" "$(bash "$RETRO" --rule-show rev 2>&1)" "flagged a log call in tests/ | no, an earlier trial"
has "--rule-show shows the revision log" "$(bash "$RETRO" --rule-show rev 2>&1)" "REVISED rule rev (revision 1)"
printf '%s\twi-r\tS1\tgate-lint\tlint:OTHER\tnew work after the revision\n' "$(date -d '+1 minute' '+%Y-%m-%dT%H:%M:%S' 2>/dev/null || date -v+1M '+%Y-%m-%dT%H:%M:%S')" >> .workflow/failure-history.tsv
has "a revised candidate is ready after its fresh trial" "$(section "$(bash "$RETRO" 2>&1)" RULES)" "CANDIDATE (revision 1), READY TO PROMOTE"
has "--rule-promote counts only the fresh trial" "$(bash "$RETRO" --rule-promote rev 2>&1)" "RULE PROMOTED rev"
sed -i.bak -e '/false-alarm-rev/d' -e '/wi-r/d' .workflow/failure-history.tsv && rm -f .workflow/failure-history.tsv.bak
rm .workflow/config.env; cp "$TMP/rules.keep" .workflow/rules.tsv

# ---- MEASURE and GATE CHECK ---------------------------------------------------------------------------
out="$(bash "$RETRO" 2>&1)"; m="$(section "$out" MEASURE)"
has "MEASURE shows before -> after for a decision" "$m" "build:-Wunused-variable | accepted | 2026-11-06 | 0 / 5 | 2 / 4 | 0.00 -> 0.50"
has "MEASURE shows the failure trend" "$m" "Failure lines per work item: last 5"
has "MEASURE says when no tokens are recorded" "$m" "none recorded"
printf 'date\twork_item\thead\ttokens\tnote\n2026-11-10\twi-i\t\t200000\t\n2026-11-11\twi-clean\t\t100000\t\n2026-11-02\twi-b\t\t400000\t\n' > .workflow/work-items.tsv
m="$(section "$(bash "$RETRO" 2>&1)" MEASURE)"
has "a clean work item counts in the trend" "$m" "Failure lines per work item: last 5 0.80"
has "tokens per work item are reported" "$m" "Tokens per work item (where recorded): last 2 150000, earlier 1 400000"
has "the gate check is due when never done" "$(section "$(bash "$RETRO" 2>&1)" "GATE CHECK")" "DUE: never done"
printf '# Gate checks\n\n## 2026-11-09 - verifier\nno holes\n' > .workflow/gate-audit.md
has "the gate check is not due right after one" "$(section "$(bash "$RETRO" 2>&1)" "GATE CHECK")" "Not due: last 2026-11-09, 2 work items since"

# ---- --gate --------------------------------------------------------------------------------------------
printf 'TEST_CMD="pytest -q || true"\nLINT_CMD="ruff check . | tee lint.log"\nDIFF_GUARD=false\n' > .workflow/config.env
out="$(bash "$RETRO" --gate 2>&1)"; rc=$?
[ $rc -eq 0 ] && ok "--gate runs" || bad "--gate exit $rc" "$out"
has "--gate prints the gate commands" "$out" 'TEST_CMD=pytest -q || true'
has "--gate flags a command that can pass when it fails" "$out" "SUSPECT TEST_CMD can pass when it fails"
has "--gate flags a pipe without pipefail" "$out" "SUSPECT LINT_CMD pipes into another command"
has "--gate flags DIFF_GUARD=false" "$out" "SUSPECT DIFF_GUARD=false"
has "--gate lists earlier gate checks" "$out" "## 2026-11-09 - verifier"
rm .workflow/config.env

# ---- --export and shared lessons -----------------------------------------------------------------------
[ "$(expect_rc bash "$RETRO" --export python "a lesson")" = 2 ] && ok "--export is off without LESSONS_EXPORT_DIR" || bad "export without dir"
SH="$TMP/shared"; mkdir -p "$SH"
printf 'LESSONS_EXPORT_DIR="%s"\n' "$SH" > .workflow/config.env
out="$(bash "$RETRO" --export python "[ui/] use qtbot.waitUntil, not sleeps [test:ui] (2026-11-10)" 2>&1)"
has "--export writes to the shared folder" "$out" "EXPORTED to $SH/python.md"
grep -q '^- \[ui/\] use qtbot.waitUntil, not sleeps \[test:ui\] (2026-11-10) (from repo dir, ' "$SH/python.md" && ok "--export names the source repo" || bad "export line" "$(cat "$SH/python.md")"
has "--export does not duplicate" "$(bash "$RETRO" --export python "[ui/] use qtbot.waitUntil, not sleeps [test:ui] (2026-11-10)" 2>&1)" "already in"
has "shared lessons not in this repo are offered" "$(bash "$RETRO" 2>&1)" "## SHARED LESSONS"
printf '# Repo lessons\n- [ui/] use qtbot.waitUntil, not sleeps [test:ui] (2026-11-10)\n' > .workflow/lessons.md
hasnt "a shared lesson already adopted is not offered" "$(bash "$RETRO" 2>&1)" "## SHARED LESSONS"
rm .workflow/config.env
mkdir -p .cursor && printf 'Never use sleeps\n' > .cursor/BUGBOT.md
has "Bugbot rule files are listed" "$(section "$(bash "$RETRO" 2>&1)" BUGBOT)" ".cursor/BUGBOT.md"
rm -rf .cursor

# ---- --replay ------------------------------------------------------------------------------------------
mkdir -p src rules
printf 'import time\ntime.sleep(1)\n' > src/ui.py; git add src && git commit -q -m "bad"; BADSHA="$(git rev-parse HEAD)"
printf 'import time\n' > src/ui.py; git commit -q -am "fixed"; GOODSHA="$(git rev-parse HEAD)"
printf '2026-11-20\twi-r\tS1\trecord-review\treview:sleep-in-ui\tsleep in ui\t%s\n' "$BADSHA" >> .workflow/failure-history.tsv
printf '2026-11-20\twi-r\t%s\t\t\n' "$GOODSHA" >> .workflow/work-items.tsv
# Decoys: look-alike code the rule must pass (a comment that mentions sleep, a helper named sleep_until).
mkdir -p decoys && printf '# no time.sleep here\ndef sleep_until(cond):\n    pass\n' > decoys/ok.py
DECOY='! grep -rqE "^[^#]*time\.sleep\(" decoys'
out="$(bash "$RETRO" --replay --key review:sleep-in-ui --decoy "$DECOY" -- '! grep -rq "time.sleep" src' 2>&1)"; rc=$?
[ $rc -eq 1 ] && has "--replay: one old failure is too few for KEEP" "$out" "WEAK - too few old failures" || bad "replay too few exit $rc" "$out"
printf 'import time\ntime.sleep(2)\n' > src/ui.py; git commit -q -am "bad again"; BAD2="$(git rev-parse HEAD)"
printf 'import time\n' > src/ui.py; git commit -q -am "fixed again"; GOODSHA="$(git rev-parse HEAD)"
printf '2026-11-21\twi-s\tS1\trecord-review\treview:sleep-in-ui\tsleep in ui\t%s\n' "$BAD2" >> .workflow/failure-history.tsv
printf '2026-11-21\twi-s\t%s\t\t\n' "$GOODSHA" >> .workflow/work-items.tsv
out="$(bash "$RETRO" --replay --key review:sleep-in-ui -- '! grep -rq "time.sleep" src' 2>&1)"; rc=$?
[ $rc -eq 1 ] && has "--replay without a decoy is not a KEEP" "$out" "WEAK - no decoys" || bad "replay no decoy exit $rc" "$out"
out="$(bash "$RETRO" --replay --key review:sleep-in-ui --decoy "$DECOY" -- '! grep -rq "time.sleep" src' 2>&1)"; rc=$?
[ $rc -eq 0 ] && ok "--replay KEEPs a rule that flags the old failures and passes merged code and decoys" || bad "replay keep exit $rc" "$out"
has "--replay runs the decoy" "$out" "PASSED   decoy"
out="$(bash "$RETRO" --replay --key review:sleep-in-ui --decoy '! grep -rq "sleep" decoys' -- '! grep -rq "time.sleep" src' 2>&1)"; rc=$?
[ $rc -eq 1 ] && has "--replay: a rule that flags a decoy is WEAK" "$out" "WEAK - it flags look-alike code" || bad "replay decoy alarm exit $rc" "$out"
has "--replay flags the old snapshot" "$out" "FLAGGED  old failure  ${BADSHA:0:12}"
has "--replay passes the merged head" "$out" "PASSED   merged code  ${GOODSHA:0:12}  wi-s head"
out="$(bash "$RETRO" --replay --key review:sleep-in-ui -- 'true' 2>&1)"; rc=$?
[ $rc -eq 1 ] && printf '%s' "$out" | grep -q 'REPLAY: REFUSE - the rule flags none' && ok "--replay refuses a rule that flags nothing" || bad "replay none exit $rc" "$out"
out="$(bash "$RETRO" --replay --key review:sleep-in-ui --decoy "$DECOY" -- '! grep -rq "import time" src' 2>&1)"; rc=$?
[ $rc -eq 1 ] && printf '%s' "$out" | grep -q 'REPLAY: WEAK - today.s code already has hits' && ok "--replay: hits in today's code are WEAK, not a refusal" || bad "replay head exit $rc" "$out"
out="$(bash "$RETRO" --replay --key review:sleep-in-ui --decoy "$DECOY" --new-only -- '! grep -rq "import time" src' 2>&1)"; rc=$?
[ $rc -eq 1 ] && ok "--new-only still needs merged code to pass (older heads with hits)" || bad "replay new-only exit $rc" "$out"
out="$(bash "$RETRO" --replay --key review:sleep-in-ui --items 1 --min-flagged 1 --decoy "$DECOY" --new-only -- '! grep -rq "import time" src' 2>&1)"; rc=$?
[ $rc -eq 1 ] && has "--new-only with no merged code passing is not a KEEP (nothing shows it passes good code)" "$out" "WEAK - no merged code passed" || bad "replay new-only vacuous exit $rc" "$out"
out="$(bash "$RETRO" --replay --key review:sleep-in-ui --items 1 --min-flagged 1 --decoy true --decoy "$DECOY" -- '! grep -rq "time.sleep" src' 2>&1)"
has "--replay ignores a decoy that runs no check" "$out" "IGNORED  decoy        true"
has "--replay counts only real decoys" "$out" "Decoys passed: 1 of 1"
printf 'time.sleep\n' > rules/banned.txt
out="$(bash "$RETRO" --replay --key review:sleep-in-ui -- 'test -f rules/banned.txt && ! grep -rqf rules/banned.txt src' 2>&1)"; rc=$?
[ $rc -eq 1 ] && ok "--replay without --with misses (the rule file is not in old snapshots)" || bad "replay without --with exit $rc" "$out"
out="$(bash "$RETRO" --replay --key review:sleep-in-ui --decoy "$DECOY" --with rules/banned.txt -- 'test -f rules/banned.txt && ! grep -rqf rules/banned.txt src' 2>&1)"; rc=$?
[ $rc -eq 0 ] && ok "--replay --with copies the rule into each snapshot" || bad "replay --with exit $rc" "$out"
out="$(bash "$RETRO" --replay --key review:sleep-in-ui --expect 'BANNED' -- '! grep -rq "time.sleep" src' 2>&1)"; rc=$?
[ $rc -eq 1 ] && has "--expect: a failure without the expected text is not a hit" "$out" "MISSED" || bad "replay --expect exit $rc" "$out"
[ "$(expect_rc bash "$RETRO" --replay --key review:nothing -- true)" = 2 ] && ok "--replay with nothing to replay exits 2" || bad "replay nothing"
[ -z "$(git worktree list | sed 1d)" ] && ok "--replay removes its worktrees" || bad "worktrees left" "$(git worktree list)"

# ---- --prune-snaps -------------------------------------------------------------------------------------
git update-ref refs/wf/snap/wi-a/$BADSHA $BADSHA; git update-ref refs/wf/snap/wi-r/$BADSHA $BADSHA; git update-ref refs/wf/head/wi-r $GOODSHA
out="$(bash "$RETRO" --prune-snaps --keep 2 2>&1)"
has "--prune-snaps reports what it removed" "$out" "PRUNED 1 snapshot refs"
git rev-parse -q --verify refs/wf/snap/wi-a/$BADSHA >/dev/null && bad "old snapshot ref kept" || ok "--prune-snaps drops refs of older work items"
git rev-parse -q --verify refs/wf/snap/wi-r/$BADSHA >/dev/null && git rev-parse -q --verify refs/wf/head/wi-r >/dev/null && ok "--prune-snaps keeps the recent work items' refs" || bad "recent refs dropped"
[ "$(expect_rc bash "$RETRO" --prune-snaps --keep lots)" = 2 ] && ok "--prune-snaps refuses a bad --keep" || bad "prune bad keep"

# Same-day decisions: timestamps order a decision and a later failure on the same day.
printf '2026-11-20T15:00:00\twi-j\tS1\tgate-types\ttypes:same-day\tx\n2026-11-21T09:00:00\twi-k\tS1\tgate-types\ttypes:same-day\tx\n' >> .workflow/failure-history.tsv
printf '2026-11-21T08:00:00\ttypes:same-day\taccepted\t1\tfix\n' >> .workflow/retro-decisions.tsv
printf '2026-11-21T10:00:00\twi-k\tS2\tgate-types\ttypes:same-day\tx\n' >> .workflow/failure-history.tsv
out="$(bash "$RETRO" 2>&1)"
has "a failure later on the day of an accepted decision is REGRESSED" "$(section "$out" OFFENDERS)" "| types:same-day | types | 2 | 3 | 2026-11-21 | 0 | REGRESSED (accepted 2026-11-21, 2 hits since)"
grep -qx '\*.tsv merge=union text eol=lf' .workflow/.gitattributes && ok "--decide sets up the union merge" || bad "no .gitattributes from --decide"
grep -qE '	ci:windows-build	accepted' .workflow/retro-decisions.tsv && tail -n 2 .workflow/retro-decisions.tsv | head -n 1 | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T' && ok "--decide writes a timestamp" || bad "decide timestamp" "$(cat .workflow/retro-decisions.tsv)"

# Agent observations (wf.sh observe): listed apart, never counted as measured failures.
printf '2026-11-22T10:00:00\twi-m\tS1\tobserve-plan\tplan:slice-too-big-for-ui\tsplit the screen work twice\n' >> .workflow/failure-history.tsv
printf '2026-11-23T10:00:00\twi-n\tPR\tobserve-plan\tplan:slice-too-big-for-ui\tUI slices needed 3 fix rounds each\n' >> .workflow/failure-history.tsv
printf '2026-11-23T11:00:00\twi-n\tS1\tobserve-tooling\ttooling:qt-event-loop-wait\tonce only\n' >> .workflow/failure-history.tsv
printf '2026-11-23T12:00:00\twi-n\tS2\tobserve-test\ttest:tests/ui/test_x.py::test_btn\tflaky again\n2026-11-24T12:00:00\twi-o\tS1\tobserve-test\ttest:tests/ui/test_x.py::test_btn\tflaky again\n' >> .workflow/failure-history.tsv
printf '2026-11-24T13:00:00\twi-o\tS1\tpremise\tpremise:false\tthe port is free - lsof on the port - false\n' >> .workflow/failure-history.tsv
out="$(bash "$RETRO" --item wi-n 2>&1)"
has "observations are counted apart in the header" "$out" "(+5 agent observations)"
has "a false premise is listed under PREMISES" "$(section "$out" PREMISES)" "2026-11-24 | wi-o | S1 | the port is free - lsof on the port - false"
hasnt "a false premise is not an offender" "$(section "$out" OFFENDERS)" "premise:false"
obs="$(section "$out" OBSERVED)"
has "an observation in two work items is listed, area plan" "$obs" "| plan:slice-too-big-for-ui | plan | 2 | 2 | 0 |"
has "an observation that matches a measured key shows its measured work items" "$obs" "| test:tests/ui/test_x.py::test_btn | ui | 2 | 2 | 2 |"
hasnt "a one-off observation is not listed" "$obs" "qt-event-loop-wait"
hasnt "observations are not offenders" "$(section "$out" OFFENDERS)" "slice-too-big"
has "the work item view marks observations" "$(section "$out" "THIS WORK ITEM")" "plan:slice-too-big-for-ui | plan (observed) | 1 | 2"

# (wi-o above has only an observation: it counts as a work item since the rules were added, never as a hit.)
# End to end: real ast-grep and ruff output -> wf.sh keys -> history -> the rule ledger sees the rule fire.
WFSH="$(dirname "$RETRO")/../../wf-build/scripts/wf.sh"
cat > "$TMP/gate.log" <<'LOG'
error[no-swallowed-alarm-error]: Do not swallow exceptions in alarm code: a lost alarm is a hazard.
  ┌─ src/alarms/a.py:1:1
  │
1 │ ╭ try:
src/ui/w.py:3:1: TID251 `time.sleep` is banned: use qtbot.waitUntil
LOG
keys="$(bash "$WFSH" keys "$TMP/gate.log" lint | cut -f1 | tr '\n' ' ')"
[ "$keys" = "lint:no-swallowed-alarm-error lint:TID251:time.sleep " ] && ok "wf.sh keys reads ast-grep and ruff TID251 lines" || bad "e2e keys" "$keys"
for wi in wi-e2e-1 wi-e2e-2 wi-e2e-3; do
  for k in $keys; do printf '2026-11-25T10:00:00\t%s\tS1\tgate-lint\t%s\tx\n' "$wi" "$k" >> .workflow/failure-history.tsv; done
done
printf '2026-11-24\tno-swallow\tlint:no-swallowed-alarm-error\t-\tactive\tlog and re-raise\n2026-11-24\tban-sleep-e2e\tlint:TID251\t-\tactive\tno sleeps\n' >> .workflow/rules.tsv
r="$(section "$(bash "$RETRO" 2>&1)" RULES)"
has "an ast-grep rule's hits reach the ledger (COSTLY when agents trip on it every time)" "$r" "no-swallow | 2026-11-24 | 4 | 3 / 3 | - -> - | COSTLY"
has "a TID251 sub-key counts for a lint:TID251 rule" "$r" "ban-sleep-e2e | 2026-11-24 | 4 | 3 / 3 |"

n0="$(wc -l < .workflow/rules.tsv)"
bash "$RETRO" --rule-edit no-swallow 'keep logs in C:\temp\new dir' > /dev/null 2>&1
[ "$(wc -l < .workflow/rules.tsv)" = "$n0" ] && grep -qF 'keep logs in C:\temp\new dir' .workflow/rules.tsv && ok "a backslash in a rule summary is kept as written (no tab or newline)" || bad "backslash in --rule-edit" "$(cat .workflow/rules.tsv)"
# Master switch: SELF_AUDIT=false turns every mode off and writes nothing.
cp .workflow/retro-decisions.tsv "$TMP/dec.before"
printf 'SELF_AUDIT=false\n' >> .workflow/config.env
out="$(bash "$RETRO" 2>&1)"; rc=$?
[ $rc -eq 0 ] && has "SELF_AUDIT=false: the report says the audit is off" "$out" "OFF: SELF_AUDIT=false" || bad "SELF_AUDIT=false exit $rc" "$out"
hasnt "SELF_AUDIT=false: no offenders are listed" "$out" "## OFFENDERS"
bash "$RETRO" --decide lint:off rejected "should not land" > /dev/null 2>&1
cmp -s .workflow/retro-decisions.tsv "$TMP/dec.before" && ok "SELF_AUDIT=false: --decide writes nothing" || bad "--decide wrote with SELF_AUDIT=false"
[ "$(bash "$RETRO" --replay --key k -- true >/dev/null 2>&1; echo $?)" = 2 ] && ok "SELF_AUDIT=false: --replay exits 2 (OFF is never a KEEP)" || bad "--replay exit when off"
has "SELF_AUDIT=false: --help still prints the usage" "$(bash "$RETRO" --help 2>&1)" "Usage:"
has "SELF_AUDIT=false is read from the <repo dir> given" "$(cd "$TMP" && bash "$RETRO" "$R" 2>&1)" "OFF: SELF_AUDIT=false"
sed -i.bak '/^SELF_AUDIT=false$/d' .workflow/config.env && rm -f .workflow/config.env.bak
printf 'export SELF_AUDIT=False\r\n' >> .workflow/config.env
has "export SELF_AUDIT=False with a Windows line ending is off too" "$(bash "$RETRO" 2>&1)" "OFF: SELF_AUDIT=false"
sed -i.bak '/SELF_AUDIT=False/d' .workflow/config.env && rm -f .workflow/config.env.bak
has "SELF_AUDIT back on: the report runs again" "$(bash "$RETRO" 2>&1)" "## OFFENDERS"

# EXAMPLES: offenders that fit a shipped example rule (wf-rule/examples/index.tsv) are matched to it.
{
  printf '2026-11-09\twi-h\tS1\tgate-lint\tlint:BLE001\tsrc/alarm.py:9:12: BLE001 Do not catch blind exception\n'
  printf '2026-11-10\twi-i\tS1\tgate-lint\tlint:BLE001\tsrc/alarm.py:20:12: BLE001 Do not catch blind exception\n'
  printf '2026-11-09\twi-h\tS1\tgate-tests\ttest:tests/test_pump.py::test_flow\tFAILED TimeoutError: timed out waiting for flow\n'
  printf '2026-11-10\twi-i\tS1\tgate-tests\ttest:tests/test_pump.py::test_flow\tFAILED TimeoutError: timed out waiting for flow\n'
} >> .workflow/failure-history.tsv
out="$(bash "$RETRO" 2>&1)"
ex="$(section "$out" EXAMPLES)"
has "a blind-except lint offender is matched to the Ruff example" "$ex" "python/ruff-bug-rules"
has "a timing-out test is matched to the no-sleep example" "$ex" "python/no-sleep-in-tests"
has "a compiler-warning offender is matched to the warning-flags example" "$ex" "cpp/warning-flags"
hasnt "examples that fit no offender are not listed" "$ex" "cpp/sanitizers"

# EXAMPLES end to end: real tool output -> wf.sh keys -> history -> EXAMPLES.
WF="$(cd "$(dirname "$RETRO")/../../wf-build/scripts" && pwd)/wf.sh"
if [ -f "$WF" ]; then
  printf 'BLE001 Do not catch blind exception: `Exception`\n --> src/alarm.py:9:12\n' > ruff-full.log
  printf 'error[py-no-sleep-in-tests]: Do not sleep in a test: a fixed wait is slow\n  ┌─ tests/test_pump.py:8:5\n' > astgrep.log
  for it in wi-x wi-y; do
    for f in ruff-full astgrep; do
      bash "$WF" keys "$f.log" lint | while IFS="$T" read -r k exl; do
        printf '2026-11-30T10:00:00\t%s\tS1\tgate-lint\t%s\t%s\n' "$it" "$k" "$exl" >> .workflow/failure-history.tsv
      done
    done
  done
  rm -f ruff-full.log astgrep.log
  ex="$(section "$(bash "$RETRO" 2>&1)" EXAMPLES)"
  printf '%s\n' "$ex" | grep -q "python/ruff-bug-rules" && grep -q "wi-x${T}S1${T}gate-lint${T}lint:BLE001" .workflow/failure-history.tsv \
    && ok "real Ruff full-format output is keyed by rule code and reaches EXAMPLES" || bad "ruff end to end" "$ex"
  printf '%s\n' "$ex" | grep -q "python/no-sleep-in-tests" && grep -q 'lint:py-no-sleep-in-tests' .workflow/failure-history.tsv \
    && ok "real ast-grep output is keyed by rule id and reaches EXAMPLES" || bad "ast-grep end to end" "$ex"
else bad "cannot find wf.sh next to wf-retro"; fi

# Not a repo.
[ "$(expect_rc bash "$RETRO" "$TMP")" = 2 ] && ok "refuses outside a git repository" || bad "outside repo"

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
