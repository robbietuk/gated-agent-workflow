# Slice report: <SLICE> - <goal in a few words>

<!-- Written by the slice builder (or by the agent building inline) when the slice is green.
     Saved as $WORK_DIR/slice-<SLICE>-report.md. Same headings every time, so reports are easy to scan.
     Facts only: every claim is backed by a command run in this slice. -->

- **Work item:** <WORK_DIR>
- **Req IDs:** <SRS-123, HAZ-045>
- **Base SHA:** <sha>   **Lock SHA:** <sha>   **Branch:** wf/<work-item>/<SLICE>   **Wave:** <n> (with <other slices, or "alone">)

## In one sentence
<What the software now does that it did not before, in user or device terms. No file names.>

## Acceptance criteria
| AC | Criterion (short) | Test that proves it | Result |
|---|---|---|---|
| AC1 | <given/when/then, shortened> | <file::test> | pass |

## What changed
`git diff --stat <Base SHA>`:
```
<paste>
```
Worth reading (2-3 hunks at most):
- `<file>:<lines>` - <one line on why this is the key change>

## Evidence
- **Tests:** `<TEST_CMD>` -> <N passed, 0 failed> (<date time>)
- **CI checks (fast, local):** <check -> result, each; or "none apply">
- **Locked tests unchanged:** `git diff --name-only <Lock SHA> -- <files>` -> empty (apart from the lock overrides below)
- **Stop-hook runs used:** <n>/<MAX_STOP_RUNS>

## Lock overrides
<!-- "None." unless this slice changed a test locked by an earlier slice (also listed in slices/<SLICE>.overrides). -->
| File | Locked by | Old assertion | New assertion | Why both cannot hold | Still covers the owner's AC by |
|---|---|---|---|---|---|

## Assumptions and parked items
- <anything the builder had to guess, with why; or "none">
- <Minor review findings parked for the PR review; or "none">

## Review and verdict
<!-- Filled in by the orchestrator after the review and the acceptance check. -->
- **Review:** tier <XS/S/M>, <N> reviewer(s), <n>/<MAX_REVIEW_ROUNDS> fix rounds
- **Checkable findings:** <each finding the reviewers tagged `[checkable: ...]`, one line: what it was,
  tool - rule; or "none">. `/wf-pr` copies these into `.workflow/findings-ledger.md`.
- **Acceptance:** APPROVE | FIX | ESCALATE by acceptance-verifier (<model if known>), <date>; approved by <user, at a show-me | not needed (AUTO_APPROVE)>
- **Commit:** <sha> `feat(<SLICE>): <goal> [<req IDs>]` on the slice branch
- **Merged:** <merge sha> `merge(<SLICE>)` into <development branch>, <date>; integration tests only (no second
  review): `<TEST_CMD>` -> <counts> on the merged tree, log `merge-<SLICE>.log`
