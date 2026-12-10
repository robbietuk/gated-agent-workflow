---
name: wf-escalate
description: Escalation path of the agentic workflow. Use when the user runs /wf-escalate, or when a loop limit is hit (stop-hook cap, review-round cap, PR-fix cap), a reviewer or the acceptance verifier reports a plan issue, a locked test looks wrong, a slice or PR orchestrator returns ESCALATE, merged slices fail their integration tests, or the user rejects work at show-me, branch review or code read. In /wf-build it runs only after the escalation-triage subagent said STOP and the user answered the escalation brief. Stops work, proposes a revert the user must confirm, logs a dated decision, and routes back to brainstorm or plan.
---

# wf-escalate: stop, learn, re-route

Escalation is the normal, designed exit from a loop that is not converging. It is not a failure. Its job is
to stop the churn, keep what was learned, and send the work back to the person who owns the "what".

Inside `/wf-build`, most escalations never reach this skill: an `escalation-triage` subagent first decides
whether the agents can resume the slice with a targeted fix or make a minor replan that keeps every goal
(`wf-build/references/triage.md`). This skill runs when triage said STOP (or the trigger needs a person),
the user has read the escalation brief and answered it, or the user ran `/wf-escalate` themselves.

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
| `acceptance verifier` | `locked tests edited` | `same failure` | `merge conflict` | `dirty tree` | `worktree setup` | `no subagents` | `integration failure` | `show-me` | `branch review BLOCKER` | `code read` | `other (user)`.
- **From `/wf-build`**: the escalation brief is in `$WORK_DIR/build-report.md` ("Needs you") and the
  dated `decisions.md` entry already exists. The user has seen the brief. If they already picked an
  option, do not repeat the brief: say in one line which option you are carrying out, then go to step 3.
  If they have not, show the brief and ask its question first. Add to that entry in step 4 rather than
  writing a second one.
- **Run directly by the user** (or no brief exists): write the brief yourself, in this shape, under 15
  lines, evidence before opinion, then ask its question and wait:
  ```
  Question: <the one question the user must answer>?
  What stopped: <slice and goal> at <stage>, trigger <trigger>
  What happened: <failing test names and key error lines, open findings, or the user's objection>
  Already tried: <each run/round, and any triage RESUME/REPLAN>
  Why it did not converge: <your reading, marked as opinion>
  Options:
    1. <option> (recommended) - <what happens next, and the /wf-* command it leads to>
    2. <option> - <what happens next>
  Reply with an option number.
  ```
The options are the routes of step 5 (rethink, replan, spec change), plus "resume the slice" (keep its
work and carry on, with the user's hint) when the user believes it is close: say which you recommend and why in one line.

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
- Triage: <RESUME | REPLAN | STOP | not run (<why>)>
- Decision: <option the user picked, in their words; revert option taken>
- Affected req / hazard IDs: <IDs>
- Route: /wf-brainstorm (rethink) | /wf-plan (replan)
```
Mark the slice `Status: escalated` in outline.md with a pointer to the entry, and set the outline's
`Status: draft` so `/wf-build` cannot resume until the replanned outline is approved again (not for
"resume", below).

## 5. Route (the user decides)
Carry out the option the user picked from the brief. If they have not picked one, recommend one with a
one-line reason and let them choose:
- **Resume:** the plan holds and the user thinks the slice is close (optionally with their hint, which
  goes into the slice's `Notes` as `User guidance: ...` and is passed to the builder like triage
  guidance). Skip step 3 (keep the branch and its work), set the slice `Status: resume`, keep the outline
  `approved`, set `PHASE=build`. Ask:
  "Continue with `/wf-build` now?"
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
