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
has "counts lines and work items" "$out" "History: 18 failure lines, 7 work items"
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

# Same-day decisions: timestamps order a decision and a later failure on the same day.
printf '2026-11-20T15:00:00\twi-j\tS1\tgate-types\ttypes:same-day\tx\n2026-11-21T09:00:00\twi-k\tS1\tgate-types\ttypes:same-day\tx\n' >> .workflow/failure-history.tsv
printf '2026-11-21T08:00:00\ttypes:same-day\taccepted\t1\tfix\n' >> .workflow/retro-decisions.tsv
printf '2026-11-21T10:00:00\twi-k\tS2\tgate-types\ttypes:same-day\tx\n' >> .workflow/failure-history.tsv
out="$(bash "$RETRO" 2>&1)"
has "a failure later on the day of an accepted decision is REGRESSED" "$(section "$out" OFFENDERS)" "| types:same-day | types | 2 | 3 | 2026-11-21 | 0 | REGRESSED (accepted 2026-11-21, 2 hits since)"
grep -qx '\*.tsv merge=union' .workflow/.gitattributes && ok "--decide sets up the union merge" || bad "no .gitattributes from --decide"
grep -qE '	ci:windows-build	accepted' .workflow/retro-decisions.tsv && tail -n 2 .workflow/retro-decisions.tsv | head -n 1 | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T' && ok "--decide writes a timestamp" || bad "decide timestamp" "$(cat .workflow/retro-decisions.tsv)"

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
