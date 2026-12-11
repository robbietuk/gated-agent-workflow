# The quick lane: one small slice, two subagents

The agent running `/wf-build` (the user's chat) follows this file instead of `scheduler.md` when the work
item qualifies (below). It exists because the full lane costs the same fixed set of agents for a 20-line
UI tweak as for a feature slice: two orchestrators and three separate reviews of the same diff. The quick
lane keeps what makes the workflow safe (locked failing tests first, the stop hook, one independent
fresh-context check, the user's code read) and drops the rest.

```
this chat:  branch -> slice-builder (gated by the hook) -> slice-reviewer MODE=quick -> commit -> merge -> code read
```
Clean path: **2 subagents**, test runs: the hook's, the merged tree's (often reused), the code read's.

## When it applies
All of these hold, else use `scheduler.md` (the full lane):
- `QUICK_LANE` is `auto` (a missing key means `auto`), and this is Cursor or Claude Code with a Task tool.
- `TRACK=small`, or the outline has exactly one slice.
- The slice has no hazard IDs and `Risk flag` is `low` or `med`.
Say in one line which lane you chose and why ("Quick lane: small track, one slice, low risk").

## Steps
1. **Set up** as `scheduler.md` step 0 and step 2 for one slice, **inline**: branch
   `wf/<work-item>/S1` in the main checkout (`git switch -c`), no worktree, `WORKTREE` = the repo root.
   Write `slices/S1.env`; set `SLICE=S1`, `WAVE=` (empty) and `PHASE=build` in `active.env`. No baseline
   run if `REUSE_GREEN_RUNS` finds a green log for this tree (`scripts/green-run.sh`); otherwise run
   `TEST_CMD` once as the baseline.
2. **Build.** Launch one `slice-builder` exactly as `slice-loop.md` step 2 (prompt starts with
   `[slice-builder S1]`). The hook runs `BUILD_CMD`, `TEST_CMD` and `LINT_CMD` when it stops and sends it
   back on red. Keep the builder's agent ID: fix rounds resume it.
   Claude Code: build the slice yourself with `build-slice.md` (its hook gates this chat, not
   subagents), so the quick lane there has one subagent, the reviewer.
3. **Check, cheaply.** Run `bash <SKILL_DIR>/scripts/green-run.sh <repo> <WORK_DIR>/last-run-S1.log`.
   `REUSE` -> the hook's green run is this tree: use it as the evidence, do not run the suite again.
   `RUN` -> run `TEST_CMD` and `LINT_CMD` yourself into `acceptance-run-S1.log` (header as `slice-loop.md`
   step 5, plus a `# tree <hash>` line from the script's `TREE` output). Check locked tests as
   `slice-loop.md` step 3.
4. **Size it.** `git diff --shortstat <Base SHA>`: tier XS or S (`.workflow/kit/scaling.md`). Larger, or
   the diff touches anything `scaling.md` counts as high risk: switch to the full lane for review
   (`slice-loop.md` steps 4-5 from here, then `pr-stage.md`), and say so in one line.
5. **One review.** Launch one `slice-reviewer` with `MODE=quick` and the prompt from `review-loop.md`,
   adding the acceptance inputs (`acceptance-verifier.md` "Input": the log path and its counts) and
   `Lenses: all` (the branch-review lenses, briefly). It returns one verdict that stands for the slice
   review, the acceptance verdict and the branch review.
   - **APPROVE** -> step 6.
   - **FIX** (IMPORTANT/Critical code findings only; NITs and Minor go to the PR description) -> resume
     the same `slice-builder` (see "Fix rounds" in `review-loop.md`) with the findings verbatim, then
     resume the same reviewer with the fix diff for ADDRESSED / NOT ADDRESSED. Counts toward
     `MAX_REVIEW_ROUNDS`.
   - **ESCALATE**, or the cap -> `triage.md`, as in the full lane.
6. **Commit and merge** as `slice-loop.md` step 6 (trailer `Verified-by: slice-reviewer MODE=quick`),
   then `git switch <DEV_BRANCH>` and merge as `scheduler.md` step 4.4. The merge of a single slice
   branch whose base is `DEV_BRANCH`'s tip makes the same tree: run `green-run.sh` on the main checkout
   with the slice's green log first and reuse it on `REUSE`.
7. **PR description and CI.** Write `pr-description.md` (`wf-pr` step a) with "Review: quick lane, 1
   reviewer (MODE=quick), tier <XS|S>" and the parked NITs. Run the final CI per `FINAL_CI` (`wf-pr`
   "Final CI"). No lens reviewers and no `pr-orchestrator`: the quick review already read the whole
   branch, because the branch is this one slice.
8. **Report** in `build-report.md` (its "Cost" section too), then go to the user's code read
   (`wf-pr` step c) as for `DONE`.

## What it never drops
Locked failing tests before code, the stop hook and its caps, one fresh-context reviewer that did not
build the slice, evidence from this tree, the escalation path, and the user's code read.
