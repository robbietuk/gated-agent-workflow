#!/usr/bin/env bash
# test-diff-guard.sh - self-test for diff-guard.sh. Builds a throwaway repo, adds lines, checks findings.
# Usage: bash plugin/hooks/test-diff-guard.sh   (needs bash, git)

set -u
GUARD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/diff-guard.sh"
[ -f "$GUARD" ] || { echo "cannot find $GUARD"; exit 2; }

TMP_BASE="$(mktemp -d 2>/dev/null || mktemp -d -t diffguard)"
trap 'rm -rf "$TMP_BASE"' EXIT
TMP="$TMP_BASE/repo dir"
mkdir -p "$TMP" && cd "$TMP" || exit 2

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); echo "PASS  $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }

git init -q .
git config user.email "test@example.invalid"
git config user.name "diff-guard test"
git config commit.gpgsign false
mkdir -p src tests .github/workflows .workflow/demo
printf 'def dose(x):\n    return x\n' > src/dose.py
printf 'def test_dose():\n    assert True\n' > tests/test_dose.py
printf 'jobs:\n  t:\n    steps:\n      - run: pytest\n' > .github/workflows/ci.yml
printf '[project]\nname = "demo"\n' > pyproject.toml
printf "Checks: 'bugprone-*'\n" > .clang-tidy
git add -A && git commit -qm base
BASE="$(git rev-parse HEAD)"

run() { OUT="$(bash "$GUARD" "$TMP" "$BASE" "${1:-}" 2>&1)"; RC=$?; }
reset() { git checkout -q -- . && git clean -qfd -e .workflow; }

expect_clean() { # $1 name
  run "${2:-}"
  if [ "$RC" -eq 0 ] && [ -z "$OUT" ]; then ok "$1"; else bad "$1" "rc=$RC out=$OUT"; fi
}
expect_hit() { # $1 name, $2 category, $3 path fragment
  run "${4:-}"
  if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q "^$2 .*$3"; then ok "$1"; else bad "$1" "rc=$RC out=$OUT"; fi
}

# 1. Ordinary change: clean.
printf 'def dose(x):\n    if x < 0:\n        raise ValueError(x)\n    return x\n' > src/dose.py
expect_clean "ordinary code change passes"
reset

# 2. Suppressions, unstaged.
printf 'import os  # noqa: F401\n' >> src/dose.py
expect_hit "noqa is a suppression" suppression "src/dose.py:3"
reset
printf 'int x = f(); // NOLINT(bugprone-unused-return-value)\n' > src/a.cpp
expect_hit "NOLINT in a new untracked file" suppression "src/a.cpp:1"
reset
printf '#pragma warning disable CA1031\n' > src/B.cs
expect_hit "C# pragma warning disable" suppression "src/B.cs"
reset

# 3. Skipped and focused tests, committed.
printf 'import pytest\n@pytest.mark.skip(reason="flaky")\ndef test_dose():\n    assert True\n' > tests/test_dose.py
git add -A && git commit -qm skip
expect_hit "committed pytest skip" skipped-test "tests/test_dose.py:2"
git reset -q --hard "$BASE"
printf 'TEST(Dose, DISABLED_Limit) {}\n' > tests/dose_test.cpp
expect_hit "gtest DISABLED_ prefix" skipped-test "dose_test.cpp"
reset
printf 'it.only("limits", () => {});\n' > tests/dose.test.ts
expect_hit "focused it.only" skipped-test "dose.test.ts"
reset
printf 'var rest = items.Skip(2);\nmodel.fit(x)\n' > src/Linq.cs
expect_clean "LINQ Skip and model.fit are not test skips"
reset

# 4. Weakened CI.
printf '      - run: pytest || true\n' >> .github/workflows/ci.yml
expect_hit "|| true in a workflow" weakened-ci ".github/workflows/ci.yml:5"
reset
printf '        continue-on-error: true\n' >> .github/workflows/ci.yml
expect_hit "continue-on-error" weakened-ci "ci.yml"
reset
printf 'rm -f out.txt || true\n' > tools.sh
expect_clean "|| true in an ordinary shell script passes"
reset

# 5. Loosened lint config.
printf '[tool.ruff.lint]\nignore = ["E501"]\n' >> pyproject.toml
expect_hit "ruff ignore in pyproject" loosened-lint "pyproject.toml"
reset
printf '[project.optional-dependencies]\ntest = ["pytest"]\n' >> pyproject.toml
expect_clean "ordinary pyproject edit passes"
reset
printf "Checks: 'bugprone-*,-bugprone-easily-swappable-parameters'\n" > .clang-tidy
expect_hit "check removed in .clang-tidy" loosened-lint ".clang-tidy"
reset

# 6. Docs and .workflow are not scanned.
printf 'Never add # noqa or pytest.mark.skip.\n' > README.md
printf 'x # noqa\n' > .workflow/demo/notes.py
expect_clean "docs and .workflow are ignored"
reset
rm -f .workflow/demo/notes.py

# 7. Allow-list: needs a decision; matches path and text.
printf 'import os  # noqa: F401\n' >> src/dose.py
ALLOW_FILE="$TMP/.workflow/demo/allowed-suppressions.txt"
printf 'src/dose.py|# noqa: F401|\n' > "$ALLOW_FILE"
expect_hit "allow line without a decision is ignored" suppression "src/dose.py" "$ALLOW_FILE"
printf 'src/dose.py|# noqa: F401|decisions.md D3: user agreed, re-export\n' > "$ALLOW_FILE"
expect_clean "allow line with a decision passes" "$ALLOW_FILE"
printf 'src/other.py|# noqa: F401|decisions.md D3\n' > "$ALLOW_FILE"
expect_hit "allow line for another path does not match" suppression "src/dose.py" "$ALLOW_FILE"
reset

# 8. Exclusions and project rule.
mkdir -p vendor && printf 'x = 1  # noqa\n' > vendor/lib.py
DIFF_GUARD_EXCLUDE="vendor/*" run
if [ "$RC" -eq 0 ]; then ok "DIFF_GUARD_EXCLUDE skips vendored code"; else bad "DIFF_GUARD_EXCLUDE skips vendored code" "$OUT"; fi
reset
printf 'time.sleep(5)\n' >> src/dose.py
DIFF_GUARD_EXTRA='time\.sleep\(' run
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q '^project-rule src/dose.py'; then ok "DIFF_GUARD_EXTRA adds a project rule"; else bad "DIFF_GUARD_EXTRA adds a project rule" "$OUT"; fi
reset

# 8b. Removing a rule is always shown: a retired rule in rules.tsv, a deleted lesson.
printf 'added\tid\tfires\ttargets\tstatus\tsummary\n2026-11-01\tno-sleep\tlint:TID251\t-\tactive\tno sleeps\n' > .workflow/rules.tsv
printf '# Repo lessons\n- [ui/] use qtbot.waitUntil [test:ui] (2026-11-01)\n- [src/] log alarm ids [review:x] (2026-11-02)\n' > .workflow/lessons.md
git add -A .workflow && git commit -qm "rules and lessons"
B2="$(git rev-parse HEAD)"
OUT="$(bash "$GUARD" "$TMP" "$B2" 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && ok "rules.tsv and lessons.md unchanged: clean" || bad "rules unchanged" "rc=$RC out=$OUT"
sed -i.bak 's/\tactive\t/\tretired:2026-12-12:Robert\t/' .workflow/rules.tsv && rm -f .workflow/rules.tsv.bak
OUT="$(bash "$GUARD" "$TMP" "$B2" 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q '^project-rule .workflow/rules.tsv:2: rule retired: .*no-sleep' && ok "a retired rule is a project-rule finding" || bad "retired rule" "rc=$RC out=$OUT"
git checkout -q -- .workflow/rules.tsv
sed -i.bak '/log alarm ids/d' .workflow/lessons.md && rm -f .workflow/lessons.md.bak
OUT="$(bash "$GUARD" "$TMP" "$B2" 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q '^project-rule .workflow/lessons.md:3: lesson deleted: - \[src/\] log alarm ids' && ok "a deleted lesson is a project-rule finding" || bad "deleted lesson" "rc=$RC out=$OUT"
printf '.workflow/lessons.md|log alarm ids|decisions.md D9: user agreed, a type now enforces it\n' > "$TMP/allow.txt"
OUT="$(bash "$GUARD" "$TMP" "$B2" "$TMP/allow.txt" 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && ok "an agreed lesson removal can be allowed" || bad "allowed removal" "rc=$RC out=$OUT"
git checkout -q -- .workflow/lessons.md; rm -f "$TMP/allow.txt"
printf -- '- [x/] another lesson [k] (2026-12-12)\n' >> .workflow/lessons.md
OUT="$(bash "$GUARD" "$TMP" "$B2" 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && ok "adding a lesson is clean" || bad "added lesson" "rc=$RC out=$OUT"
git checkout -q -- .workflow/lessons.md
sed -i.bak '/no-sleep/d' .workflow/rules.tsv && rm -f .workflow/rules.tsv.bak
OUT="$(bash "$GUARD" "$TMP" "$B2" 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q 'rule deleted: .*no-sleep' && ok "a rule row deleted outright is a project-rule finding" || bad "deleted rule row" "rc=$RC out=$OUT"
git checkout -q -- .workflow/rules.tsv
sed -i.bak 's/\tactive\t/\tmerged:other\t/' .workflow/rules.tsv && rm -f .workflow/rules.tsv.bak
OUT="$(bash "$GUARD" "$TMP" "$B2" 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q 'rule merged away: .*no-sleep' && ok "a rule merged into another is a project-rule finding" || bad "merged rule" "rc=$RC out=$OUT"
git checkout -q -- .workflow/rules.tsv
sed -i.bak 's/\tno sleeps$/\tno sleeps, reworded/' .workflow/rules.tsv && rm -f .workflow/rules.tsv.bak
OUT="$(bash "$GUARD" "$TMP" "$B2" 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && ok "rewording a rule is clean" || bad "reworded rule" "rc=$RC out=$OUT"
git checkout -q -- .workflow/rules.tsv
printf -- '-- a lesson that starts with two dashes\n' >> .workflow/lessons.md; git commit -qam "dash lesson"; B3="$(git rev-parse HEAD)"
sed -i.bak '/two dashes/d' .workflow/lessons.md && rm -f .workflow/lessons.md.bak
OUT="$(bash "$GUARD" "$TMP" "$B3" 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q 'lesson deleted: -- a lesson' && ok "a deleted lesson that starts with -- is still seen" || bad "dash lesson" "rc=$RC out=$OUT"
git checkout -q -- .workflow/lessons.md

# 9. Errors.
OUT="$(bash "$GUARD" "$TMP" deadbeef 2>&1)"; RC=$?
[ "$RC" -eq 2 ] && ok "unknown base exits 2" || bad "unknown base exits 2" "rc=$RC"

echo
echo "diff-guard self-test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
