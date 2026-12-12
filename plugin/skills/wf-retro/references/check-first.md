# Check first, words last: turning a repeat offender into a check

`/wf-retro` step 3. For each repeat offender, try these in order and stop at the first that works:

1. **A setting in a tool the repo already runs** (`LINT_CMD`, CI): switch on a rule, add a banned API,
   narrow a scope. Cheapest: no new tool, no new file to maintain.
2. **A small custom structural rule**: ast-grep (one YAML file per rule in `rules/`, tests in
   `rule-tests/`, run by `ast-grep scan`), or Semgrep if the repo already uses it. It matches code
   shape, not text, so it does not fire on comments or strings the way a grep would.
3. **A type or a test**: make the bad state impossible (an enum, a newtype) or add a test helper.
4. **Words, last**: a line in `.workflow/lessons.md` (read by `/wf-plan`), or something the verifier
   looks for. Only for what needs judgement. Say in the proposal why steps 1 to 3 could not do it.

Every check gets a message that tells the next agent the fix, a bad and a good example, and a replay
against this repo's history (`retro.sh --replay`) before it is kept. `/wf-rule` does all of that; this
file is about choosing the check. Then `retro.sh --rule-add` puts it in the adaptive rule ledger, so every
later retro checks that it is used, works and does not slow work down.

## Example 1: a banned call, by tool setting (step 1)
Offender: `review:sleep-in-ui` in 3 work items; agents call `time.sleep` in Qt code and the UI freezes.

```toml
# pyproject.toml
[tool.ruff.lint]
extend-select = ["TID251"]
[tool.ruff.lint.flake8-tidy-imports.banned-api]
"time.sleep".msg = "Do not block the Qt event loop. In tests use qtbot.waitUntil(...); in app code use QTimer.singleShot(...)."
```
Scope it with `per-file-ignores` for folders where sleeping is fine (scripts/), never the reverse.
Ledger: `retro.sh --rule-add no-sleep-ui lint:TID251 review:sleep-in-ui "no time.sleep in Qt code"`.
Replay: `retro.sh --replay --key review:sleep-in-ui --with pyproject.toml -- ruff check --select TID251 src`.

## Example 2: a code shape, by ast-grep (step 2)
Offender: `review:swallowed-alarm-error`; agents write `except Exception: pass` in alarm code.

```yaml
# rules/no-swallowed-alarm-error.yml
id: no-swallowed-alarm-error
language: python
severity: error
files: ["src/alarms/**"]
message: >-
  Do not swallow exceptions in alarm code: a lost alarm is a hazard. Log it with the alarm ID and re-raise,
  or let it propagate.
rule:
  pattern: |
    try:
      $$$BODY
    except $E:
      pass
```
```yaml
# rule-tests/no-swallowed-alarm-error-test.yml
id: no-swallowed-alarm-error
invalid:
  - "try:\n  raise_alarm(a)\nexcept Exception:\n  pass"
valid:
  - "try:\n  raise_alarm(a)\nexcept Exception:\n  log.error(a.id)\n  raise"
```
Run with `ast-grep scan` in `LINT_CMD` and `ast-grep test` in CI. Same idea in C++: ast-grep rules for
`sprintf`/`strcpy`, or raw `new` outside allocators.

## Example 3: tests that only check the happy path (issue #38)
Offender: `review:happy-path-only` / `review:missing-edge-case`; new tests check one ordinary input while
the code branches on numbers, flags or bad input.

What a check can see (step 2), scoped to where it matters:
```yaml
# rules/validator-tests-need-cases.yml
id: validator-tests-need-cases
language: python
severity: warning          # start as a warning; make it an error once the existing tests are fixed
files: ["tests/**/test_*limits*.py", "tests/**/test_*validat*.py"]
message: >-
  Tests for limits and validators need more than one input. Use @pytest.mark.parametrize with the edge
  cases (0, negative, at, just under and just over each limit, NaN, wrong type) or a Hypothesis @given.
rule:
  kind: function_definition
  regex: "^def test_"
  not:
    any:
      - inside: { kind: decorated_definition, has: { pattern: "@pytest.mark.parametrize($$$)" } }
      - inside: { kind: decorated_definition, has: { pattern: "@given($$$)" } }
```
(Examples 2 and 3 were run with ast-grep 0.51.3: they flag the bad case and pass the good ones. Still
prove them with `ast-grep test` on the repo's own code.) C++/GoogleTest: the same rule for `TEST(` in limit test files without a `TEST_P`.

What a check cannot see (step 4): whether the right edge cases were chosen. That stays words: a lesson
for `/wf-plan` ("[src/limits/] each criterion that takes a number, a flag or user input names its edge
cases; the verifier checks a test covers each one [review:missing-edge-case]"). Both together: the check
stops the obvious case for free at the gate, the lesson covers the judgement.

## Example 4: a CI failure the gate never runs (step 1)
Offender: `ci:windows-build` in 4 work items. Not a rule: move a fast equivalent into `LINT_CMD` (e.g. the
compiler warnings as errors on changed files) or list the local command in `.workflow/ci-checks.md`.

## When it is words only
Naming, design fit, "is this the right abstraction": no check can hold these. A lesson, scoped to the
folders it applies to, with its evidence key. If the same lesson keeps failing (`REGRESSED`), look again
for a part a check could catch.
