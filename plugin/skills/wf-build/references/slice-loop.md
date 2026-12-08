# The slice loop (Tier 1)

The `build-orchestrator` subagent runs this loop in nested mode. In inline mode the agent running
`/wf-build` runs it itself and still launches the `slice-builder`, reviewers and acceptance verifier as
subagents (one level, which Cursor cloud agents allow). Only in Claude Code, whose stop hook gates the
main agent, does the chat follow `build-slice.md` itself: it ends its turn after `build-slice.md` step b
so the hook runs build + tests, and carries on from step 3 below when the user says continue.

You are given: `WORK_DIR`, the paths of the files next to this one (`build-slice.md`, `review-loop.md`,
`tdd.md`, `verification.md`), the path of the `wf-pr` skill, the base branch for the PR stage, and the
settings from `.workflow/config.env`.
Read `.workflow/active.env`, `.workflow/config.env`, `outline.md`, `design.md` (or `spec.md` /
`bug-report.md`) and `decisions.md` first.

## Rules for the orchestrator
- **Delegate.** In nested mode you MUST launch a subagent (Task tool) for every build, review and
  acceptance step below. Do not write production code or tests yourself, and do not review your own
  slices. If the Task tool is unavailable, stop and return `RESULT: ESCALATE` with reason
  "no subagents": the user can switch to `BUILD_MODE=inline`.
- **Self-contained prompts.** Subagents start with a clean context. Pass them what they need (slice
  block, constraints, SHAs, paths) and never your conversation.
- **Keep your context small.** Ask workers for their short result block only; read details from the
  files on disk when you need them.
- **You cannot ask the user anything.** Anything that needs the user ends the run with `RESULT: ESCALATE`.
- **Never** push, merge, rebase, `reset --hard`, or edit a locked test. Never weaken a check.

## For each slice
`SLICE` = the first slice in `outline.md` whose status is not `done`. Write it to `active.env`.
Stop after `MAX_SLICES_PER_RUN` (default 6) slices in this run with `RESULT: PAUSED` (nested mode only).

1. **Start.** Working tree clean apart from `.workflow/` (`git status --porcelain`); if not, ESCALATE
   (reason "dirty tree"). Record `Base SHA` (`git rev-parse HEAD`) in the slice block unless the slice
   is already `tests-locked` with one recorded.
2. **Build.** Launch `slice-builder` with a prompt that starts with the tag `[slice-builder]` (the hook
   uses it to recognise the builder if Cursor does not report the agent's name), then: the slice block verbatim, the binding design constraints
   verbatim (exact values), `WORK_DIR`, `Base SHA`, `SLICE`, and the paths of `build-slice.md`, `tdd.md`
   and `verification.md`. (Claude Code inline: follow `build-slice.md` yourself, see above.)
   - `RESULT: ESCALATE` -> delete `$WORK_DIR/.builder-escalated` and end the run with
     `RESULT: ESCALATE` and the builder's reason.
3. **Check, do not trust.** Run `TEST_CMD` yourself and read the counts. Run
   `git diff --name-only $LOCK_SHA -- <locked files>`: it must be empty. Red or changed -> launch the
   builder again with the output (this counts as a review round), or ESCALATE if the cap is reached.
   The hook counts failing build/test runs per slice (`$WORK_DIR/.stop-runs-<SLICE>`), across every
   builder you launch for it: if that count has reached `MAX_STOP_RUNS`, ESCALATE ("stop-hook cap")
   instead of launching another builder.
4. **Review.** Follow `review-loop.md`: size the slice, launch the planned `slice-reviewer`(s), and on
   FIX launch a fresh `slice-builder` scoped to the findings (fix round), up to `MAX_REVIEW_ROUNDS`.
   ESCALATE or the cap -> end the run with `RESULT: ESCALATE`.
5. **Accept.** Set the slice `Status: verifying`. Run `TEST_CMD` once more and save the output to
   `$WORK_DIR/acceptance-run.log`, starting with a header line
   `# <date time> HEAD=<git rev-parse HEAD> tree=<clean|dirty> cmd=<TEST_CMD>` and ending with `# exit <code>`
   (the verifier reads it). Then:
   - `AUTO_APPROVE=true` (the default), or `low-risk` for a slice with `Risk flag: low|med` and no
     hazard IDs: launch `acceptance-verifier` with the slice block, the binding constraints, `Base SHA`,
     `LOCK_SHA`, the locked files, the report path, the `TEST_CMD` you ran with its counts and the log
     path, and the review rounds used.
     - **APPROVE** -> step 6.
     - **FIX** -> one fix round as in step 4 (it counts toward `MAX_REVIEW_ROUNDS`), then step 5 again.
     - **ESCALATE** -> end the run with `RESULT: ESCALATE`, reason "acceptance verifier: <its reason>".
   - `AUTO_APPROVE=false`, or `low-risk` for a slice with `Risk flag: high` or hazard IDs: launch the
     `acceptance-verifier` as above (its verdict goes in the report to help the user), then set
     `Status: show-me` and end the run with `RESULT: SHOW-ME`; the user's chat shows the slice report and
     asks for approval (see the `/wf-build` skill). A FIX or ESCALATE verdict is handled first, as above.
6. **Commit.** `git add` the slice's files (never `.workflow/active.env`, logs or `.stop-runs`) and commit:
   ```
   feat(<SLICE>): <goal> [<req IDs>]

   Verified-by: acceptance-verifier (<model if known>)
   Verdict-report: <WORK_DIR>/slice-<SLICE>-report.md
   ```
   (`fix(...)` for a bug.) Fill the report's "Review and verdict" section and the slice block's
   `Verdict`, set `Status: done`, tick its acceptance criteria. Go to the next slice.

## After the last slice
Set `PHASE=pr` in `active.env`. Then run steps "Preconditions", "a" and "b" of the `wf-pr` skill (its
path was given to you) against the base branch you were given: the PR description and the branch review,
launching the `lens-reviewer`s and the `finding-verifier` yourself. Fix NIT and IMPORTANT findings by
launching a `slice-builder` (prompt tagged `[slice-builder]`) scoped to the findings verbatim (no locked test may change; it commits
nothing), then run `BUILD_CMD`, `TEST_CMD` and the CI checks yourself (no hook gates this phase) and
commit `fix(review): <what> [<req IDs>]`. A BLOCKER or the PR-fix cap ends the run with
`RESULT: ESCALATE`. Do not do its step c (the user's code read): that happens in the user's chat.

## Escalating
Triggers: `stop-hook cap`, `review-round cap`, `plan issue from review`, `acceptance verifier`,
`locked test wrong`, `locked tests edited`, `dirty tree`, `no subagents`, `PR-fix cap`,
`branch review BLOCKER`.
Before you return `RESULT: ESCALATE`: stop changing code, set the slice `Status: escalated`, append a
dated entry to `decisions.md` (trigger, slice, what was tried, the evidence) and leave the working tree
as it is. Do not revert anything: `/wf-escalate` proposes that to the user. Leave `PHASE=build`; the
user's chat sets `PHASE=escalated` when it runs `/wf-escalate`.

## Return
Write `$WORK_DIR/build-report.md` from `.workflow/kit/templates/build-report.md`, then end with exactly:
```
RESULT: DONE | PAUSED | SHOW-ME | ESCALATE
Report: <WORK_DIR>/build-report.md
Slices done this run: <list>
Escalation: <trigger> on <SLICE> - <one line>   (only for ESCALATE)
```
