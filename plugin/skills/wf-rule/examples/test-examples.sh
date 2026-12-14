#!/usr/bin/env bash
# test-examples.sh - prove every example rule: each bad example is flagged and each good example passes.
#
# Usage: bash test-examples.sh            skip an example whose tool is not installed (says so)
#        EXAMPLES_STRICT=1 bash ...       a missing tool is a failure (CI installs them all)
# Works on a copy in a temp dir, so it never writes into the kit.
# Tools: ruff, pyrefly, pylint, semgrep, lint-imports (import-linter), pytest + hypothesis + pytest-socket + pytest-cov,
#        diff-cover, ast-grep, clang-tidy, g++ (or c++).
set -u
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STRICT="${EXAMPLES_STRICT:-0}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# Work on a copy, so caches (__pycache__, .hypothesis, .ruff_cache) never land in the kit.
cp -R "$SRC" "$TMP/examples"; HERE="$TMP/examples"
export PYTHONDONTWRITEBYTECODE=1
pass=0; fail=0; skip=0

have() { # have <tool>... : all installed, else skip (or fail when strict)
  local t; for t in "$@"; do
    if ! command -v "$t" > /dev/null 2>&1; then
      if [ "$STRICT" = 1 ]; then echo "FAIL  $NAME: $t is not installed"; fail=$((fail + 1))
      else echo "SKIP  $NAME: $t is not installed"; skip=$((skip + 1)); fi
      return 1
    fi
  done
}
pyhave() { # pyhave <module>... : importable by python3
  local m; for m in "$@"; do
    if ! python3 -c "import $m" > /dev/null 2>&1; then
      if [ "$STRICT" = 1 ]; then echo "FAIL  $NAME: python module $m is not installed"; fail=$((fail + 1))
      else echo "SKIP  $NAME: python module $m is not installed"; skip=$((skip + 1)); fi
      return 1
    fi
  done
}
# expect fail|pass <what> <grep pattern or ""> -- <command...> : runs the command in the example folder
expect() {
  local want="$1" what="$2" pat="$3"; shift 4
  local out rc
  out="$(cd "$HERE/$NAME" && "$@" 2>&1)"; rc=$?
  local ok=1
  if [ "$want" = fail ]; then [ $rc -ne 0 ] || ok=0; else [ $rc -eq 0 ] || ok=0; fi
  if [ $ok = 1 ] && [ -n "$pat" ] && ! printf '%s\n' "$out" | grep -Eq -- "$pat"; then ok=0; fi
  if [ $ok = 1 ]; then echo "ok    $NAME: $what"; pass=$((pass + 1))
  else echo "FAIL  $NAME: $what (exit $rc, wanted $want${pat:+, output matching /$pat/})"; printf '%s\n' "$out" | tail -n 15 | sed 's/^/      /'; fail=$((fail + 1)); fi
}
PYT=(python3 -m pytest -q -p no:cacheprovider)

NAME=python/ruff-bug-rules
if have ruff; then
  expect fail "bad.py flagged" 'B006.*|BLE001' -- ruff check --no-cache --config ruff.toml --output-format concise bad.py
  expect fail "bad.py flags every family shown" 'S307' -- ruff check --no-cache --config ruff.toml --output-format concise bad.py
  expect pass "good.py passes" '' -- ruff check --no-cache --config ruff.toml good.py
fi

NAME=python/banned-apis
if have ruff; then
  expect fail "bad.py flagged with the ban's own message" 'TID251 `time.sleep` is banned: Do not sleep' -- ruff check --no-cache --config ruff.toml --output-format concise bad.py
  expect pass "good.py passes" '' -- ruff check --no-cache --config ruff.toml good.py
fi

NAME=python/import-boundaries
if have lint-imports; then
  expect fail "bad/ breaks the UI contract" 'BROKEN' -- bash -c 'cd bad && PYTHONPATH=. lint-imports ../.importlinter --no-cache'
  expect pass "good/ keeps both contracts" '2 kept, 0 broken' -- bash -c 'cd good && PYTHONPATH=. lint-imports ../.importlinter --no-cache'
fi

NAME=python/pyrefly-strict-new-code
if have pyrefly; then
  expect fail "new/bad.py fails the strict settings" 'explicit-any' -- pyrefly check new/bad.py
  expect pass "new/good.py and legacy/old.py pass" '' -- pyrefly check new/good.py legacy/old.py
fi

NAME=python/pytest-strict
if pyhave pytest; then
  expect fail "a warning and a strict xpass fail the run" '2 failed' -- "${PYT[@]}" -c pytest.ini test_bad.py
  expect fail "a misspelt marker fails collection" "'slwo' not found" -- "${PYT[@]}" -c pytest.ini test_bad_marker.py
  expect pass "test_good.py passes" '' -- "${PYT[@]}" -c pytest.ini test_good.py
fi

NAME=python/no-network-in-unit-tests
if pyhave pytest pytest_socket; then
  expect fail "a real connection is blocked" 'SocketBlockedError' -- "${PYT[@]}" -c pytest.ini test_bad.py
  expect pass "the injected fake passes" '' -- "${PYT[@]}" -c pytest.ini test_good.py
fi

NAME=python/property-tests
if pyhave pytest hypothesis; then
  expect fail "Hypothesis finds the lost sign" 'test_round_trip' -- env LIMITS_MODULE=limits_bad "${PYT[@]}" -p no:randomly test_limits.py
  expect pass "the fixed parser passes" '' -- env LIMITS_MODULE=limits_good "${PYT[@]}" test_limits.py
fi

NAME=python/diff-coverage
if pyhave pytest pytest_cov && have diff-cover git; then
  R="$TMP/cov"; mkdir -p "$R/tests"
  git -C "$R" init -q -b main && git -C "$R" config user.email t@example.invalid && git -C "$R" config user.name t
  printf 'def limit_ok(v: float) -> bool:\n    return 0 <= v <= 300\n' > "$R/alarms.py"
  printf 'from alarms import limit_ok\n\n\ndef test_ok() -> None:\n    assert limit_ok(90)\n' > "$R/tests/test_alarms.py"
  printf '[run]\nsource = .\nomit = tests/*\n' > "$R/.coveragerc"
  git -C "$R" add -A && git -C "$R" commit -qm base && git -C "$R" checkout -qb work
  printf 'def limit_ok(v: float) -> bool:\n    return 0 <= v <= 300\n\n\ndef clamp(v: float) -> float:\n    if v < 0:\n        return 0.0\n    return min(v, 300.0)\n' > "$R/alarms.py"
  git -C "$R" commit -qam "add clamp, untested"
  expect fail "an untested new function fails the floor" 'Missing lines|Failure' -- bash -c 'cd "$1" && PYTHONPATH=. bash "$2" main 100' _ "$R" "$HERE/python/diff-coverage/ci-step.sh"
  printf '\n\ndef test_clamp() -> None:\n    from alarms import clamp\n    assert clamp(-1) == 0.0\n    assert clamp(500) == 300.0\n' >> "$R/tests/test_alarms.py"
  git -C "$R" commit -qam "test clamp"
  expect pass "the same change with its test passes" '' -- bash -c 'cd "$1" && PYTHONPATH=. bash "$2" main 100' _ "$R" "$HERE/python/diff-coverage/ci-step.sh"
fi

NAME=ast-grep
if have ast-grep; then
  expect pass "every rule passes its own rule tests" 'test result: ok' -- ast-grep test --skip-snapshot-tests
  for ex in python/no-sleep-in-tests python/qt-gui-thread cpp/banned-functions; do
    NAME=$ex
    expect fail "the bad file is flagged" 'bad|test_bad' -- ast-grep scan -c "$HERE/ast-grep/sgconfig.yml" .
    good="$(cd "$HERE/$ex" && ast-grep scan -c "$HERE/ast-grep/sgconfig.yml" . 2>&1 | grep -E '┌─' | grep -Ev 'bad' || true)"
    if [ -z "$good" ]; then echo "ok    $ex: only the bad file is flagged"; pass=$((pass + 1))
    else echo "FAIL  $ex: good files flagged:"; echo "$good"; fail=$((fail + 1)); fi
  done
fi

NAME=python/numeric-tests-parametrized
if have ast-grep; then
  expect fail "ast-grep flags the one-value test" 'test_bad.py' -- ast-grep scan -c "$HERE/ast-grep/sgconfig.yml" --error=py-numeric-test-not-parametrized tests/test_bad.py
  expect pass "ast-grep passes the parametrized tests" '' -- ast-grep scan -c "$HERE/ast-grep/sgconfig.yml" --error=py-numeric-test-not-parametrized tests/test_good.py
fi
if have semgrep; then
  expect pass "the Semgrep rule passes its own ruleid/ok test" '' -- semgrep --test --metrics=off semgrep/
  expect fail "Semgrep flags the one-value test" 'check_limit' -- semgrep scan --metrics=off --quiet --error --config semgrep/numeric-test-not-parametrized.yml tests/test_bad.py
  expect pass "Semgrep passes the parametrized tests" '' -- semgrep scan --metrics=off --quiet --error --config semgrep/numeric-test-not-parametrized.yml tests/test_good.py
fi
if have pylint; then
  PL=(pylint --load-plugins=pylint_plugin.numeric_param_tests --disable=all --enable=numeric-test-not-parametrized --score=n)
  expect fail "the Pylint plugin flags the number and the bool" 'set_alarm_enabled\(\) takes enabled: bool' -- env PYTHONPATH=. "${PL[@]}" tests/test_bad.py
  expect pass "the Pylint plugin passes the parametrized tests" '' -- env PYTHONPATH=. "${PL[@]}" tests/test_good.py
fi
if pyhave pytest hypothesis; then
  expect pass "the good tests are real, passing tests" '' -- env PYTHONPATH=. "${PYT[@]}" -p no:randomly tests/test_good.py
fi

NAME=cpp/clang-tidy-starter
if have clang-tidy; then
  expect fail "bad.cpp: narrowing, use after move, 0 as null" 'bugprone-use-after-move' -- clang-tidy --quiet bad.cpp -- -std=c++17
  expect pass "good.cpp passes" '' -- clang-tidy --quiet good.cpp -- -std=c++17
fi

CXX_BIN="$(command -v g++ || command -v c++ || true)"
WFLAGS=(-std=c++17 -Wall -Wextra -Wpedantic -Wconversion -Wsign-conversion -Wshadow -Werror)
NAME=cpp/warning-flags
if [ -n "$CXX_BIN" ] || have g++; then
  expect fail "bad.cpp fails with warnings as errors" 'conversion' -- "$CXX_BIN" "${WFLAGS[@]}" -fsyntax-only bad.cpp
  expect pass "good.cpp builds clean" '' -- "$CXX_BIN" "${WFLAGS[@]}" -fsyntax-only good.cpp
fi

NAME=cpp/sanitizers
if [ -n "$CXX_BIN" ]; then
  SAN=(-std=c++17 -fsanitize=address,undefined -fno-sanitize-recover=all -g)
  if "$CXX_BIN" "${SAN[@]}" -o "$TMP/good" "$HERE/$NAME/good_test.cpp" > "$TMP/san.log" 2>&1; then
    "$CXX_BIN" -std=c++17 -o "$TMP/bad_plain" "$HERE/$NAME/bad_test.cpp"
    expect pass "bad_test passes a normal build" '' -- "$TMP/bad_plain"
    "$CXX_BIN" "${SAN[@]}" -o "$TMP/bad" "$HERE/$NAME/bad_test.cpp"
    expect fail "bad_test fails under ASan/UBSan" 'AddressSanitizer|runtime error' -- "$TMP/bad"
    expect pass "good_test is clean under ASan/UBSan" '' -- "$TMP/good"
  elif [ "$STRICT" = 1 ]; then echo "FAIL  $NAME: sanitizer runtime missing for $CXX_BIN"; tail -n 3 "$TMP/san.log"; fail=$((fail + 1))
  else echo "SKIP  $NAME: sanitizer runtime missing for $CXX_BIN"; skip=$((skip + 1)); fi
fi

# Every example in index.tsv has a folder and a README with the fields the issue asks for.
NAME=index; before=$fail
while IFS=$'\t' read -r id lang layer re what; do
  case "$id" in ''|'#'*|id) continue ;; esac
  missing=""
  [ -f "$HERE/$id/README.md" ] || missing="README.md"
  for f in '**Adds:**' '**Layer:**' '**Retro keys it answers:**' '**Hazard it helps with:**' '**Agent-facing message:**' '**Proof:**' '**Adopt:**'; do
    grep -qF -- "$f" "$HERE/$id/README.md" 2> /dev/null || missing="$missing $f"
  done
  awk -v re="$re" 'BEGIN { if ("x" ~ re) {} }' 2> /dev/null || missing="$missing bad-regex"
  [ -z "$missing" ] || { echo "FAIL  index: $id is missing:$missing"; fail=$((fail + 1)); }
done < "$HERE/index.tsv"
[ $fail -ne $before ] || { echo "ok    index: every example has a folder and a README with all fields"; pass=$((pass + 1)); }

# Every ast-grep rule test carries near misses (decoys) as valid: entries after the near-miss comment: look-alike code the rule must pass. Without them a rule
# that is too broad looks fine (falsification probes, arXiv 2611.14326). No tool needed for this check.
NAME=decoys; nod=""
for t in "$HERE"/ast-grep/rule-tests/*-test.yml; do awk '/^valid:/ { v = 1; next } /^[a-z]+:/ { v = 0 } v && /near miss/ { m = 1; next } v && m && /^[[:space:]]*- / { n++ } END { exit !(n > 0) }' "$t" || nod="$nod $(basename "$t")"; done
if [ -z "$nod" ]; then echo "ok    decoys: every ast-grep rule test has near misses"; pass=$((pass + 1))
else echo "FAIL  decoys: no near misses in:$nod"; fail=$((fail + 1)); fi

echo
echo "examples: $pass passed, $fail failed, $skip skipped"
[ $fail -eq 0 ]
