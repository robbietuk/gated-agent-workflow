# No sleep in tests (Python, fast)

- **Adds:** the ast-grep rule [`py-no-sleep-in-tests`](../../ast-grep/rules/py-no-sleep-in-tests.yml):
  no `time.sleep`, `asyncio.sleep` or `QTest.qWait` in test files, except in the one polling helper.
  Rule tests: [`../../ast-grep/rule-tests/`](../../ast-grep/rule-tests/).
- **Layer:** fast, `ast-grep scan` in `LINT_CMD`.
- **Retro keys it answers:** `test:` keys for the same tests failing now and then (flaky, timeouts),
  above all in UI tests; `review:` keys about sleeps in tests.
- **Hazard it helps with:** flaky tests teach people to re-run until green, which hides real failures.

**Agent-facing message:** "Do not sleep in a test: a fixed wait is slow when the code is fast and flaky
when the machine is slow. Wait for the condition instead: `qtbot.waitUntil(...)` or `qtbot.waitSignal(...)`
for Qt, a polling helper with a timeout for threads, or a fake clock."

**Proof:** `ast-grep test` passes the rule tests; `ast-grep scan` on this folder flags only
`tests/test_bad.py:8`. `tests/support/polling.py` is the allowed helper (`ignores`).

**Adopt:** copy the rule and its test into your `rules/` and `rule-tests/`, point `ignores` at your helper,
and add `ast-grep scan` to `LINT_CMD`. Ruff alone cannot scope a ban to tests; TID251 bans it everywhere.
