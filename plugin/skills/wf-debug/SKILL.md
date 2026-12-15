---
name: wf-debug
description: Bug track and root-cause discipline of the gated agent workflow. Use when the user runs /wf-debug on a bug work item, or mid-build when a failure's cause is not obvious or fixes keep failing.
---

# wf-debug: no fix without a root cause

Symptom fixes are failures that have not shown up yet. Find out **what** is wrong and **why** before any
production code changes, and prove it with a test that fails today.

## Two modes
- **Bug track** (`TRACK=bug`, `PHASE` research or plan): run steps 1-6 below.
- **Mid-build** (`PHASE=build`): apply steps 3-4 to the failure in front of you, do not change `PHASE`,
  then return to /wf-build. Three failed fix attempts in a slice -> stop and `/wf-escalate`.

## 1. Read and reproduce (PHASE=research)
- Read `.workflow/active.env`, `bug-report.md`, `decisions.md`. Set `PHASE=research`. Name this chat for this stage (rule: **Chat titles**).
- Restate the problem to the user in your own words (observed, expected, where) and let them correct it
  before you investigate: a misread report costs more than any step below.
- Read error messages, logs and stack traces completely; note file:line and codes.
- Reproduce with the report's steps. Record exact commands/inputs and how often it happens.
  Cannot reproduce? Gather more data (logs, config, firmware version); ask the user one question at a time.
  Do not guess.
- Check recent changes: `git log` / `git diff` around the affected area, config and dependency changes.
- Factual questions about unfamiliar code: put them in `questions.md` and use the `researcher` subagent
  (questions only, no theory), or read the code yourself.

## 2. Write a failing regression test
- Write the smallest automated test that reproduces the **observed** behaviour and asserts the
  **expected** behaviour from the bug report. Name it after the behaviour and reference the bug/req ID.
- Run it and **watch it fail** for the bug's reason (not a typo or setup error). If it passes, it does not
  reproduce the bug: rework it.
- If the bug cannot be captured in an automated test (timing on hardware, say), tell the user, propose the
  closest automated proxy plus a scripted manual check, and get agreement before continuing.
- Keep it: if you are on the base branch (`BASE_BRANCH`), create the work item branch `wf/<work-item>` and
  set `DEV_BRANCH` in active.env, then commit only the test: `git commit -m "test(S1): reproduce <bug>
  [<IDs>]" -- <test file>`. Fill "Regression test" in bug-report.md.

## 3. Root cause investigation
Read `references/root-cause-tracing.md` when the error surfaces deep in a call chain or across components.
- **Trace backward** from the symptom to where the bad value or state first appears. Fix at the source.
- **Multi-component** (driver -> service -> UI, firmware <-> host): add temporary instrumentation at each
  boundary, run once, find the layer where good input becomes bad output. Remove it afterwards.
- **Compare** with similar code that works; list every difference, however small.
- **One hypothesis at a time:** "X is the root cause because Y". Test it with the smallest change or
  probe. Wrong? Undo it and form a new one. Never stack fixes.
- **A failed hypothesis: attack its premise before the next one.** The next guess usually shares its
  assumption (the input is what you think, the code you edit is the code that runs, the test exercises
  the path).
  Write that sentence down, test it with a probe that would come out differently if it were false, and
  record it (`wf.sh note <S> premise "<premise> - <probe> - held|false"`). Look at where the failures fall
  (which input, platform, run), not only how far off they are. If the premise was false, start the next
  hypothesis from what the failures share that it did not predict. If one part always ends up on the
  losing side, change what puts it there; do not add something that cleans up after it (a retry, a sleep,
  a catch-and-ignore).
- Say "I don't understand X" when you don't. Ask, or research more.

## 4. Evidence
Root cause is established only when you can show: the exact file:line, the mechanism, and evidence (log,
debugger state, probe output, the regression test failing for exactly that reason). Record it in the
bug-report "Investigation" section. 95% of "no root cause, it's environmental" is incomplete investigation.

## 5. Approval gate (PHASE=plan)
Set `PHASE=plan`. Present to the user, briefly: root cause with evidence, proposed fix approach (one or two
sentences, smallest fix at the source), files likely touched, risks, and affected req/hazard IDs. Ask:
approve, change, or rethink?
- **Design flaw** (each fix would reveal new coupling elsewhere; the fix needs new behaviour or an
  architecture change; the requirement itself is wrong): say so, add a dated `decisions.md` entry, set
  `PHASE=brainstorm`, then ask: "Continue with `/wf-brainstorm` now?" The regression test stays.
- **Fix needs more than one slice:** set `PHASE=plan`, then ask: "Continue with `/wf-plan` now?" (S1 keeps the regression test.)

## 6. Hand off (on approval)
- Copy `.workflow/kit/templates/outline.md` to `$WORK_DIR/outline.md` with one slice **S1**: goal = the fix,
  `Risk`, `Req IDs`, acceptance criteria (`AC1 (verify: test)` the regression test passes, plus anything
  the user added), `Tests to write` = the regression test with `-> AC1`, files likely touched,
  `Status: todo`. Mark the outline `approved <date>`. Run `wf.sh check-outline` and fix what it lists.
- Dated `decisions.md` entry: root cause, approved fix approach, req/hazard IDs.
- Keep `PHASE=plan` (`/wf-build` switches it to `build`; setting it here would make the stop hook fire on
  the still-failing regression test). The test is already committed, so `/wf-build` does not rewrite it.
  Then ask: "Recommended: start a new chat named `<topic> · /wf-build` and run `/wf-build` (the root cause
  is in bug-report.md). Or continue here now?"

## Red flags: stop and go back to step 3
"Quick fix for now", "just try changing X", several changes before one test run, "it's probably X",
proposing fixes before tracing the data flow, "one more fix attempt" after two failed ones.

Adapted from obra/superpowers systematic-debugging and test-driven-development (MIT).
