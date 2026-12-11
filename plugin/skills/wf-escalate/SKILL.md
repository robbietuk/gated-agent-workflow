---
name: wf-escalate
description: Escalation path of the agentic workflow. Use when the user answers a brief from /wf-build or /wf-pr (an option number), runs /wf-escalate, or rejects work at the code read. Carries out the user's choice - resume the slice, replan, rethink, or change the spec - with nothing thrown away, logs the decision, and routes to the right /wf-* command.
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
  `PHASE=escalated` and run `<WF> brief <S|PR> "<reason>"`, fill its fields (evidence first, 2 to 4
  numbered options, one recommended), show it and stop.
- **Brief shown, no answer yet**: show it again, ask for an option number, stop.

## 2. Carry out the option (say in one line which one)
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
Fill the brief entry's `Decision:` line with the option the user picked, in their words, and what was
undone (or "nothing"). Plan changes from here are signed off at the `/wf-pr` code read. If this chat is long,
recommend a new chat named `<topic> · /wf-<next>`.

## Never
- Keep coding "just to try one thing" after a brief.
- Edit a locked test to make a problem go away.
- Push, merge or delete branches.

Safety rules for git adapted from obra/superpowers finishing-a-development-branch (MIT).
