# Nothing blocking on the GUI thread (Python + Qt, fast)

- **Adds:** the ast-grep rule
  [`py-no-blocking-on-gui-thread`](../../ast-grep/rules/py-no-blocking-on-gui-thread.yml): no sleep,
  `requests`, `urlopen`, `subprocess`, `.join()` or `.communicate()` in UI folders. With pytest-qt, UI tests
  wait with `qtbot.waitUntil` / `waitSignal` ([no-sleep-in-tests](../no-sleep-in-tests/)).
- **Layer:** fast, `ast-grep scan` in `LINT_CMD`. Screenshot or visual checks go in a slice's
  `verify: run` criteria, not here.
- **Retro keys it answers:** `ui` area failures with timeouts or "not responding"; `review:` keys about a
  frozen or blocked UI.
- **Hazard it helps with:** a frozen screen can hide an alarm or show a stale value as current.

**Agent-facing message:** "Do not block in UI code: this runs on the GUI thread … Use
`QTimer.singleShot` for a delay, and move blocking work to a worker (`QThreadPool` / `QRunnable`, or a
`QThread` worker object) that reports back with a signal."

**Proof:** `ast-grep scan` on this folder flags `ui/bad_screen.py` lines 10 and 11, and passes
`ui/good_screen.py`.

**Adopt:** set the rule's `files` globs to your UI folders. QML: run `qmllint` too ([checklist](../../../../wf-audit/references/checklist.md)).
