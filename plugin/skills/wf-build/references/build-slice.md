# Build one slice: lock failing tests, implement to green, report

The builder's steps. The `slice-builder` subagent follows them in nested mode; the agent running
`/wf-build` follows them itself in inline mode. Tests decide when the slice is done: you write them first,
watch them fail, lock them, and then change only production code until they pass.

You are given: the slice block from `outline.md`, the binding constraints from `design.md` (or `spec.md` /
`bug-report.md`), `WORK_DIR`, `Base SHA`, the paths of `tdd.md` and `verification.md` (next to this file),
and, on a fix round, the review findings to address.

## a. Lock failing tests (skip if the slice is already `tests-locked`, e.g. from /wf-debug)
Read `tdd.md` first.
1. Write the tests listed in the slice's `Tests to write`, one per acceptance criterion, using the exact
   values from the outline. Real code, no mocks unless unavoidable. Tests only: no production code yet.
2. Run them (focused command). **Watch them fail.** Each must fail for the expected reason (behaviour
   missing), not a typo, import or compile error. A test that passes now proves nothing: fix the test.
   If production code must exist to compile (C++/C#), add the minimal stub that compiles and still fails.
3. Commit only the tests (and stubs): `git commit -m "test(<SLICE>): lock failing tests [<req IDs>]"`.
4. `LOCK_SHA=$(git rev-parse HEAD)` into `.workflow/active.env` and the slice block. Append the test file
   paths (one per line, repo-relative) to `$WORK_DIR/locked-tests.txt`. Earlier slices' files stay listed.
5. Set slice `Status: tests-locked`. Carry straight on to step b.

## b. Implement (green)
- Write the minimal production code that makes the locked tests pass. Stay inside the slice: no extra
  features, no drive-by refactors. Follow the patterns named in the design.
- Never edit, delete, skip, or weaken a file in `locked-tests.txt`. If a locked test looks wrong, stop and
  report ESCALATE (reason "locked test wrong"). You may add *extra* tests in new files.
- **Escalating:** before you return `RESULT: ESCALATE` for any reason, create the empty file
  `$WORK_DIR/.builder-escalated`. It tells the hook not to send you back to fixing.
- When you end your run the **hook** runs `BUILD_CMD` + `TEST_CMD` (Cursor's `subagentStop` for the
  slice-builder; in Claude Code, where the chat builds, the `Stop` hook at the end of its turn). On failure
  it sends you the output as the next message: read it, find the root cause (no shotgun changes), fix the
  code. It allows `MAX_STOP_RUNS` (5) failing runs per slice, across fix rounds; at the cap it tells you
  to stop. Then stop changing code and report ESCALATE (reason
  "stop-hook cap") with what you tried. Never keep going past it.
- Before claiming green, run `TEST_CMD` yourself and read the result (see `verification.md`).
- Refactor only while green.
- **CI checks:** make sure `.workflow/ci-checks.md` exists and is current (`.workflow/kit/ci-procedure.md`
  says how to find the repo's checks). Run the fast local checks for the files this slice touched (format,
  lint, static analysis, tests outside `TEST_CMD`) and fix what fails. Never silence a check.
- **Fix rounds:** when you are given review or acceptance findings, fix every Critical and Important
  **code** finding, re-run the focused tests and `TEST_CMD`, and say per finding what you changed.

## c. Write the slice report
Fill `$WORK_DIR/slice-<SLICE>-report.md` from `.workflow/kit/templates/slice-report.md` (leave its
"Review and verdict" section for the orchestrator). Write it for a reader who has not seen the code:
the one sentence first, every acceptance criterion with its test and result, the 2-3 hunks worth
reading, the exact commands and counts, and anything you assumed. On a fix round, update the report.

Do **not** commit the production code: the slice is committed only after it is approved. Set the slice
`Status: reviewing`.

## d. Return (nested mode)
End with exactly this, nothing more (the orchestrator reads the details from the report):
```
RESULT: GREEN | ESCALATE
Slice: <SLICE>
Report: <WORK_DIR>/slice-<SLICE>-report.md
Tests: <TEST_CMD> -> <N passed, M failed>
Stop-hook runs: <n>/<MAX_STOP_RUNS>
Escalation reason: <only when ESCALATE: stop-hook cap | locked test wrong | plan issue: <one line>>
```
