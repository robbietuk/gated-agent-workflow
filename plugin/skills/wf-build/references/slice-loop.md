# The slice loop: one slice, start to approval (Tier 1)

A `slice-orchestrator` subagent runs this loop for **one** slice, in that slice's own git worktree and
branch, which the `/wf-build` scheduler created (`scheduler.md`). Several slice-orchestrators may run at
once, one per slice of a wave. In inline mode the agent running `/wf-build` runs this loop itself for each
slice in turn, still launching the `slice-builder`, reviewers and acceptance verifier as subagents. Only in
Claude Code, whose stop hook gates the main agent, does the chat also follow `build-slice.md` itself: it
ends its turn after `build-slice.md` step b so the hook runs build + tests, and carries on from step 3
below when the user says continue.

You are given, with every path absolute: `SLICE`, `WORK_DIR`, `WORKTREE` (the folder you work in),
`BRANCH` (`wf/<work-item>/<SLICE>`), `Base SHA`, `LOCK_SHA` (only when the slice is already
`tests-locked`, e.g. from `/wf-debug`), the slice block and binding design constraints verbatim, the paths
of `build-slice.md`, `review-loop.md`, `tdd.md` and `verification.md` (next to this file), the kit paths
(`.workflow/config.env`, `.workflow/kit/`, `.workflow/ci-checks.md` in the main checkout), the settings,
and `REVIEW_BUDGET` (how many reviewers you may run at once).

## Rules for the slice-orchestrator
- **One slice only.** Run every command in `WORKTREE` (`cd "$WORKTREE"` or `git -C "$WORKTREE"`). Never
  touch the main checkout's working tree, another slice's worktree, or the development branch.
- **Delegate.** You MUST launch a subagent (Task tool) for every build, review and acceptance step. Do not
  write production code or tests yourself, and do not review your own slice. If the Task tool is
  unavailable, stop and return `RESULT: ESCALATE` with reason "no subagents".
- **Your state file, and nothing shared.** Write the slice's progress only to
  `$WORK_DIR/slices/<SLICE>.env` (plain `KEY=value` lines; see "State file" below), the slice report
  `$WORK_DIR/slice-<SLICE>-report.md`, and logs named for the slice. Never write `outline.md`,
  `.workflow/active.env`, `locked-tests.txt` or `decisions.md`: other slices run at the same time, and the
  scheduler syncs those files when the wave ends.
- **Self-contained prompts.** Subagents start with a clean context. Pass them what they need (slice block,
  constraints, SHAs, absolute paths including `WORKTREE`) and never your conversation.
- **Keep your context small.** Ask workers for their short result block only; read details from disk.
- **You cannot ask the user anything.** Anything that needs the user ends the run with `RESULT: ESCALATE`.
- **Never** push, merge, rebase, `reset --hard`, `clean`, delete branches, or edit a locked test yourself.
  Never weaken a check. Merging is the scheduler's job. The builder may override a test locked by an
  earlier slice on a hard conflict, recorded in `$WORK_DIR/slices/<SLICE>.overrides` (`build-slice.md`
  step b); this slice's own locked tests never change.

## State file
`$WORK_DIR/slices/<SLICE>.env`, created by the scheduler with `WORKTREE`, `BRANCH`, `BASE_SHA` and
(if any) `LOCK_SHA`. You and the builder add or update: `STATUS` (tests-locked | implementing | reviewing |
verifying | approved | show-me | escalated), `LOCK_SHA`, `REVIEW_ROUNDS` (`n/<MAX_REVIEW_ROUNDS>`),
`VERDICT` (`APPROVE by acceptance-verifier (<model>), <date>`), `OVERRIDE_SHA` (only with lock overrides),
`FEAT_SHA`, `ESCALATION` (trigger and one line). The stop hook reads `WORKTREE` and `LOCK_SHA` from it.

## Steps
1. **Start.** `git -C "$WORKTREE" status --porcelain` must be empty apart from `.workflow/`; the
   worktree's `HEAD` must be on `BRANCH` and equal `Base SHA` (or `LOCK_SHA` for a `tests-locked`
   slice). If not, ESCALATE (reason "dirty tree").
   **Resumed slice** (`RESUME=yes`, after escalation triage): `HEAD` is the tip of `BRANCH`, which already
   holds the slice's locked tests and its work so far (ending in a `wip(...)` commit). Do not start
   again: run the setup command below, then go to step 3 and launch the builder as a fix round scoped to
   the `Triage guidance` (the smallest change that resolves it). With `UPDATE_FROM` set (a clash with
   another slice), the builder's first job is `git merge --no-ff <UPDATE_FROM>` in `WORKTREE`, resolving
   any conflict so both slices' behaviour and every locked test of the merged slices still hold (an
   override only the recorded way), committed as `merge(<UPDATE_FROM>) into <SLICE>`; the reviewers get
   that merge's diff too. The review and stop-hook budgets start
   again for this attempt; the triage round cap limits how often that can happen.
   If `WORKTREE_SETUP_CMD` is set (configure and first build of a fresh worktree), run it in `WORKTREE`
   now, before any builder: it is not counted by the stop hook. A failure is ESCALATE ("worktree setup").
2. **Build.** Launch `slice-builder` with a prompt that starts with the tag `[slice-builder <SLICE>]`
   (the hook reads the slice from it, e.g. `[slice-builder S3]`), then: the slice block verbatim, the
   binding design constraints verbatim (exact values), `WORK_DIR`, `WORKTREE`, `BRANCH`, `Base SHA`,
   `SLICE`, `LOCK_SHA` if any, and the paths of `build-slice.md`, `tdd.md` and `verification.md`.
   (Claude Code inline: follow `build-slice.md` yourself, see above.)
   - `RESULT: ESCALATE` -> delete `$WORK_DIR/.builder-escalated-<SLICE>` and end the run with
     `RESULT: ESCALATE` and the builder's reason.
3. **Check, do not trust.** In `WORKTREE`, run `TEST_CMD` yourself and read the counts. Run
   `git diff --name-only $LOCK_SHA -- <locked files>` (every path in `locked-tests.txt` plus
   `slices/<SLICE>.locked`): it must be empty, apart from tests of **earlier** slices recorded with a
   reason in `slices/<SLICE>.overrides` (never this slice's own). An override must also be listed in the
   slice report. Red, an unrecorded change, or an override of this slice's own test -> launch the builder
   again with the output
   (this counts as a review round), or ESCALATE if the cap is reached. The hook counts failing
   build/test runs per slice (`$WORK_DIR/.stop-runs-<SLICE>`), across every builder you launch for it: if
   that count has reached `MAX_STOP_RUNS`, ESCALATE ("stop-hook cap") instead of launching another builder.
4. **Review.** Follow `review-loop.md`: size the slice, launch the planned `slice-reviewer`(s), at most
   `REVIEW_BUDGET` at once (run more in a second round), and on FIX launch a fresh `slice-builder` scoped
   to the findings (fix round, prompt tagged `[slice-builder <SLICE>]`), up to `MAX_REVIEW_ROUNDS`.
   ESCALATE or the cap -> end the run with `RESULT: ESCALATE`.
5. **Accept.** Set `STATUS=verifying`. In `WORKTREE`, run `TEST_CMD` once more and save the output to
   `$WORK_DIR/acceptance-run-<SLICE>.log`, starting with a header line
   `# <date time> WORKTREE=<path> HEAD=<git rev-parse HEAD> tree=<clean|dirty> cmd=<TEST_CMD>` and ending
   with `# exit <code>` (the verifier reads it). Then:
   - `AUTO_APPROVE=true` (the default), or `low-risk` for a slice with `Risk flag: low|med` and no hazard
     IDs: launch `acceptance-verifier` with the slice block, the binding constraints, `WORKTREE`,
     `Base SHA`, `LOCK_SHA`, the locked files, the path of `slices/<SLICE>.overrides`, the report path, the `TEST_CMD` you ran with its counts and
     the log path, and the review rounds used.
     - **APPROVE** -> step 6.
     - **FIX** -> one fix round as in step 4 (it counts toward `MAX_REVIEW_ROUNDS`), then step 5 again.
     - **ESCALATE** -> end the run with `RESULT: ESCALATE`, reason "acceptance verifier: <its reason>".
   - `AUTO_APPROVE=false`, or `low-risk` for a slice with `Risk flag: high` or hazard IDs: launch the
     `acceptance-verifier` as above (its verdict goes in the report to help the user), then set
     `STATUS=show-me` and end the run with `RESULT: SHOW-ME`; the user's chat shows the slice report at
     the end of the wave and asks for approval. A FIX or ESCALATE verdict is handled first, as above.
6. **Commit on the slice branch.** In `WORKTREE`, first, if `slices/<SLICE>.overrides` has lines, commit
   only the overridden test files, on their own, so the history shows each override:
   ```
   test(<SLICE>): override locked tests of <owning slices> [<req IDs>]

   Lock-override: <path> (locked by <slice>) - <why>      (one line per file)
   Verified-by: acceptance-verifier (<model if known>)
   ```
   and record `OVERRIDE_SHA` in the state file. Then `git add` the rest of the slice's files (never
   anything under `.workflow/`) and commit on `BRANCH`:
   ```
   feat(<SLICE>): <goal> [<req IDs>]

   Verified-by: acceptance-verifier (<model if known>)
   Verdict-report: <WORK_DIR>/slice-<SLICE>-report.md
   ```
   (`fix(...)` for a bug.) Record `FEAT_SHA` and `STATUS=approved` in the state file, and fill the
   report's "Review and verdict" section. The slice is not `done` yet: it is `done` only once the
   scheduler has merged it and the merged tests pass.

## Escalating
Triggers: `stop-hook cap`, `review-round cap`, `plan issue from review`, `acceptance verifier`,
`locked test wrong`, `locked tests edited` (unrecorded, or this slice's own), `same failure` (the hook saw
the same failure `MAX_SAME_FAILURE` runs in a row), `dirty tree`, `worktree setup`, `no subagents`.
Before you return `RESULT: ESCALATE`: stop changing code, set `STATUS=escalated` and
`ESCALATION=<trigger>: <one line>` in the state file, write what was tried and the evidence into the slice
report's "Assumptions and parked items", and leave the worktree as it is. Do not revert anything.
Make the one-line reason concrete (the failing test or finding, file:line), because an
`escalation-triage` agent reads it next and decides whether to resume the slice with a targeted fix,
replan it in a minor way, or stop for the user (`triage.md`). The scheduler writes the `decisions.md` entry.

**Triage guidance.** If your prompt carries `Triage guidance` (this slice is resumed or rebuilt after triage), pass
it verbatim to every `slice-builder` you launch, under the same heading, and to the reviewers as context:
it says what the last attempt tried and what not to repeat.

## Return
End with exactly:
```
RESULT: APPROVED | SHOW-ME | ESCALATE
Slice: <SLICE>
Branch: <BRANCH> at <FEAT_SHA or HEAD>
Report: <WORK_DIR>/slice-<SLICE>-report.md
Rounds: review <n>/<MAX_REVIEW_ROUNDS>, stop-hook <n>/<MAX_STOP_RUNS>
Lock overrides: <none | <path> (locked by <slice>), ...>
Subagents: <e.g. slice-builder x2, slice-reviewer x1, acceptance-verifier>
Escalation: <trigger> - <one line>   (only for ESCALATE)
```
