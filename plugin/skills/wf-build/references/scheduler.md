# The scheduler: waves of slices, one branch each, merged in order (Tier 0)

The agent running `/wf-build` (the user's chat) follows this file. It plans waves of slices that do not
depend on each other, gives each slice its own branch (and, in nested mode, its own git worktree),
launches one `slice-orchestrator` per slice, and merges the approved slice branches back into the
development branch in outline order. A slice that cannot share a wave runs as a wave of one, on the same
path, so serial and parallel slices leave the same history.

**Development branch** = the branch the work item is built on and the PR is opened from (the branch that
was checked out when `/wf-build` first ran; stored as `DEV_BRANCH` in `active.env`). Never the base branch.

The scheduler is the only writer of `outline.md`, `.workflow/active.env`, `locked-tests.txt`,
`lock-overrides.txt`, `decisions.md` and `build-report.md` during a build, and the only agent that merges.

## 0. Before the first wave
- `DEV_BRANCH`: if `active.env` has none, set it to `git branch --show-current` (refuse a detached HEAD or
  the base branch: ask the user to create a feature branch). Check it out if it is not.
- `git status --porcelain` on `DEV_BRANCH` must be empty apart from `.workflow/` and the worktree folder.
- Worktree folder: `WORKTREE_DIR` from config (default `.wf-worktrees`, inside the repo so it stays in
  Cursor's workspace). It must be git-ignored without dirtying the tree: if `git check-ignore -q
  <WORKTREE_DIR>` fails, add `<WORKTREE_DIR>/` to `$(git rev-parse --git-common-dir)/info/exclude` (not
  `.gitignore`) and tell the user. Worktrees exist only while their wave runs (step 4 removes them all before
  merging), so the merged test runs never see another slice's copy of the code. If the repo's own build or
  tests scan every folder (CMake `GLOB_RECURSE`, MSBuild default globs, jest) and a slice's run picks up
  another worktree's files, set `WORKTREE_DIR` to a folder outside the repo.
- Absolute paths: every prompt and state file uses absolute paths (`<repo>/<WORK_DIR>`, `<repo>/.workflow/kit/`,
  `<repo>/.workflow/config.env`, `<repo>/.workflow/ci-checks.md`): worktrees hold only tracked files.
- `mkdir -p $WORK_DIR/slices`.

## 1. Pick the next wave
First, merge any slice left `approved` by an earlier run (step 4.4), in outline order.
Candidates: slices in `outline.md` that are `todo`, `tests-locked` or `resume` (escalation triage said
RESUME: carry on with the work already on its branch, `triage.md`), in outline order. Stop picking at the
first that is `escalated` or `show-me` (that slice needs the user first; `/wf-plan` sets a replanned
slice back to `todo`).

A wave never has more than `MAX_PARALLEL_SLICES` slices, and has fewer than `MAX_CONCURRENT_AGENTS`
(each slice-orchestrator holds a slot too). Parallel is off (every wave is one slice) when `PARALLEL_SLICES=off`, `BUILD_MODE=inline`, in Claude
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
  delete it: regulated history keeps the abandoned lock commit). If an old worktree for the slice is
  still registered (`git worktree list`), remove it first (`git worktree remove`; its work is on the
  renamed branch).
- **Nested mode:** `git worktree add <repo>/<WORKTREE_DIR>/<work-item>/<SLICE> -b wf/<work-item>/<SLICE> <Base SHA>`.
  **Inline mode and Claude Code** (one slice at a time, no worktree): `git switch -c wf/<work-item>/<SLICE>`
  in the main checkout; `WORKTREE` = the repo root.
- **Tests-locked slice** (from `/wf-debug`): its lock commit is already on `DEV_BRANCH`; take `LOCK_SHA`
  from the slice block.
- **Resumed slice** (`Status: resume`, after an escalation-triage RESUME): do **not** rename its branch or
  start from the new `HEAD`; the work so far (including its `wip(...)` commit) is kept and built on.
  Nested: `git worktree add <repo>/<WORKTREE_DIR>/<work-item>/<SLICE> wf/<work-item>/<SLICE>` (the existing
  branch). Inline and Claude Code: `git switch wf/<work-item>/<SLICE>`. Keep the slice's `BASE_SHA` and
  `LOCK_SHA` from its old state file, and keep `slices/<SLICE>.locked` and `slices/<SLICE>.overrides`. If the
  triage said `Update branch: yes`, add `UPDATE_FROM=<DEV_BRANCH>` to the state file and the prompt: the
  resumed builder merges it into the slice branch and resolves any conflict in the worktree. Write the
  state file as below with `RESUME=yes`, `STATUS=implementing` and the old SHAs, and delete only the hook's
  `.stop-runs-<SLICE>`, `.builder-escalated-<SLICE>` and `last-run-<SLICE>.log`.
- **State file** `$WORK_DIR/slices/<SLICE>.env` (overwrite):
  ```
  WORKTREE=<absolute path>
  BRANCH=wf/<work-item>/<SLICE>
  BASE_SHA=<sha>
  LOCK_SHA=<sha or empty>
  STATUS=todo
  ```
- Delete stale per-slice files (not for a resumed slice, above): `.stop-runs-<SLICE>`,
  `.builder-escalated-<SLICE>`, `last-run-<SLICE>.log`, `slices/<SLICE>.locked`, `slices/<SLICE>.overrides`.
Then set in `active.env`: `WAVE=<S2,S3>` (the hook fails closed on an untagged builder while `WAVE` is
set), `SLICE=<first slice of the wave>`, `LOCK_SHA=<that slice's Lock SHA, or empty>` (the Claude Code
hook reads it), and `PHASE=build`.

## 3. Launch the wave
- **Nested, wave of one:** run `slice-loop.md` yourself for the slice, in its worktree, as in inline mode
  (an orchestrator for one slice only adds a context that re-reads everything). Its builders, reviewers
  and verifier are still subagents; `REVIEW_BUDGET` is `MAX_CONCURRENT_AGENTS - 1`.
- **Nested, wave of two or more:** launch one `slice-orchestrator` per slice **in a single message** (foreground, so the hook's
  `subagentStop` fires for their builders), each with the prompt below. `REVIEW_BUDGET` =
  (`MAX_CONCURRENT_AGENTS` minus the slices in the wave) divided by the slices in the wave, at least 1
  (the orchestrators hold slots too: 4 agents and 2 slices give each slice 1 reviewer at a time; a wave
  of one gets 3).
- **Inline / Claude Code:** run `slice-loop.md` yourself for the one slice (Claude Code also follows
  `build-slice.md` itself).
```
Run the slice loop for slice <SLICE> of work item <WORK_DIR abs>.
Follow <SKILL_DIR>/references/slice-loop.md exactly. You MUST launch subagents (Task tool) for every
build, review and acceptance step. Work only in WORKTREE.
SLICE=<S> WORKTREE=<abs> BRANCH=<wf/...> BASE_SHA=<sha> LOCK_SHA=<sha or empty> REVIEW_BUDGET=<n> RESUME=<yes|no> UPDATE_FROM=<DEV_BRANCH or empty>
State file: <WORK_DIR abs>/slices/<S>.env   Report: <WORK_DIR abs>/slice-<S>-report.md
Kit: <repo>/.workflow/kit/   Config: <repo>/.workflow/config.env   CI checks: <repo>/.workflow/ci-checks.md
Builder steps: <SKILL_DIR>/references/build-slice.md (also review-loop.md, tdd.md, verification.md)
Green-run check: <SKILL_DIR>/scripts/green-run.sh
Settings: BUILD_CMD=<...> TEST_CMD=<...> LINT_CMD=<...> WORKTREE_SETUP_CMD=<...> AUTO_APPROVE=<...>
REUSE_GREEN_RUNS=<...> NIT_POLICY=<...>
MAX_STOP_RUNS=<...> MAX_REVIEW_ROUNDS=<...>
Slice block (verbatim):
<paste>
Binding constraints (verbatim):
<paste>
Triage guidance (verbatim: the slice's `Triage <n>:` and `User guidance:` notes and the latest triage's
builder guidance, only when this slice is resumed or rebuilt after an escalation; pass it to every builder):
<paste or "none">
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
     `PHASE` still `build`) for the change, then a `slice-reviewer` (`MODE=light`, the change's diff) and
     the `acceptance-verifier` again, as in `slice-loop.md` steps 4-5, then show again.
   - Not what they meant -> leave it for `/wf-escalate` (reason "show-me").
3. **Close the worktrees.** For every slice of the wave that is not APPROVED (escalated, or "not what
   they meant"), save its state on its own branch so nothing is lost and no worktree is left behind:
   `git -C <WORKTREE> add -A -- . ':!.workflow'` and `git -C <WORKTREE> commit -m "wip(<SLICE>): not
   approved, kept for /wf-escalate [no review]"` (skip if clean). Then remove every worktree of the wave
   (`git worktree remove <WORKTREE>`; approved slices' work is already committed on their branches).
   Inline and Claude Code: the same commit on the slice branch, then `git switch <DEV_BRANCH>`.
   `wip(...)` commits are never merged.
4. **Merge** every APPROVED slice of the wave, in outline order, into `DEV_BRANCH` (in the main
   checkout), even if another slice of the wave escalated (they are independent by construction):
   ```
   git merge --no-ff --no-commit wf/<work-item>/<SLICE>
   ```
   - **Conflict:** `git merge --abort` (nothing is lost: the slice's work stays on its branch). The slice
     escalates with trigger `merge conflict` (name the conflicting files and the slices merged before it);
     `triage.md` normally resumes it with `Update branch: yes`, so its builder merges `DEV_BRANCH` into the
     slice branch and resolves the conflict in its worktree, under review. Later slices of the wave still
     merge.
   - **Clean:** if `REUSE_GREEN_RUNS` is not `false`, run `bash <SKILL_DIR>/scripts/green-run.sh <repo>
     <WORK_DIR>/acceptance-run-<SLICE>.log <WORK_DIR>/last-run-<SLICE>.log`: `REUSE` (the merged tree has
     the same files as the slice's green run, the usual case for the first slice of a wave) -> copy that
     log to `merge-<SLICE>.log` with a `# reused <log>` line and skip the build and test run (the
     locked-test check below still runs). Otherwise run `BUILD_CMD`,
     `TEST_CMD`, `LINT_CMD` and the locked-test check (see `locked-tests.txt` below; the
     slice being merged may change only the files in its `slices/<SLICE>.overrides`) on the merged tree, saving the output to
     `$WORK_DIR/merge-<SLICE>.log` with a header `# <date> HEAD=<sha> merging <branch> cmd=<...>`, a
     `# tree <hash>` line (the script's `TREE` output) and `# exit <code>`. Never `CI_CMD` here.
     - Green -> commit the merge:
       ```
       merge(<SLICE>): <goal> [<req IDs>]

       Verified-by: acceptance-verifier (<model>), verified tree committed as <FEAT_SHA>   (or Approved-by: <user>)
       Integration-tests: <TEST_CMD> -> <counts> on the merged tree (tests only; no second review)
       Integration-log: <WORK_DIR>/merge-<SLICE>.log
       Lock-overrides: <path (locked by <slice>), ... | none>
       ```
       Append the slice's locked test paths to `locked-tests.txt` as `<SLICE>|<path>` lines (from
       `slices/<SLICE>.locked`). For each line of `slices/<SLICE>.overrides`, append
       `<path>|<owning slice>|<SLICE>|<OVERRIDE_SHA>|<why>` to `lock-overrides.txt` and write a dated
       `decisions.md` entry (trigger `lock override`: the file, both slices, why, decided by the builder,
       checked by the slice review and the acceptance verifier; the branch review checks it again). Set
       the slice `Status: done`, fill `Merge SHA`, tick its acceptance
       criteria, and add the "Merged" line to its report. Keep the branch: it is merged, and the history
       shows the slice as one unit.
     - Red -> `git merge --abort` (nothing was committed, `DEV_BRANCH` is unchanged). The slices are not
       independent after all. The slice escalates with trigger `integration failure` (name the slices
       merged before it and the failing tests, and whether they are another slice's locked tests).
       `triage.md` normally resumes it with `Update branch: yes`: its builder brings in `DEV_BRANCH`, sees
       those locked tests and fixes the code, or overrides one on a hard conflict with a note. Its work is
       kept, never rebuilt from scratch. Later
       approved slices of the wave still try to merge.
5. **Escalated slices** (`RESULT: ESCALATE`, "not what they meant", or an integration failure): once the
   approved slices are merged, follow `triage.md`. An `escalation-triage` subagent decides for each
   one: **RESUME** keeps the slice's work and sets it to `resume` (a targeted fix on the same branch);
   **REPLAN** applies a minor plan edit logged in `decisions.md` and sets it to `resume`, or to `todo`
   only when the triage found the implementation poorly designed and the replan restarts it; either way
   the build carries on with the next wave without the user; **STOP** writes the
   escalation brief into `build-report.md` "Needs you", sets the slice `Status: escalated`, keeps its
   branch, clears `WAVE` and ends the run with `RESULT: ESCALATE`. On a STOP do not start another wave.
6. Clear `WAVE` in `active.env`. Next wave (step 1).

**`locked-tests.txt`**: lines `<SLICE>|<path>` (older kits: a bare `<path>`, owned by the `LOCK_SHA` in
`active.env`). To check that no locked test changed, for each slice compare its own files against its own
Lock SHA: `git diff --name-only <Lock SHA of S> -- <paths of S>` must be empty. A path in
`lock-overrides.txt` is compared against its latest override commit instead (the override re-locks it):
`git diff --name-only <OVERRIDE_SHA> -- <path>` must be empty.

**`lock-overrides.txt`**: lines `<path>|<owning slice>|<overriding slice>|<OVERRIDE_SHA>|<why>`, appended
when the overriding slice merges. Read by the locked-test checks and the branch review, and listed in the
PR description. `/wf-escalate` removes a line only when the user reverts that slice.

## 5. After the last wave: the PR stage
Set `PHASE=pr` and clear `SLICE`. Nested: launch one `pr-orchestrator` subagent (foreground) with the
paths of `pr-stage.md` and the `wf-pr` skill, `WORK_DIR`, the base branch and the settings; it returns
`RESULT: DONE | ESCALATE`. Inline: follow `pr-stage.md` yourself. On `RESULT: ESCALATE` follow `triage.md` for the PR stage: a
RESUME or REPLAN keeps the build going without the user; a STOP ends the run with `RESULT: ESCALATE`.

## 6. Build report
Write `$WORK_DIR/build-report.md` from `.workflow/kit/templates/build-report.md` (waves, slices, merges,
lock overrides, anything that needs the user) and end the run with one of: `DONE` (every slice merged and the branch
review has run), `PAUSED`, `ESCALATE`. The `/wf-build` skill says what to do with each.
