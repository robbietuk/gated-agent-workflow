# Build one slice: lock failing tests, implement to green, report

The builder's steps. The `slice-builder` subagent follows them in nested mode; the agent running
`/wf-build` follows them itself in inline mode. Tests decide when the slice is done: you write them first,
watch them fail, lock them, and then change only production code until they pass.

You are given: the slice block from `outline.md`, the binding constraints from `design.md` (or `spec.md` /
`bug-report.md`), `SLICE`, `WORK_DIR` and `WORKTREE` (absolute paths), `BRANCH`, `Base SHA`, the paths of
`tdd.md` and `verification.md` (next to this file), and, on a fix round, the review findings to address.

**Work only in `WORKTREE`.** Run every command there (`cd "$WORKTREE"` first; `git -C "$WORKTREE"`). Other
slices may be building in their own worktrees at the same time. Write slice state only to
`$WORK_DIR/slices/<SLICE>.env` and `$WORK_DIR/slices/<SLICE>.locked`, never to `outline.md`,
`.workflow/active.env` or `locked-tests.txt` (the scheduler syncs those). Read the kit files
(`.workflow/kit/`, `.workflow/ci-checks.md`) from the main checkout's absolute paths: a worktree holds only
tracked files. Never commit anything under `.workflow/`.

## a. Lock failing tests (skip if the slice is already `tests-locked`, e.g. from /wf-debug)
Read `tdd.md` first.
1. Write the tests listed in the slice's `Tests to write`, one per acceptance criterion, using the exact
   values from the outline. Real code, no mocks unless unavoidable. Tests only: no production code yet.
2. Run them (focused command). **Watch them fail.** Each must fail for the expected reason (behaviour
   missing), not a typo, import or compile error. A test that passes now proves nothing: fix the test.
   If production code must exist to compile (C++/C#), add the minimal stub that compiles and still fails.
3. Commit only the tests (and stubs) on the slice branch:
   `git commit -m "test(<SLICE>): lock failing tests [<req IDs>]"`.
4. Write `LOCK_SHA=$(git rev-parse HEAD)` into `$WORK_DIR/slices/<SLICE>.env`, and the test file paths (one
   per line, repo-relative) into `$WORK_DIR/slices/<SLICE>.locked`. (Claude Code, where the chat builds:
   also set `LOCK_SHA` in `.workflow/active.env`, which its hook reads.)
5. Set `STATUS=tests-locked` in the state file. Carry straight on to step b.

## b. Implement (green)
- Write the minimal production code that makes the locked tests pass. Stay inside the slice: no extra
  features, no drive-by refactors. Follow the patterns named in the design.
- **Your own locked tests** (`slices/<SLICE>.locked`, or `<SLICE>|...` lines in `locked-tests.txt`): never
  edit, delete, skip or weaken them. If one looks wrong, stop and report ESCALATE (reason "locked test
  wrong"). You may add *extra* tests in new files.
- **Tests locked by earlier slices** (the other lines of `locked-tests.txt`): leave them alone wherever you
  can; fix production code first. Override one only on a **hard conflict**: this slice's acceptance criteria
  (or binding constraints) and that test cannot both hold, whatever the production code does. Not for a
  test that is merely inconvenient, flaky or slow to satisfy. Only when `LOCK_OVERRIDES` is not `false`
  (otherwise ESCALATE, reason "locked test wrong"). To override:
  1. Make the smallest change that resolves the conflict. Never delete or skip the test, and keep every
     assertion the conflict does not touch. If the change would drop a requirement or hazard ID's
     coverage, or the conflict means the outline or design is wrong, ESCALATE ("plan issue") instead.
  2. Add one line per file to `$WORK_DIR/slices/<SLICE>.overrides`:
     `<path>|<owning slice>|<why both cannot hold, with the criterion IDs>`. The hook only accepts a
     change that is recorded there.
  3. List it under "Lock overrides" in the slice report: the file, the owning slice, the old and new
     assertion, why, and what still covers the owning slice's criterion.
- **Escalating:** before you return `RESULT: ESCALATE` for any reason, create the empty file
  `$WORK_DIR/.builder-escalated-<SLICE>`. It tells the hook not to send you back to fixing.
- When you end your run the **hook** runs `BUILD_CMD` + `TEST_CMD` in your worktree (Cursor's
  `subagentStop` for the slice-builder, recognised by the `[slice-builder <SLICE>]` tag your prompt starts
  with; in Claude Code, where the chat builds, the `Stop` hook at the end of its turn). Its log is
  `$WORK_DIR/last-run-<SLICE>.log`. On failure
  it sends you the output as the next message: read it, find the root cause (no shotgun changes), fix the
  code. It allows `MAX_STOP_RUNS` (5) failing runs per slice, across fix rounds; at the cap it tells you
  to stop. Then stop changing code and report ESCALATE (reason
  "stop-hook cap") with what you tried. Never keep going past it.
- Before claiming green, run `TEST_CMD` (and `LINT_CMD`) yourself and read the result (see `verification.md`).
- Refactor only while green.
- **Static analysis:** `LINT_CMD` (format check, lint, type check) runs in the hook after the tests; run it
  yourself too before you stop, and fix what it reports. Never silence a check (no new `noqa`,
  `type: ignore`, rule disables or skipped tests). Do not run the full CI (`CI_CMD`): it runs once, at the
  PR stage (`.workflow/kit/ci-procedure.md` section 2). Use the existing environment; never reinstall it.
- **Fix rounds:** when you are given review or acceptance findings, fix every Critical and Important
  **code** finding, re-run the focused tests, `TEST_CMD` and `LINT_CMD`, and say per finding what you
  changed. A fix round may arrive as a new message to you (you were resumed, so you already know the
  slice: do not re-read what you have) or as a new run with this file.

## c. Write the slice report
Fill `$WORK_DIR/slice-<SLICE>-report.md` from `.workflow/kit/templates/slice-report.md` (leave its
"Review and verdict" section for the orchestrator). Write it for a reader who has not seen the code:
the one sentence first, every acceptance criterion with its test and result, the 2-3 hunks worth
reading, the exact commands and counts, any lock overrides, and anything you assumed. On a fix round, update the report.

Do **not** commit the production code: the slice is committed only after it is approved. Set
`STATUS=reviewing` in the state file.

## d. Return (nested mode)
End with exactly this, nothing more (the orchestrator reads the details from the report):
```
RESULT: GREEN | ESCALATE
Slice: <SLICE>
Report: <WORK_DIR>/slice-<SLICE>-report.md
Tests: <TEST_CMD> -> <N passed, M failed>
Stop-hook runs: <n>/<MAX_STOP_RUNS>
Lock overrides: <none | n, listed in slices/<SLICE>.overrides>
Escalation reason: <only when ESCALATE: stop-hook cap | same failure | locked test wrong | plan issue: <one line>>
```
