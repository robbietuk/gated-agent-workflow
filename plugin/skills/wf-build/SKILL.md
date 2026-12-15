---
name: wf-build
description: Build stage of the gated agent workflow - builds the approved outline slice by slice, test-first, gated by wf.sh and checked by the verifier subagent. Use when the user runs /wf-build with an approved outline, or to resume a build in progress.
---

# wf-build: one writer, one checker, one script

You write the code. `wf.sh` decides everything that has a right answer: it runs the gate,
refuses a commit that is not green on the exact tree, and keeps the counts. One `verifier` subagent, which
never saw the code being written, is the independent check before each commit.

`<WF>` below is `bash <this skill's folder>/scripts/wf.sh` (plugin install: the folder Grok Build loaded this
skill from; copy install: `.cursor/skills/wf-build/scripts/wf.sh`). Run it from the repo.

## Start
1. `<WF> state`. If `PHASE` is `plan` and the outline is approved, set `PHASE=build` in
   `.workflow/active.env`. Any other phase: say which command comes first and stop.
2. `TEST_CMD` must be set in `.workflow/config.env`; if not, ask the user for it and stop.
3. Branch: if you are on the base branch (`BASE_BRANCH`, e.g. `main`), create the work item branch
   `wf/<work-item>` and set `DEV_BRANCH` in active.env. Never build on the base branch.
4. First slice only: run `TEST_CMD` once. If tests already fail, stop and tell the user (a red baseline
   wastes the gate's budget).
5. Name this chat for this stage (rule: **Chat titles**) unless it already has the `/wf-build` title.

## Each slice (repeat in outline order)
1. `<WF> slice-start <S>`. Read what it prints: the slice block and where the design constraints are.
   Read only those sections of the design, not the whole document.
2. Write the tests from `Tests to write` (one per `verify: test` criterion), test first: watch each one
   fail before the code exists, with the focused test command, not `<WF> gate` (every red gate counts
   toward the cap) (`references/tdd.md` if unsure).
3. Implement the minimum that makes them pass. Run `<WF> gate <S>` until it says GREEN (it also runs the
   slice's `verify: run` commands against the real program). On RED, fix the code and never silence a
   check. Change a test only when the test itself is wrong, and say why in the slice summary (the
   verifier checks it). On `PREMISE` (from the second red run: your fix did not work), before another
   fix: write down the one sentence that fix assumed, test it with a probe that would come out differently
   if it were false, and record it with `<WF> note <S> premise "<premise> - <probe> - held|false"`. A false
   premise: fix what puts the failure there, not a workaround after it. Skipping it gets a `WARNING`. On
   `CAP`, go to **Stop and brief**.
   `BUILD_MODE=subagent`: launch one `slice-builder` subagent with `[slice-builder <S>]` at the start of its
   prompt, the `slice-start` output and the path of `wf.sh`, in the foreground (Grok Build fires
   `subagentStop` reliably only for foreground subagents); keep its agent ID and resume it for fixes.
4. `<WF> evidence <S>` and launch one **`verifier`** subagent with that packet verbatim and `SCOPE=slice`.
   Run it in the foreground and wait for its verdict (Grok Build launches subagents in the background
   unless told not to: `run_in_background: false`). Keep its agent ID.
5. Record its verdict with `<WF> verdict <S> PASS|FIX|STOP "<for FIX or STOP: the main finding in a few general words>"` (the reason goes into the repo's failure history for `/wf-retro`), then:
   - **MINOR** findings: `<WF> note <S> "<finding>"` each. They never start a fix round.
   - Any finding tagged `[checkable: ...]`, fixed or not: `<WF> note <S> "checkable: <tool - rule>: <finding>"`
     (`/wf-pr` adds these to the findings ledger).
   - **FIX**: fix the IMPORTANT findings yourself (you still have the context), `<WF> gate <S>` to GREEN,
     then **resume the same verifier** with only those findings and the fix diff (Grok Build: resume it by
     agent ID; Grok Build: spawn with `resume_from: <its ID>`; Claude Code: send it a message). It keeps
     what it already read, so the re-check is cheap. `CAP` means brief.
   - **A finding you think is wrong**: never drop it silently. Resume the verifier once with your
     counter-evidence (a run, a `file:line`); it decides. If it stands, fix it or brief.
   - **STOP**, or a plan problem you find yourself: **Stop and brief**.
6. **Report what you noticed** (skip with `SELF_AUDIT=false`) while it is still in this chat: the audit after the PR (`/wf-retro`) cannot
   read chats. For each thing in this slice that cost a redo or real friction, and that a better plan,
   check, tool or doc would have prevented, run `<WF> observe <S> <area> <short-kebab-key> "<what happened,
   what it cost>"` (areas: plan, tooling, docs, test, ui, lint, types, build, ci, review, process). Examples:
   a first approach thrown away, a test that needed three tries because of timing, a tool that would not
   start, a design gap you had to guess around. Use a general key (`qt-event-loop-wait`, not the line
   number) and reuse one from `.workflow/failure-history.tsv` when it is the same thing. At most 3; none is
   a fine answer. Failed gates and verdicts are already recorded: do not repeat them.
   `BUILD_MODE=subagent`: the slice-builder reports its own (it ran the slice); add only what you saw.
7. **PASS**: `<WF> commit <S> "<what the slice now does, one line>"`. It refuses unless the gate is green
   on this exact tree and the PASS came after the last change. Then tell the user in two lines what the
   slice does and how many fix rounds it took. Label each claim: **measured** (a run in this chat shows
   it), **inferred** (read from the code) or **guess**.
8. Next slice. After 3 slices in this chat, recommend a new chat named `<topic> · /wf-build` and ask
   whether to continue here; `<WF> state` picks up where you left off.

## After the last slice
- **Two or more slices**: `<WF> pr` (traceability, manual checks, whole-branch diff guard), then one
  `verifier` with `SCOPE=branch`, the `pr` output, the outline, the design and `MERGE_BASE`. Record its
  verdict with `<WF> verdict PR ...` and treat findings as in step 5 with `PR` as the slice id: fix, then
  `<WF> gate PR` to GREEN, commit as `fix(review): <what> [<req IDs>]`, resume the same verifier. A BLOCKER
  or `CAP`: `<WF> brief PR "<reason>"`.
  One slice: skip this; its slice check already covered the same diff.
- `<WF> report`, show it, then hand over: "Continue with `/wf-pr` now?"

## Stop and brief
`<WF> brief <S> "<reason>"` keeps all work on a `wf-backup/...` branch (nothing is reset), sets
`PHASE=escalated` and writes the brief into `decisions.md`. The user often runs other work in parallel and
reads it cold, so it is built to stand alone. The script fills the context (work item, slice, goal,
branch), the progress of every slice, the counts of attempts and the evidence (the verifier's last
finding, the last gate run's failing lines). You fill its `<...>` fields:
- **What we've done**: what is in place in this slice, each attempt and why it did not work, and the
  premise you tested (`Premise checked:`, filled from your `note <S> premise`; fill it if it is still `<...>`)
  (`BUILD_MODE=subagent`: start from the slice-builder's `Tried:` and `Evidence:` lines). If you brief
  without trying (a plan problem, a STOP, unclear intent), say so and why.
- **What we're stuck on** and **why**: plain words, no unexplained ids; your reading marked as opinion.
- **What we need from you**: the decision as one statement, then exactly 3 options, one recommended, each
  with what happens next. The user may also answer in their own words.
Then `<WF> unfilled brief` (it lists any field left), show the brief as it is, and stop. Their answer goes
to `/wf-escalate`. Brief rather than guess whenever the user's intent is unclear.

## Never
- Write production code before the slice's tests exist and fail.
- Loosen a test to get green, `git commit` a slice yourself, or use `--no-verify`. Slices are committed only by
  `<WF> commit`.
- Fix a plan problem by improvising a new plan, or throw work away.
- Push, merge, rebase or touch the base branch.

Adapted from obra/superpowers subagent-driven-development, test-driven-development and
verification-before-completion (MIT).
