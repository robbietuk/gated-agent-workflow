---
name: wf-escalate
description: Carries out the user's answer to a workflow brief (resume, replan, rethink or change the spec) without losing work. Use when the user answers a /wf-build or /wf-pr brief (an option number or their own words), runs /wf-escalate, or rejects work at the code read.
---

# wf-escalate: carry out the user's answer

`wf.sh brief` already stopped the work, kept everything on a `wf-backup/...` branch, set
`PHASE=escalated` (the stop hook is silent) and wrote the brief into `decisions.md`. This skill carries out
what the user picked. It never decides for them: when their intent is unclear, ask one question.

`<WF>` is `bash <wf-build skill folder>/scripts/wf.sh` (copy install: `.cursor/skills/wf-build/scripts/wf.sh`).

## 1. Read
- `<WF> state`, the last `Brief:` entry in `$WORK_DIR/decisions.md`, and the slice's gate log it names.
  Name this chat for this stage (rule: **Chat titles**).
- **No brief yet** (the user ran `/wf-escalate` themselves, or rejected the code read): set
  `PHASE=escalated` and run `<WF> brief <S|PR> "<reason>"`, fill its fields as `/wf-build` says (**Stop
  and brief**: what was done and tried, the blocker and why, the decision and 3 options, one recommended),
  check with `<WF> unfilled brief`, show it and stop.
- **Brief shown, no answer yet**: show it again in full (not a summary: the user may be coming back cold)
  and stop.
- **The answer**: an option number, or the user's own instruction. Their own words are a valid answer:
  map them to the route below that fits. Only when it is unclear what they want, ask one question.

## 2. Carry out the answer (say in one line which route, and why it fits their words)
- **Resume** (the plan holds; the slice is close, maybe with the user's hint): add the hint to the slice
  block as `- **Notes:** User guidance: ...`, keep the outline approved, set `PHASE=build`, then "Continue
  with `/wf-build` now?". `slice-start` resumes the slice with its work in place and a fresh budget.
- **Replan -> `/wf-plan`** (the design holds; a slice is too big, mis-ordered, has a wrong criterion or a
  wrong locked test): set the outline `Status: draft` and `PHASE=plan`. To restart a slice from its base,
  propose the exact commands (below) and run them only once the user confirms them.
- **Rethink -> `/wf-brainstorm`** (the design, a requirement or a hazard mitigation is wrong): set
  `PHASE=brainstorm`. The locked tests and the backup branch stay.
- **Spec is wrong**: edit `spec.md` with the user, then `/wf-brainstorm`.

## 3. Undo only what the user confirms
Nothing is thrown away: the brief's `wf-backup/...` branch already holds the slice's work, committed or not.
To restart an unfinished slice, propose, show and run only on the user's confirmation of the exact
commands:
- `git stash push -u -m "wf: <S> before restart"` (the tree), then `git reset --hard <BASE_SHA>` only if no
  slice was committed after it (`git log --oneline <BASE_SHA>..HEAD` shows only this slice's commits).
- A slice already committed: `git revert <its commit>` (never rewrite history).
- Then delete `$WORK_DIR/slices/<S>.env` and the slice's `<S>|...` lines in `locked-tests.txt` if its tests
  were reverted, and set its outline `Status: todo`.
Never run `reset --hard`, `clean`, `checkout -- .`, `branch -D`, `stash drop`, `rebase` or a force push
without that confirmation.

## 4. Log and route
Fill the brief entry's `Decision:` line with the option the user picked or their own instruction, in their
words, and what was undone (or "nothing"). The closing summary of `/wf-pr` lists it. Plan changes from here
are signed off at the `/wf-pr` code read. If this chat is long, recommend a new chat named `<topic> · /wf-<next>`.

## Never
- Keep coding "just to try one thing" after a brief.
- Edit a locked test to make a problem go away.
- Push, merge or delete branches.

Safety rules for git adapted from obra/superpowers finishing-a-development-branch (MIT).
