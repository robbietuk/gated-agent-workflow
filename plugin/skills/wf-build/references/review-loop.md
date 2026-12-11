# Slice review loop (slice-loop.md step 4). Re-read before every fix round.

The slice-orchestrator dispatches the reviewers and a fresh `slice-builder` does each fix (Claude Code: the
chat does the fixes itself). Run at most `REVIEW_BUDGET` reviewers at once; if the tier asks for more, run
them in a second round. Every reviewer works read-only in the slice's `WORKTREE`.

## Dispatch
Invoke `slice-reviewer` with a self-contained prompt (it has a fresh context and cannot see this chat). The
number of reviewers and their `MODE` come from the tier you picked (`.workflow/kit/scaling.md` section 3;
`MODE=quick` in the quick lane, `quick-lane.md`):
```
MODE=<light | full | spec | quality | quick>
Lenses: <all | none>   (all: one-slice work item or quick lane, this review is also the branch review)
Review slice <SLICE> of work item <WORK_DIR>.
Slice block (verbatim from outline.md):
<paste>
Binding constraints from design.md / spec.md (verbatim; exact values):
<paste>
WORKTREE=<absolute path; run every git command there>
BASE_SHA=<Base SHA>   HEAD=working tree   LOCK_SHA=<LOCK_SHA>
Locked tests: <paths from locked-tests.txt and slices/<SLICE>.locked>
Lock overrides: <lines of slices/<SLICE>.overrides, or "none">
Implementer summary: <one paragraph; what changed, any doubts>
Latest test run: <command> -> <counts>; full log at <WORK_DIR>/last-run-<SLICE>.log
Static analysis: LINT_CMD=<...> -> <result>   (green: do not report what it checks: format, lint, types)
CI checks list: .workflow/ci-checks.md (the full CI runs at the PR stage, not now)
Quick mode only - acceptance evidence: test log <WORK_DIR>/acceptance-run-<SLICE>.log, counts <...>, review rounds used <n>
```
Do not pre-judge findings ("do not flag X", "at most Minor"). Do not ask it to re-run the suite.

## Handle the verdict
- **APPROVED** -> acceptance (slice-loop.md step 5).
- **FIX** -> one fix round:
  1. Increment `REVIEW_ROUNDS=n/<MAX_REVIEW_ROUNDS>` in `slices/<SLICE>.env` **before** fixing.
  2. Fix every Critical and Important **code** finding through the builder (see "Fix rounds" below).
     Minor -> slice `Notes` (they go to the PR description, not into a fix round).
  3. Check the result with `green-run.sh` against the hook's log (reuse a green run of this tree), or run
     the focused tests, `TEST_CMD` and `LINT_CMD` yourself; keep the output.
  4. Re-review: **resume** the reviewer that raised the findings, or if that is not possible dispatch a
     fresh `slice-reviewer` (`MODE=light` unless the fix diff is itself tier S or larger), scoped: the
     original findings list, the slice block, and the fix diff (`git diff` since the last review). It
     answers ADDRESSED / NOT ADDRESSED per finding and flags new breakage in the fix diff only.
- **ESCALATE** (any finding of kind *plan*: the outline, design, an acceptance criterion or a locked test is
  wrong or contradictory) -> escalate now. Do not count it as a round and do not try to fix it.

## Fix rounds: resume, do not respawn
A new builder re-reads the references, the slice and the code it already knew; a resumed one does not.
- **Resume** the slice's `slice-builder` by the agent ID its first run returned (Cursor: ask the Task tool
  to resume that agent). The message starts with `[slice-builder <SLICE>]` (the stop hook reads the slice
  from it), then `Fix round <n>/<MAX_REVIEW_ROUNDS>`, the findings verbatim and "fix only these, then
  stop". The hook gates it again when it stops.
- **Fresh builder** (prompt as `slice-loop.md` step 2, plus the findings and the path of
  `build-slice.md`) only when: resuming is not available or fails, the hook says it cannot identify the
  slice, the slice is resumed after triage (`resume.md`), or the builder's context is past about 70% full.
- Say which in the slice report ("fix round 1: builder resumed").
- Claude Code: the chat fixes the code itself (its subagents cannot be gated).

## The cap
After `MAX_REVIEW_ROUNDS` (default 3) fix rounds with Critical/Important findings still open, stop.
Escalate with reason "review-round cap", listing open findings and what each round tried.
Past the cap, more rounds do not converge: the failure is structural.

## Disagreeing with a finding
If you believe a finding is wrong, do not silently drop it. Say why with evidence (code, test) in the
next re-review prompt, and let the reviewer rule. If still disputed at acceptance, give both sides to the acceptance verifier (or the user at a show-me).

## Rationalizations to reject
| Excuse | Reality |
|---|---|
| "Close enough on spec compliance" | Spec gaps mean not done. Fix or escalate. |
| "The fix was tiny, skip the re-review" | Unreviewed fixes are how regressions land. |
| "One more round will do it" | The cap is the cap. Escalate. |
| "I'll fix the outline myself so the finding goes away" | That is a plan change: `/wf-escalate`. |
