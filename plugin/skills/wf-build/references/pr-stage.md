# The PR stage of /wf-build (Tier 1)

After the last slice is merged into the development branch, the `pr-orchestrator` subagent (nested mode)
or the agent running `/wf-build` (inline mode) runs this. It is the cross-slice review: the lens reviewers
read the whole merged branch, which is where one slice breaking another's assumptions is looked for.

You are given: `WORK_DIR` (absolute), the path of the `wf-pr` skill, the base branch, and the settings.
Work in the main checkout on the development branch (`DEV_BRANCH` in `.workflow/active.env`).

1. Run steps "Preconditions", "a" and "b" of the `wf-pr` skill against the base branch: the PR
   description and the branch review, launching the `lens-reviewer`s and the `finding-verifier` yourself
   (at most `MAX_REVIEW_AGENTS`). If `lock-overrides.txt` has lines, the review includes the lock-override
   check (`wf-pr` step b).
2. Fix NIT and IMPORTANT findings by launching a `slice-builder` (prompt tagged `[slice-builder PR]`)
   scoped to the findings verbatim, with `WORKTREE` = the repo root. No locked test may change (overrides
   are for slice builds only; a review fix that needs one is a BLOCKER); it commits
   nothing. No hook gates this phase (`PHASE=pr`), so run `BUILD_CMD`, `TEST_CMD` and the CI checks
   yourself, then commit `fix(review): <what> [<req IDs>]` on the development branch.
3. A BLOCKER or the PR-fix cap (`MAX_PR_FIX_ROUNDS`) ends the run with `RESULT: ESCALATE`.
4. Do not do the `wf-pr` skill's step c (the user's code read): that happens in the user's chat.

Never push, merge, rebase, `reset --hard` or `clean`, and never edit a locked test.

Fill the "PR stage" section of `$WORK_DIR/build-report.md`, then end with exactly:
```
RESULT: DONE | ESCALATE
Report: <WORK_DIR>/build-report.md
Escalation: <trigger> - <one line>   (only for ESCALATE)
```
