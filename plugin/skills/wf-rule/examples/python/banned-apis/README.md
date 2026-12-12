# Banned APIs with a fix-it message (Python, fast)

- **Adds:** Ruff `TID251` bans, each with the message the next agent reads: `time.sleep`, `pickle`,
  `random`, `datetime.datetime.now`. File: [`ruff.toml`](ruff.toml).
- **Layer:** fast, runs with `ruff check` in `LINT_CMD`.
- **Retro keys it answers:** `lint:TID251`; `review:` keys about sleeps, unpickling, the wall clock in
  logic, unseeded randomness. Also the place to put a `/wf-rule` ban for any repeated `review:` finding
  that is "do not call X here".
- **Hazard it helps with:** frozen UI and flaky timing (sleep), code run from a file (pickle), timestamps
  that cannot be tested or are not UTC (wall clock), unrepeatable tests (random).

**Agent-facing message:** written per ban, in the form "Do not X: why. Use Y instead." Example:
`TID251 'time.sleep' is banned: Do not sleep: in UI code it freezes the screen, in tests it is slow and
flaky. UI: QTimer.singleShot. Tests: qtbot.waitUntil, a polling helper with a timeout, or a fake clock.`

**Proof:** `ruff check --config ruff.toml bad.py` fails with three TID251 hits and their messages;
`good.py` passes (the clock and the wait are injected).

**Adopt:** add only the bans that match a real repeat in this repo. Exempt the one module that must call
the API (the clock, a serial driver) with `per-file-ignores`, never with `noqa`.
