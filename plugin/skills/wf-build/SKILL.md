---
name: wf-build
description: Build stage of the agentic workflow. Use when the user runs /wf-build after the outline is approved (PHASE=plan with an approved outline, or PHASE=build). This chat schedules the build in waves - slices that do not depend on each other run in parallel - gives each slice its own branch (and git worktree), launches one slice-orchestrator subagent per slice, which builds it test-first through slice-builder, slice-reviewer and acceptance-verifier subagents, then merges each approved slice branch into the development branch in outline order, runs the PR review and shows the user one build report. An escalation first goes to an escalation-triage subagent, which resumes the slice with a targeted fix on the same branch, makes a minor replan that keeps every goal (restarting the slice only if its implementation was poorly designed), or stops; the user is asked only when it stops.
---

# wf-build: schedule the slices, one branch each, come back with a report

The user owns the what; the agents own the how; tests decide when a slice is done, and an independent
acceptance verifier decides when it is approved. This chat stays small: it schedules waves of slices,
launches one orchestrator per slice, merges what they finish and shows one report. When an agent
escalates, an `escalation-triage` subagent decides whether the agents can fix it (resume the slice with
a targeted fix, or a minor replan that keeps every goal) or the user must decide. The user is pulled in only in that last case.

```
Tier 0  this chat = scheduler: picks a wave, makes a branch + worktree per slice, merges in outline order
          |  one message, one slice-orchestrator per slice of the wave (slices in a wave run in parallel)
          v
Tier 1  slice-orchestrator S2        slice-orchestrator S3        ... (then one pr-orchestrator)
          |                             |
          v                             v
Tier 2  slice-builder -> slice-reviewer(s) -> acceptance-verifier, in that slice's worktree

On ESCALATE: this chat -> escalation-triage (Tier 1, read-only) -> RESUME | REPLAN (build carries on) | STOP (ask the user)
```
Slices that depend on each other, or that touch the same files, run in separate waves, one after the
other. A slice that runs alone is a wave of one and takes the same path: its own branch, merged back.

## Preconditions (this chat)
- Read `.workflow/active.env` (`WORK_DIR`, `TRACK`, `PHASE`, `SLICE`, `LOCK_SHA`, `DEV_BRANCH`, `WAVE`),
  `.workflow/config.env` and `outline.md` (must be `approved`).
- `PHASE` must be `build`, or `plan` with `outline.md` marked `approved`. Anything else: say which command
  comes first and stop. Do not change `PHASE` yet.
- `TEST_CMD` must be set. If empty, ask the user for it and stop.
- Baseline (first wave only): run `TEST_CMD` once. If tests other than this work item's locked tests
  already fail, stop and tell the user: a red baseline would burn the stop-hook budget.
- `WAVE` set in `active.env`: a previous run stopped mid-wave. Read each `slices/<SLICE>.env` of that
  wave and carry on from `references/scheduler.md` step 4 for the slices that finished; rerun the others.
- Templates: if `.workflow/kit/templates/slice-report.md` or `build-report.md` is missing (a kit set up
  before v1.5), copy them from the `wf-start` skill's `kit/templates/` and tell the user to run `/wf-update`
  or `/wf-start` later to refresh the kit.
- Base branch for the PR stage: `BASE_BRANCH` from config, else the branch's upstream, else ask the user
  once now (the orchestrators cannot ask).
- Settings added in v2 (`PARALLEL_SLICES`, `MAX_PARALLEL_SLICES`, `MAX_CONCURRENT_AGENTS`,
  `PARALLEL_SHARED_FILES`, `WORKTREE_DIR`, `WORKTREE_SETUP_CMD`) missing from `.workflow/config.env`: use
  the defaults from the `wf-start` skill's `kit/config.env` and tell the user to add them (`/wf-update`).
  If `PARALLEL_SLICES` is missing, ask once whether the repo's tests can run twice at the same time
  (separate worktrees, no shared port, database, temp path or hardware); write `auto` or `off`.
- Settings added in v2.1 (`AUTO_TRIAGE`, `MAX_TRIAGE_ROUNDS`) missing: treat `AUTO_TRIAGE` as `off` (every
  escalation comes to the user, as before) and tell the user in one line that `/wf-update` adds escalation
  triage.
- Name this chat for this stage (rule: **Chat titles**) unless it already has the `/wf-build` title.
- Only now set `PHASE=build` if it was `plan`.

## Pick the lane, then the mode
**Quick lane first.** If `QUICK_LANE` is not `off` and the work item is small-track or has one slice, with
no hazard IDs and `Risk flag` low or med, follow `references/quick-lane.md` instead of the scheduler: this
chat builds the slice through one `slice-builder` and one `slice-reviewer MODE=quick` (2 subagents, no
orchestrators, no worktree). Say which lane you chose in one line. Everything below is the full lane.

`BUILD_MODE` from `.workflow/config.env`. If the key is missing (a repo set up before v1.5), add
`BUILD_MODE=inline` to `.workflow/config.env` now and tell the user they can switch it to `nested`: the
hook reads the same key, so a missing one would make it gate this chat's turns too.
- **nested** (Cursor IDE or CLI, 2.5 or later): this chat runs `references/scheduler.md` and launches a
  `slice-orchestrator` per slice of a wave of two or more. A wave of one slice is run by this chat itself,
  as in inline mode (one orchestrator fewer, same branch and checks). Use it only if you have the Task tool and can launch that subagent. In
  a Cursor cloud agent (subagents one level deep only) use inline and say so in one line.
- **inline**: one slice at a time, each on its own branch in the main checkout (no worktree). This chat
  runs `references/scheduler.md` with waves of one and runs `references/slice-loop.md` itself for each
  slice, launching the `slice-builder`, reviewers and acceptance verifier as subagents, so each keeps a
  fresh context and the hook still gates every builder run. Recommend a new chat between slices when this
  one gets long.
- **Claude Code** (any `BUILD_MODE`): its subagents cannot launch subagents and its hook gates the main
  agent, so this chat runs the scheduler with waves of one and follows `references/build-slice.md`
  itself, ending its turn after step b so the Stop hook runs build + tests.
- No Task tool at all in Cursor: stop and tell the user; the kit needs Cursor 2.4 or later.

## Run the build
Follow `references/scheduler.md`. `<SKILL_DIR>` in its prompts is the absolute path of the folder holding
this SKILL.md: in a plugin install the folder Cursor loaded the skill from; in a copy install
`<repo>/.cursor/skills/wf-build`. Check that `<SKILL_DIR>/references/slice-loop.md` exists first.
Launch the slice-orchestrators of a wave in **one** message, in the foreground. Do not build or review
anything in this chat yourself (nested mode), and do not interrupt running subagents with questions.

## Report back
Show `$WORK_DIR/build-report.md` to the user as it is (it is short on purpose), then act on the result:
- **DONE**: every slice is merged and the branch review has run. Run `BUILD_CMD` and `TEST_CMD` once
  here (the code read needs fresh evidence from this turn), then hand over for the user's code read:
  follow step c of the `/wf-pr` skill in this chat.
- **PAUSED**: `MAX_SLICES_PER_RUN` slices were done this run (counted at wave boundaries). Ask: "Continue
  with `/wf-build` for the remaining slices now?" On a yes, carry on from the next wave (the state is on disk).
- **SHOW-ME** slices are handled at the end of their wave (`references/scheduler.md` step 4.2).
- **ESCALATE** (triage said STOP, or the trigger needs a person): this is the one place the user is
  pulled in, so make the ask unmissable. Do exactly this, in this order:
  1. First line: `Build stopped: <slice> needs your decision.`
  2. The escalation brief from the report's "Needs you", as written (question, what stopped, what
     happened, why the agents cannot fix it, numbered options with one recommended).
  3. One line on what is safe: which slices are merged, that the escalated slice's work is kept on its
     branch, and that nothing more runs until they answer.
  4. Last line, the question again: `Reply with an option number (recommended: <n>).`
  Then stop and wait. Do not run `/wf-escalate`, change files or start another wave before the user
  answers. On their answer, run `/wf-escalate` with the trigger and their chosen option.
- **Cost**: fill the report's "Cost" section (subagents per slice from each `Subagents:` line, test runs,
  reused green runs, fix rounds and what caused them) so the user can see where the agents went.
- **Resolved without you**: if the report lists slices that triage resumed or replanned, say so in one
  line per slice ("S3 was resumed with a fix for <cause>" / "S3 was replanned: <what>, see decisions.md",
  and "restarted because <why>" when it was built again) with the
  DONE or PAUSED message, so the user can check the amendment at the code read.
- **A slice-orchestrator returned no RESULT block**: show what it returned, read its `slices/<SLICE>.env`
  for how far it got, and recommend `BUILD_MODE=inline` if it did not launch subagents.

## End of every invocation
Say where things stand (slices done, rounds used, open escalations) and the next step. Recommend where
to run it (rule: **Hand-off**), then ask whether to continue. Continue only on a yes.

## Never
- Write production code before the slice's tests fail for the right reason.
- Edit or loosen a locked test (other than a builder's recorded lock override of an earlier slice's test on
  a hard conflict, `build-slice.md` step b), or `git commit --no-verify` around a failing suite.
- Commit a slice before it is approved: by the acceptance verifier (`AUTO_APPROVE=true`) or by the user.
  (The commit trailer `Verified-by: acceptance-verifier` records the agent check; a human approval is
  `Approved-by: <name>`, at a show-me or at the final code read.)
- Merge a slice branch before it is approved, merge with a red merged test run, or resolve a merge
  conflict in this chat (abort; the slice escalates to triage, which normally resumes it so its builder
  resolves the conflict in the slice's worktree, under review).
- Throw work away. A slice that is replanned, restarted or undone keeps its work on its branch, a
  `wf-backup/...` branch, a `wip(...)` commit or a stash. Only this chat merges, and only `wf/*` slice branches into
  the development branch, locally.
- Push, or merge anything else (never into the base branch).
- Fix a plan issue by improvising a new plan. A plan amendment comes only from the `escalation-triage`
  subagent, within its limits, and is logged in `decisions.md` (`references/triage.md`). Never throw a
  slice's work away and start it again outside such a replan.

Adapted from obra/superpowers subagent-driven-development, test-driven-development and
verification-before-completion (MIT).
