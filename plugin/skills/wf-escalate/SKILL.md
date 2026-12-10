---
name: wf-escalate
description: Escalation path of the agentic workflow. Use when the user runs /wf-escalate, or when a loop limit is hit (stop-hook cap, review-round cap, PR-fix cap), a reviewer or the acceptance verifier reports a plan issue, a locked test looks wrong, a slice or PR orchestrator returns ESCALATE, merged slices fail their integration tests, or the user rejects work at show-me, branch review or code read. Stops work, proposes a revert the user must confirm, logs a dated decision, and routes back to brainstorm or plan.
---

# wf-escalate: stop, learn, re-route

Escalation is the normal, designed exit from a loop that is not converging. It is not a failure. Its job is
to stop the churn, keep what was learned, and send the work back to the person who owns the "what".

## 1. Stop
- Make no further changes to product code or tests from this point.
- Set `PHASE=escalated` in `.workflow/active.env` **first** (this silences the stop hook). Name this chat for this stage (rule: **Chat titles**).
- Read `active.env`, `outline.md` (the escalated slice's block: Base SHA, Lock SHA, Branch, status, review
  rounds), `decisions.md`, `$WORK_DIR/slices/<SLICE>.env` (its `WORKTREE`, `BRANCH`, `ESCALATION`) and its
  logs (`last-run-<SLICE>.log`, older kits `last-run.log`; `merge-<SLICE>.log` for an integration failure).
- **Where the slice lives.** Since v2 each slice is built on its own branch `wf/<work-item>/<SLICE>`. When
  its wave ended, `/wf-build` committed any unapproved work there as `wip(<SLICE>): ...`, removed the
  worktree and switched the main checkout back to the development branch (`DEV_BRANCH`). So the escalated
  slice is entirely on its branch, and `DEV_BRANCH` holds every slice merged so far: never reset or
  rewrite `DEV_BRANCH` to undo one slice.

## 2. State the trigger and the evidence
One of: `stop-hook cap` | `review-round cap` | `PR-fix cap` | `plan issue from review` | `locked test wrong`
| `acceptance verifier` | `locked tests edited` | `dirty tree` | `worktree setup` | `no subagents` | `integration failure` | `show-me` | `branch review BLOCKER` | `code read` | `other (user)`.
When `/wf-build` escalated, its trigger and evidence are in `$WORK_DIR/build-report.md`
("Needs you") and the dated `decisions.md` entry it wrote: start from those, and add to that entry in
step 4 rather than writing a second one.
Give the user, in under 15 lines: what was being attempted, what happened (failing test names and the key
error lines, open review findings, or the user's objection), what was tried in each run/round, and your
best reading of **why** it did not converge, separating evidence from opinion.

## 3. Propose how to undo the slice (the user confirms)
Show `git status --short` and `git log --oneline <Base SHA>..<BRANCH>` (and `git diff --stat <Base SHA>
<BRANCH>`). If a worktree for the slice is still registered (`git worktree list`, e.g. a run that stopped
mid-wave), show `git -C <WORKTREE> status --short` too. Then propose, without running, the smallest safe
option, for example:
- **Keep everything, change nothing** (route back with the branch as it is) - often right for `show-me`.
- **Set the slice aside** (the usual choice for an unmerged slice): `git branch -m <BRANCH>
  wf-backup/<work-item>/<SLICE>-<n>`. Nothing is deleted; `DEV_BRANCH` is untouched; a replanned slice
  starts again from it on a fresh branch. (A leftover worktree: commit its changes on the branch as
  `wip(...)` first, then `git worktree remove <WORKTREE>`.)
- **Integration failure** (the merge was aborted, nothing was committed): the slice branch is intact.
  Usually replan the slice (or its order), or rerun it alone after the others.
- **Undo a slice that was already merged:** `git revert -m 1 <merge sha>` on the development branch
  (keeps history; never `reset` the development branch).
- **Inline / older kits without a slice branch:** `git branch wf-backup/<slug>-<SLICE>` then
  `git reset --hard <Base SHA>`, only if nothing else was committed after the slice's Base SHA.
- **Undo already-shared commits:** `git revert <sha>...` (never rewrite pushed history).

Rules:
- **Never run a destructive git command** (`reset --hard`, `checkout -- .`, `restore`, `clean`,
  `branch -D`, `push --force`, `rebase`, `stash drop`) unless the user confirms that exact command in
  this conversation. Always offer a backup branch or stash first.
- Show the full command you will run; run only what was confirmed; show the result.
- Delete the hook's per-slice state for this slice: `$WORK_DIR/.stop-runs-<SLICE>`,
  `$WORK_DIR/.builder-escalated-<SLICE>` (older kits: `.builder-escalated`) and `last-run-<SLICE>.log`
  (they are local, not history), so a replanned slice starts fresh. Clear `WAVE` in active.env.
- If the locked tests themselves are reverted or set aside, remove the slice's `<SLICE>|...` lines from
  `locked-tests.txt` (an unmerged slice has none yet: its tests are in `slices/<SLICE>.locked`) and clear
  `LOCK_SHA` in active.env. Otherwise keep them: they still define done.
- If a reverted slice had lock overrides (its lines in `lock-overrides.txt`, third field), remove those
  lines too: the revert puts the earlier slice's tests back as they were locked.

## 4. Log the decision
Append to `$WORK_DIR/decisions.md`, using the template's fields:
```
## <YYYY-MM-DD> - Escalation: <SLICE or stage> - <trigger>
- Trigger: <trigger>
- Context: <slice, stage, runs/rounds used>
- What we learned: <facts with evidence: file:line, test output, findings>
- Decision: <what the user decided; revert option taken>
- Affected req / hazard IDs: <IDs>
- Route: /wf-brainstorm (rethink) | /wf-plan (replan)
```
Mark the slice `Status: escalated` in outline.md with a pointer to the entry, and set the outline's
`Status: draft` so `/wf-build` cannot resume until the replanned outline is approved again.

## 5. Route (the user decides)
Recommend one, with a one-line reason, and let the user choose:
- **Rethink -> brainstorm:** the design, an approach, a requirement or a hazard mitigation is wrong, or
  the fix keeps revealing new coupling. Set `PHASE=brainstorm`. Ask: "Continue with `/wf-brainstorm` now?"
- **Replan -> plan:** the design holds but a slice is too big, mis-ordered, has wrong acceptance criteria or
  a wrong locked test. Set `PHASE=plan`. Ask: "Continue with `/wf-plan` now?"
- **Spec is wrong:** suggest editing `spec.md` with the user first, then `/wf-brainstorm`.
If this chat is long, recommend a new chat for the next step, with its title (`<topic> · /wf-<next>`): the
reason is recorded in `decisions.md`.

## Never
- Keep coding "just to try one thing" after escalating.
- Edit a locked test to make a problem go away. (A lock override is a builder's recorded fix for a hard
  conflict between slices, never an escalation's.)
- Run destructive git without the user's explicit confirmation of that command.
- Push, merge or delete branches (rename a slice branch to `wf-backup/...` instead).

Safety rules for git adapted from obra/superpowers finishing-a-development-branch (MIT).
