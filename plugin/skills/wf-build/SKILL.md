---
name: wf-build
description: Build stage of the agentic workflow. Use when the user runs /wf-build after the outline is approved (PHASE=plan with an approved outline, or PHASE=build). Builds the slices one at a time, in outline order, on the work item branch - this chat writes each slice test-first, wf.sh gates it (build, tests, lint, locked tests, diff guard), one fresh read-only verifier subagent checks it against its acceptance criteria, and wf.sh commits it only when it is green and verified - then runs the branch check and hands over to /wf-pr.
---

# wf-build: one writer, one checker, one script

You write the code. `wf.sh` decides everything that has a right answer: it locks tests, runs the gate,
refuses a commit that is not green on the exact tree, and keeps the counts. One `verifier` subagent, which
never saw the code being written, is the independent check before each commit.

`<WF>` below is `bash <this skill's folder>/scripts/wf.sh` (plugin install: the folder Cursor loaded this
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
2. Write the failing tests from `Tests to write` (one per `verify: test` criterion; `references/tdd.md` if
   unsure), then `<WF> lock <S> <test files> [-- <stub files>]`. It refuses tests that already pass.
3. Implement the minimum that makes them pass. Run `<WF> gate <S>` until it says GREEN (it also runs the
   slice's `verify: run` commands against the real program). On RED, fix the
   code, never the tests, and never silence a check. On `CAP` or `LOCKED-TEST-CHANGED` that you cannot
   undo, go to **Stop and brief**.
   `BUILD_MODE=subagent`: launch one `slice-builder` subagent with `[slice-builder <S>]` at the start of its
   prompt, the `slice-start` output and the path of `wf.sh`, in the foreground (Cursor fires
   `subagentStop` reliably only for foreground subagents); keep its agent ID and resume it for fixes.
4. `<WF> evidence <S>` and launch one **`verifier`** subagent with that packet verbatim and `SCOPE=slice`.
   Run it in the foreground and wait for its verdict (Grok Build launches subagents in the background
   unless told not to: `run_in_background: false`). Keep its agent ID.
5. Record its verdict with `<WF> verdict <S> PASS|FIX|STOP "<for FIX or STOP: the main finding in a few general words>"` (the reason goes into the repo's failure history for `/wf-retro`), then:
   - **MINOR** findings: `<WF> note <S> "<finding>"` each. They never start a fix round.
   - Any finding tagged `[checkable: ...]`, fixed or not: `<WF> note <S> "checkable: <tool - rule>: <finding>"`
     (`/wf-pr` adds these to the findings ledger).
   - **FIX**: fix the IMPORTANT findings yourself (you still have the context), `<WF> gate <S>` to GREEN,
     then **resume the same verifier** with only those findings and the fix diff (Cursor: resume it by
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
`PHASE=escalated` and starts an entry in `decisions.md`. Fill its `<...>` fields with evidence first and
2 to 4 numbered options with one recommended, show it to the user as it is, ask for an option number and
stop. Their answer goes to `/wf-escalate`. Brief rather than guess whenever the user's intent is unclear.

## Never
- Write production code before the slice's tests are locked and failing.
- Edit a locked test, `git commit` a slice yourself, or use `--no-verify`. Slices are committed only by
  `<WF> commit`.
- Fix a plan problem by improvising a new plan, or throw work away.
- Push, merge, rebase or touch the base branch.

Adapted from obra/superpowers subagent-driven-development, test-driven-development and
verification-before-completion (MIT).
