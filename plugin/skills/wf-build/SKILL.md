---
name: wf-build
description: Build stage of the agentic workflow. Use when the user runs /wf-build after the outline is approved (PHASE=plan with an approved outline, or PHASE=build). In nested mode (Cursor) it hands the whole build to one build-orchestrator subagent, which builds every slice test-first through slice-builder, slice-reviewer and acceptance-verifier subagents, commits approved slices and runs the PR review, then shows the user one build report. The user is asked only when something escalates. In inline mode this chat runs the same loop itself.
---

# wf-build: hand the build to an orchestrator, come back with a report

The user owns the what; the agents own the how; tests decide when a slice is done, and an independent
acceptance verifier decides when it is approved. This chat stays small: it launches one orchestrator and
reads back one report. The user is pulled in only when an agent escalates.

```
Tier 0  this chat ----------- launch ----------> Tier 1  build-orchestrator (subagent)
          ^  build-report.md / ESCALATE               | for each slice, launches:
          |                                           v
          +------------------------------------ Tier 2  slice-builder -> slice-reviewer(s) -> acceptance-verifier
                                                        (then lens-reviewers + finding-verifier for the PR)
```

## Preconditions (this chat)
- Read `.workflow/active.env` (`WORK_DIR`, `TRACK`, `PHASE`, `SLICE`, `LOCK_SHA`), `.workflow/config.env`
  and `outline.md` (must be `approved`).
- `PHASE` must be `build`, or `plan` with `outline.md` marked `approved`. Anything else: say which command
  comes first and stop. Do not change `PHASE` yet.
- `TEST_CMD` must be set. If empty, ask the user for it and stop.
- Baseline (first slice only): run `TEST_CMD` once. If tests other than this work item's locked tests
  already fail, stop and tell the user: a red baseline would burn the stop-hook budget.
- Templates: if `.workflow/kit/templates/slice-report.md` or `build-report.md` is missing (a kit set up
  before v1.4), copy them from the `wf-start` skill's `kit/templates/` and tell the user to run `/wf-start`
  later to refresh the kit.
- Name this chat for this stage (rule: **Chat titles**) unless it already has the `/wf-build` title.
- Only now set `PHASE=build` if it was `plan`.

## Pick the mode
`BUILD_MODE` from `.workflow/config.env`; unset means `inline`.
- **nested** (Cursor IDE or CLI, 2.5 or later): this chat launches the orchestrator. Use it only if you
  have the Task tool and can launch the `build-orchestrator` subagent. If you cannot (Claude Code, a cloud
  agent, the tool is missing), say so in one line and use inline.
- **inline**: this chat runs `references/slice-loop.md` itself and follows `references/build-slice.md`
  for each slice instead of launching a builder. Reviewers and the acceptance verifier are still launched
  as subagents, so they keep a fresh context. Recommend a new chat between slices when this one gets long.

## Nested: launch the orchestrator
Launch **one** `build-orchestrator` subagent in the foreground (`/build-orchestrator`) with this prompt,
with every path written out in full (the folder this skill was loaded from is `<SKILL_DIR>`):
```
Run the slice loop for work item <WORK_DIR>.
Follow <SKILL_DIR>/references/slice-loop.md exactly. You MUST launch subagents (Task tool) for every
build, review and acceptance step: slice-builder, slice-reviewer, acceptance-verifier, and for the PR
stage lens-reviewer and finding-verifier. Do not build or review anything yourself.
Builder steps for the slice-builder: <SKILL_DIR>/references/build-slice.md
Also next to it: review-loop.md, tdd.md, verification.md
PR stage: <path of the wf-pr skill's SKILL.md> (do Preconditions, a and b only)
Settings: BUILD_CMD=<...> TEST_CMD=<...> CI_CMD=<...> AUTO_APPROVE=<...> MAX_STOP_RUNS=<...>
MAX_REVIEW_ROUNDS=<...> MAX_PR_FIX_ROUNDS=<...> MAX_SLICES_PER_RUN=<...>
Return only the RESULT block from slice-loop.md.
```
Wait for it. Do not do any of its work in this chat, and do not interrupt it with questions (a message to
this chat can cancel running subagents).

## Report back
Read `$WORK_DIR/build-report.md` and show it to the user as it is (it is short on purpose), then act on
the result:
- **DONE**: every slice is committed and the branch review has run. Hand over for the user's code read:
  follow step c of the `/wf-pr` skill in this chat.
- **PAUSED**: the orchestrator stopped after `MAX_SLICES_PER_RUN` slices. Ask: "Continue with `/wf-build`
  for the remaining slices now?" On a yes, launch a fresh orchestrator (the state is on disk).
- **SHOW-ME** (`AUTO_APPROVE=false`): show the slice report for `SLICE`, then ask the user: approve,
  change something small, or not what they meant. Approve -> commit as in `slice-loop.md` step 6 with
  `Approved-by: <user>`, set `Status: done`, and ask whether to continue. Small change -> launch a
  `slice-builder` fix round, then show again. Not what they meant -> `/wf-escalate` (reason "show-me").
- **ESCALATE**: tell the user in two or three lines what escalated and why (from the report's "Needs
  you"), then run `/wf-escalate` with that trigger. This is the one place the user is pulled in.
- **Anything else** (no RESULT block, or no `build-report.md`): the orchestrator failed. Show what it
  returned, check `outline.md` for how far it got, and recommend `BUILD_MODE=inline` if it did not
  launch subagents.

## End of every invocation
Say where things stand (slices done, rounds used, open escalations) and the next step. Recommend where
to run it (rule: **Hand-off**), then ask whether to continue. Continue only on a yes.

## Never
- Write production code before the slice's tests fail for the right reason.
- Edit or loosen a locked test, or `git commit --no-verify` around a failing suite.
- Commit a slice before it is approved: by the acceptance verifier (`AUTO_APPROVE=true`) or by the user.
- Push or merge at all.
- Fix a plan issue by improvising a new plan.

Adapted from obra/superpowers subagent-driven-development, test-driven-development and
verification-before-completion (MIT).
