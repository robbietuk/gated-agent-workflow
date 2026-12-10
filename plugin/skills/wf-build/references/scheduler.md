# The scheduler: waves of slices, one branch each, merged in order (Tier 0)

The agent running `/wf-build` (the user's chat) follows this file. It plans waves of slices that do not
depend on each other, gives each slice its own branch (and, in nested mode, its own git worktree),
launches one `slice-orchestrator` per slice, and merges the approved slice branches back into the
development branch in outline order. A slice that cannot share a wave runs as a wave of one, on the same
path, so serial and parallel slices leave the same history.

**Development branch** = the branch the work item is built on and the PR is opened from (the branch that
was checked out when `/wf-build` first ran; stored as `DEV_BRANCH` in `active.env`). Never the base branch.

The scheduler is the only writer of `outline.md`, `.workflow/active.env`, `locked-tests.txt`,
`decisions.md` and `build-report.md` during a build, and the only agent that merges.

## 0. Before the first wave
- `DEV_BRANCH`: if `active.env` has none, set it to `git branch --show-current` (refuse a detached HEAD or
  the base branch: ask the user to create a feature branch). Check it out if it is not.
- `git status --porcelain` on `DEV_BRANCH` must be empty apart from `.workflow/` and the worktree folder.
- Worktree folder: `WORKTREE_DIR` from config (default `.wf-worktrees`, inside the repo so it stays in
  Cursor's workspace). It must be git-ignored: if `git check-ignore -q <WORKTREE_DIR>` fails, append
  `<WORKTREE_DIR>/` to `.gitignore`, tell the user, and commit nothing else with it.
- Absolute paths: every prompt and state file uses absolute paths (`<repo>/<WORK_DIR>`, `<repo>/.workflow/kit/`,
  `<repo>/.workflow/config.env`, `<repo>/.workflow/ci-checks.md`): worktrees hold only tracked files.
- `mkdir -p $WORK_DIR/slices`.

## 1. Pick the next wave
Candidates: slices in `outline.md` that are `todo` or `tests-locked`, in outline order. Stop picking at the
first that is `escalated` or `show-me` (that slice needs the user first).

Parallel is off (every wave is one slice) when `PARALLEL_SLICES=off`, `BUILD_MODE=inline`, in Claude
Code, or when the outline has no approved `Waves:` line. Otherwise a wave is the first candidate plus the
next candidates, up to `MAX_PARALLEL_SLICES`, where every slice in the wave:
1. is in the **same approved wave** on the outline's `Waves:` line (the scheduler may run an approved wave
   or part of it, never a wider grouping than the user approved);
2. has every slice in its `Depends on` already `done` (merged), not just in this wave;
3. shares no path in `Files likely touched` with any other slice in the wave, and lists no folder, glob or
   "TBD";
4. touches no path in `PARALLEL_SHARED_FILES` (build files, project files, lock files, generated code);
5. has `Risk flag: low|med` and no hazard IDs (unless `PARALLEL_HIGH_RISK=true`).
A slice that fails a check waits for a later wave. The first candidate always runs, alone if need be.

Stop with `RESULT: PAUSED` instead of starting a wave if this run has already finished
`MAX_SLICES_PER_RUN` slices (counted at wave boundaries).

## 2. Set up each slice of the wave
For each slice, from `DEV_BRANCH`'s current `HEAD` (`Base SHA`; the same for every slice of the wave):
- **Branch** `wf/<work-item>/<SLICE>` (`<work-item>` = the `WORK_DIR` folder name). If that branch
  already exists from an earlier attempt, rename it first to `wf-backup/<work-item>/<SLICE>-<n>` (never
  delete it: regulated history keeps the abandoned lock commit).
- **Nested mode:** `git worktree add <repo>/<WORKTREE_DIR>/<work-item>/<SLICE> -b wf/<work-item>/<SLICE> <Base SHA>`.
  **Inline mode and Claude Code** (one slice at a time, no worktree): `git switch -c wf/<work-item>/<SLICE>`
  in the main checkout; `WORKTREE` = the repo root.
- **Tests-locked slice** (from `/wf-debug`): its lock commit is already on `DEV_BRANCH`; take `LOCK_SHA`
  from the slice block.
- **State file** `$WORK_DIR/slices/<SLICE>.env` (overwrite):
  ```
  WORKTREE=<absolute path>
  BRANCH=wf/<work-item>/<SLICE>
  BASE_SHA=<sha>
  LOCK_SHA=<sha or empty>
  STATUS=todo
  ```
- Delete stale per-slice hook files: `.stop-runs-<SLICE>`, `.builder-escalated-<SLICE>`,
  `last-run-<SLICE>.log`.
Then set `WAVE=<S2,S3>` and `SLICE=<first slice of the wave>` in `active.env` (the hook fails closed on
an untagged builder while `WAVE` is set), and `PHASE=build`.

## 3. Launch the wave
- **Nested:** launch one `slice-orchestrator` per slice **in a single message** (foreground, so the hook's
  `subagentStop` fires for their builders), each with the prompt below. `REVIEW_BUDGET` =
  `MAX_CONCURRENT_AGENTS` divided by the number of slices in the wave, at least 1.
- **Inline / Claude Code:** run `slice-loop.md` yourself for the one slice (Claude Code also follows
  `build-slice.md` itself).
```
Run the slice loop for slice <SLICE> of work item <WORK_DIR abs>.
Follow <SKILL_DIR>/references/slice-loop.md exactly. You MUST launch subagents (Task tool) for every
build, review and acceptance step. Work only in WORKTREE.
SLICE=<S> WORKTREE=<abs> BRANCH=<wf/...> BASE_SHA=<sha> LOCK_SHA=<sha or empty> REVIEW_BUDGET=<n>
State file: <WORK_DIR abs>/slices/<S>.env   Report: <WORK_DIR abs>/slice-<S>-report.md
Kit: <repo>/.workflow/kit/   Config: <repo>/.workflow/config.env   CI checks: <repo>/.workflow/ci-checks.md
Builder steps: <SKILL_DIR>/references/build-slice.md (also review-loop.md, tdd.md, verification.md)
Settings: BUILD_CMD=<...> TEST_CMD=<...> CI_CMD=<...> WORKTREE_SETUP_CMD=<...> AUTO_APPROVE=<...>
MAX_STOP_RUNS=<...> MAX_REVIEW_ROUNDS=<...>
Slice block (verbatim):
<paste>
Binding constraints (verbatim):
<paste>
Return only the RESULT block from slice-loop.md.
```
Wait for every slice-orchestrator. Do not interrupt them (a message to this chat can cancel subagents).

## 4. End of the wave: sync, then merge in outline order
1. **Sync** each slice's state file into its block in `outline.md` (`Status`, `Review rounds`, `Base SHA`,
   `Lock SHA`, `Branch`, `Verdict`).
2. **Show-me slices** (`RESULT: SHOW-ME`), in outline order: show the slice report with the verifier's
   verdict and ask the user: approve, change something small, or not what they meant.
   - Approve -> commit in its worktree as in `slice-loop.md` step 6 with `Approved-by: <user>` added, then
     treat it as APPROVED below.
   - Small change -> launch a `slice-builder` (prompt tagged `[slice-builder <SLICE>]`, with `WORKTREE`,
     `PHASE` still `build`) for the change, then show again.
   - Not what they meant -> leave it for `/wf-escalate` (reason "show-me").
3. **Merge** each APPROVED slice, in outline order, into `DEV_BRANCH` (in the main checkout; inline
   and Claude Code: `git switch <DEV_BRANCH>` first):
   ```
   git merge --no-ff --no-commit wf/<work-item>/<SLICE>
   ```
   - **Conflict:** `git merge --abort`. Set the slice back to `todo` with a note (its branch is renamed to
     `wf-backup/...` when it reruns from the new `HEAD`). Later slices of the wave still merge.
   - **Clean:** run `BUILD_CMD`, `TEST_CMD` and the locked-test check (each slice's files against its own
     Lock SHA, see `locked-tests.txt` below) on the merged tree, saving the output to
     `$WORK_DIR/merge-<SLICE>.log` with a header `# <date> HEAD=<sha> merging <branch> cmd=<...>` and
     `# exit <code>`.
     - Green -> commit the merge:
       ```
       merge(<SLICE>): <goal> [<req IDs>]

       Verified-by: acceptance-verifier (<model>) on <FEAT_SHA>   (or Approved-by: <user>)
       Integration-tests: <TEST_CMD> -> <counts> on the merged tree (tests only; no second review)
       Integration-log: <WORK_DIR>/merge-<SLICE>.log
       ```
       Append the slice's locked test paths to `locked-tests.txt` as `<SLICE>|<path>` lines (from
       `slices/<SLICE>.locked`), set the slice `Status: done`, fill `Merge SHA`, tick its acceptance
       criteria, and add the "Merged" line to its report. Remove its worktree (`git worktree remove`).
       Keep the branch: it is merged, and the history shows the slice as one unit.
     - Red -> `git merge --abort` (nothing was committed, `DEV_BRANCH` is unchanged). The slices are not
       independent after all: end the run with `RESULT: ESCALATE`, trigger `integration failure`, naming
       the slice, the slices merged before it and the failing tests.
4. **Escalated slices** (`RESULT: ESCALATE` or an integration failure): after merging the approved slices
   that come before them, write the dated `decisions.md` entry (trigger, slice, what was tried, evidence),
   set the slice `Status: escalated`, leave its worktree and branch untouched, clear `WAVE`, and end the
   run with `RESULT: ESCALATE`. Do not start another wave.
5. Clear `WAVE` in `active.env`. Next wave (step 1).

**`locked-tests.txt`**: lines `<SLICE>|<path>` (older kits: a bare `<path>`, owned by the `LOCK_SHA` in
`active.env`). To check that no locked test changed, for each slice compare its own files against its own
Lock SHA: `git diff --name-only <Lock SHA of S> -- <paths of S>` must be empty.

## 5. After the last wave: the PR stage
Set `PHASE=pr` and clear `SLICE`. Nested: launch one `pr-orchestrator` subagent (foreground) with the
paths of `pr-stage.md` and the `wf-pr` skill, `WORK_DIR`, the base branch and the settings; it returns
`RESULT: DONE | ESCALATE`. Inline: follow `pr-stage.md` yourself.

## 6. Build report
Write `$WORK_DIR/build-report.md` from `.workflow/kit/templates/build-report.md` (waves, slices, merges,
anything that needs the user) and end the run with one of: `DONE` (every slice merged and the branch
review has run), `PAUSED`, `ESCALATE`. The `/wf-build` skill says what to do with each.
