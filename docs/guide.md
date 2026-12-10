# Agentic workflow guide

*Last updated: 2026-11-20*

## 1. What this is

This guide explains how to run software features and bug fixes through a staged, agent-assisted workflow in Cursor. A kit of skills, subagents, a hook and templates lives in your repo; you drive it with /wf-\* commands. Every work item leaves a trail of short Markdown files in `.workflow/<YYYY-MM-DD>-<slug>/`. The aim is to let the agent do the building while you keep control of what gets built and what gets merged.

**Principle: manual where you think, agentic where it builds.**

| Who   | Owns         | In practice                                |
|-------|--------------|--------------------------------------------|
| You   | The **what** | Spec, design, outline, final code read     |
| Agent | The **how**  | Research, implement, test, self-review     |
| Tests | **Done**     | A slice is done when its locked tests pass |

## 2. The workflow at a glance

A feature runs through seven stages; you hold the gates, the agent does the work between them.

![Feature track: 7 stages, 2 escalation routes](media/image1.png)

Feature track · 7 stages, 2 escalation routes

Work flows left to right, then down into the build; a hit limit, plan issue or BLOCKER goes to Escalate, which routes back to brainstorm (rethink) or plan (replan).

| \#  | Stage           | Command        | Owner                        | Input                                 | Output artifact                                                | Gate                                                      |
|-----|-----------------|----------------|------------------------------|---------------------------------------|----------------------------------------------------------------|-----------------------------------------------------------|
| 1   | Start           | `/wf-start`      | You (agent drafts questions) | Your request or bug report            | `spec.md` (or `bug-report.md`), `questions.md`, `.workflow/active.env` | Track chosen, spec agreed                                 |
| 2   | Research        | `/wf-research`   | Agent (researcher subagent)  | `questions.md` only                     | `research.md` (facts, file:line refs, no opinions)               | None                                                      |
| 3   | Brainstorm loop | `/wf-brainstorm` | You + agent                  | spec, research                        | `design.md` (~200 lines)                                         | **You approve design**                                    |
| 4   | Planning loop   | `/wf-plan`       | Agent drafts, you approve    | `design.md`                             | `outline.md` (vertical slices)                                   | **You approve outline** (then `/wf-build` sets `PHASE=build`) |
| 5   | Per-slice loop  | `/wf-build`      | Orchestrator subagent + slice subagents | Every slice of `outline.md`   | Locked tests, code, commits, slice reports, `build-report.md`    | Tests pass, review clean, **acceptance verifier approves** (you only on escalation) |
| 6   | PR loop         | `/wf-pr`         | Agent, then you              | Whole branch, `design.md`, `decisions.md` | `pr-description.md`, ranked findings                             | **Your code read** (agent never merges)                   |
| 7   | Escalate        | `/wf-escalate`   | You                          | A hit limit or a plan issue           | Dated entry in `decisions.md`, slice reverted                    | You pick rethink or replan                                |

### Definitions

- **Spec** (`spec.md`): what you want, why, and how you will know it is done. Written with you at `/wf-start`.

- **Research** (`research.md`): facts about the current code, with file:line references and no opinions. Written by the researcher subagent, which sees only `questions.md`, never the spec or design.

- **Design doc** (`design.md`): about 200 lines covering current state, desired end state, patterns to follow, decisions, open questions, and risks/hazards.

- **Outline** (`outline.md`): the plan as a list of vertical slices.

- **Slice**: one thin, end-to-end piece of work with an id, req IDs, acceptance criteria, tests to write, files likely touched and a risk flag.

- **Locked tests**: tests written from a slice's acceptance criteria, confirmed to FAIL, then committed as test(\<slice\>): lock failing tests. The commit is LOCK_SHA; the files are listed in `locked-tests.txt`. Nobody loosens them. A slice's own locked tests never change; a later slice may override an earlier slice's locked test only on a hard conflict (both cannot hold), with a recorded note that the reviews and the final branch review check (see **Lock override**).

- **Lock override**: a later slice's change to a test locked by an earlier slice, allowed only when the two slices' acceptance criteria truly conflict. The builder makes the smallest change, records `<path>|<owning slice>|<why>` in `slices/<slice>.overrides` and the slice report, and the slice reviewer, the acceptance verifier and the final branch review each check it. Merged overrides are listed in `lock-overrides.txt`, `decisions.md` and the PR description. `LOCK_OVERRIDES=false` turns them off.

- **Stop hook**: `stop-gate.sh` in the plugin's `hooks/` folder (or `.cursor/hooks/` after a copy install), run by Cursor or Claude Code after each agent turn. It runs build + tests and sends the agent back to work until they pass, up to 5 runs.

- **Acceptance**: the end of each slice. A fresh, read-only acceptance-verifier subagent checks every acceptance criterion against its test, the diff and fresh test output, and returns APPROVE (the slice is committed), FIX (another fix round) or ESCALATE (you decide). With `AUTO_APPROVE=false` you approve each slice at a **show-me** instead, as in earlier versions.
- **Slice report** (`slice-<id>-report.md`) and **build report** (`build-report.md`): fixed-format summaries. Every slice report has the same headings: one sentence on what the slice does, each criterion with its test and result, the 2–3 hunks worth reading, the evidence, and what was assumed.

- **Branch review**: the PR-stage review of the whole branch diff against `design.md`, using parallel lens reviewers and a verify pass.

- **Escalate**: stop, revert the slice, log what was learned, and route back to brainstorm (rethink) or plan (replan). Run with `/wf-escalate`.

- **Decision log** (`decisions.md`): dated entries of trigger, what we learned, decision and affected req IDs. It feeds the PR description.

## 3. Choosing a track

`/wf-start` triages every item into one of three tracks; you confirm the choice. When in doubt, pick the heavier track.

| Signals                                                                               | Track            | Path                                                                                                                         |
|---------------------------------------------------------------------------------------|------------------|------------------------------------------------------------------------------------------------------------------------------|
| New behaviour, choices to make, several files or modules, req IDs to trace            | **Feature**      | spec → questions → research → brainstorm loop → planning loop → per-slice loop → PR loop                                     |
| Existing behaviour is wrong, you can describe expected vs actual, a repro is possible | **Bug**          | bug report → reproduce → failing regression test (locked) → root cause → you approve root cause + fix → one-slice build → PR |
| About an hour, 1–3 files, no new behaviour worth designing                            | **Small change** | spec → one-slice outline (you approve) → build → PR                                                                          |

**Examples from device software**

| Example                                                                                          | Track        | Why                                                           |
|--------------------------------------------------------------------------------------------------|--------------|---------------------------------------------------------------|
| Add a new configuration parameter for an instrument (stored, validated, synced, shown in the UI) | Feature      | New behaviour across layers; design choices; several req IDs  |
| A sync message is dropped after reconnect                                                        | Bug          | Existing behaviour is wrong; reproducible; needs a root cause |
| Fix a typo in a UI label or a log message                                                        | Small change | One or two files; nothing to design                           |

A bug whose root cause turns out to be a design flaw moves to the brainstorm loop (see section 5).

## 4. Feature walkthrough

A feature goes from `/wf-start` to a merged PR in seven steps, with four points where you must approve.

Every command ends by asking “Continue with the next command now?”. Say yes and it carries on in the same chat; say no and run the next command later, or in a fresh chat. It never moves on without a yes. It also recommends where: keep going in the same chat through spec, research, brainstorm and plan, and, with `BUILD_MODE=nested` (the default), keep going in that chat for `/wf-build` too, because the build runs in subagents and only its report comes back. With `BUILD_MODE=inline` it recommends a new chat for `/wf-build` and for `/wf-pr` (and for later slices once a chat gets long). Every stage reads its inputs from `.workflow/`, so a new chat loses nothing and keeps the agent's context small.

Each stage names the chat it runs in, `<topic> · /wf-<stage>`: the branch when you are on a feature branch (`feature/<slug> · /wf-build`), otherwise the work-item folder (`<YYYY-MM-DD>-<slug> · /wf-build`). When a hand-off recommends a new chat, it proposes that title. Cursor renames the chat itself where its rename tool is available; otherwise, and in Claude Code (`/rename <title>`), the skill prints the title for you to set.

1.  **Start: `/wf-start`**

    - You: describe the feature; confirm the Feature track; agree `spec.md` (what, why, done).

    - Agent: creates the work folder, writes `.workflow/active.env` (WORK_DIR, TRACK, PHASE, SLICE, LOCK_SHA), drafts `questions.md` from the spec.

    - Files: `spec.md`, `questions.md`.

2.  **Research: `/wf-research`**

    - You: nothing; optionally skim `research.md`.

    - Agent: the researcher subagent gets `questions.md` only, so its facts are not bent towards a solution.

    - Files: `research.md` (facts, file:line refs, no opinions).

3.  **Brainstorm loop: `/wf-brainstorm`**

    - You: answer one question at a time; pick between 2–3 approaches with trade-offs; revise until you approve.

    - Agent: asks, proposes, drafts `design.md`. Your approval triggers planning.

    - Files: `design.md`.

4.  **Planning loop: `/wf-plan`**

    - You: answer questions about gaps and choices; approve the outline, or say "rework" to send it back to brainstorm.

    - Agent: drafts `outline.md`. Approval hands off to `/wf-build`, which sets `PHASE=build` when it starts, so the stop hook never fires at the end of a planning turn.

    - Files: `outline.md`.

5.  **Build: `/wf-build`** (all slices, in three tiers)

    - Your chat (tier 0) is the scheduler. It runs the slices in the waves you approved in the outline: slices in one wave do not depend on each other and share no files, so they run in parallel. Each slice gets its own branch (`wf/<work-item>/<slice>`) and git worktree, and its own **slice-orchestrator** subagent (tier 1), which launches (tier 2) a **slice-builder** that (a) locks failing tests and commits test(\<slice\>): lock failing tests and (b) implements while the `subagentStop` hook runs build + tests in that worktree after each run; then fresh **slice-reviewer**(s); then the **acceptance-verifier**. On APPROVE the slice is committed on its branch. At the end of the wave your chat merges the approved branches into your development branch in outline order (`--no-ff`), each only after build + tests pass on the merged code. After the last wave a **pr-orchestrator** runs the branch review of `/wf-pr`.

    - You: nothing, unless something escalates. Then your chat shows what happened and runs `/wf-escalate` with you. At the end you read `build-report.md`.

    - Files: `locked-tests.txt`; `slices/<id>.env` and `slice-<id>-report.md` per slice; `build-report.md`; one branch and one merge commit per slice; `active.env` tracks `DEV_BRANCH`, `WAVE`, `SLICE` and `LOCK_SHA`.

    - Cursor allows subagents two levels deep (main → orchestrator → workers) in the IDE and CLI, so your chat schedules and each slice orchestrator sits one level below it. Cursor cloud agents allow one level: set `BUILD_MODE=inline` and your chat runs one slice at a time, still on its own branch, launching the same workers. `PARALLEL_SLICES=off` keeps one slice at a time in nested mode too (use it if your tests cannot run twice at once). In Claude Code, whose subagents cannot launch subagents, the chat builds each slice itself and the Stop hook gates its turns.

    - `AUTO_APPROVE`: `true` (default) lets the acceptance verifier approve every slice; `low-risk` sends slices with a high risk flag or hazard IDs to you at a show-me; `false` asks you for every slice. The verifier's check is recorded as a `Verified-by:` commit trailer; a human approval adds `Approved-by:`.

6.  **PR loop: `/wf-pr`**

    - Agent: writes `pr-description.md` (summary, req IDs covered, test evidence, decisions from the log, known risks); runs the branch review; fixes NITs and IMPORTANTs; escalates BLOCKERs.

    - You: read the code; approve or send back. Nits are fixed in the PR. After a nested `/wf-build` the description and branch review are already done, so this is the only step left.

    - Files: `pr-description.md`.

7.  **Merge**: you merge. The agent never merges.

At any point a limit or plan issue can stop the loop: see sections 8 and 9.

### Writing a good spec

- **What**: the behaviour, in one or two sentences a tester could check.

- **Why**: the user need or requirement, with req IDs.

- **Done**: observable acceptance criteria; these become tests.

- **Constraints**: platforms, timing, memory, interfaces you must not break, standards.

- **Out of scope**: what this item will not do. This stops the agent from "helpfully" growing the change.

### Approving the design doc

- Current state matches `research.md`, not guesses.

- Desired end state is concrete enough to test.

- Patterns to follow point to real code in the repo.

- Each decision says why; rejected options are named.

- Open questions are answered or explicitly deferred.

- Risks/hazards cover safety, concurrency and error paths.

- It is short (about 200 lines). Long means unclear.

### Approving the outline

- Slices are **vertical**: each cuts through every layer it needs and can be run, not "all the data layer first".

- **Slice 1 is a thin end-to-end slice** that proves the path works.

- Every slice has an id, req IDs, acceptance criteria, tests to write, files likely touched and a risk flag.

- Every req ID in the spec is covered by at least one slice.

- Tests are named per slice and test behaviour, not internals.

- Risky slices are flagged so the acceptance verifier, and you when you read the slice reports, know where to look hardest.

## 5. Bug walkthrough

A bug goes from report to PR through a locked regression test and a root cause you approve; there is no design or outline stage unless the root cause demands one.

1.  **`/wf-start` (bug)**: you and the agent write `bug-report.md` in place of `spec.md`: what happens, what should happen, how to trigger it, req IDs affected. The agent drafts `questions.md`.

2.  **Reproduce** (`/wf-debug`): the agent reproduces the failure and records how.

3.  **Lock a failing regression test**: the agent writes a test that shows the bug, runs it, confirms it **fails**, and commits test(\<slice\>): lock failing tests. LOCK_SHA and `locked-tests.txt` are recorded.

4.  **Root cause with evidence**: logs, traces, file:line references and the chain from cause to symptom. No guesses.

5.  **You approve root cause + fix approach.** This is the bug track's design gate.

6.  **One-slice build loop** (`/wf-build`): implement, stop hook, two-stage review, acceptance check, commit.

7.  **PR loop** (`/wf-pr`): PR description, branch review, your code read.

**Example**: a sync message is dropped after reconnect. The locked test reconnects a session and asserts the queued message arrives; it fails today. The root cause might be a send queue cleared on reconnect, shown by a trace and the line that clears it.

**Bounce to brainstorm when** the root cause is a design flaw: for example, two components own the same state, or the protocol cannot express the case. Run `/wf-escalate`, log it, and continue on the Feature path from `/wf-brainstorm`.

**Rules**

- No fix without a root cause.

- The regression test must fail before the fix, and pass after it.

- The regression test is locked: never edited or loosened to make it pass.

## 6. Small change walkthrough

A small change skips research, brainstorm and design, but keeps an approved outline, the build loop and the PR loop.

**Fits when**: about an hour of work, 1–3 files, no new behaviour worth designing. Example: a typo in a UI label or a log message.

1.  `/wf-start`: confirm Small change; agree a short `spec.md`.

2.  `/wf-plan`: the agent writes a one-slice `outline.md`; **you approve** it.

3.  `/wf-build`: lock tests, implement, review, acceptance check, commit.

4.  `/wf-pr`: PR description, branch review, your code read.

If the work grows past 1–3 files or turns up a real design choice, escalate and move it to the Feature track.

## 7. Gates and loops

There are four human gates; each has a short checklist. The agent-run loops between them (implement, slice review, PR fixes) are bounded by limits (section 8).

**Design gate** (end of `/wf-brainstorm`)

- [ ] Desired end state is concrete and testable

- [ ] Decisions have reasons; rejected options named

- [ ] Risks/hazards listed, including safety and concurrency

- [ ] Open questions answered or consciously deferred

- [ ] About 200 lines, readable in one sitting

**Outline gate** (end of `/wf-plan`)

- [ ] Vertical slices; slice 1 is a thin end-to-end slice

- [ ] Each slice: id, req IDs, acceptance criteria, tests, files, risk flag

- [ ] Every spec req ID is covered

- [ ] More than 3 planning rounds? Revisit the spec instead

**Acceptance gate** (end of each slice in `/wf-build`; the acceptance verifier checks this, or you at a show-me with `AUTO_APPROVE=false`)

- [ ] Summary matches the slice in `outline.md`

- [ ] You ran it, or the "how to run" steps are credible

- [ ] Diff stat is about the size you expected; no surprise files

- [ ] Test evidence: locked tests failed before, pass now

- [ ] No changes to files in `locked-tests.txt` since LOCK_SHA

**Final code read** (end of `/wf-pr`)

- [ ] PR description lists req IDs covered, test evidence, decisions, known risks

- [ ] Branch review findings resolved; no open BLOCKER

- [ ] Code reads clearly; error paths handled

- [ ] Matches `design.md`; any drift is in `decisions.md`

- [ ] You merge; the agent never does

Ticks in this doc are shared; copy a list into your notes or PR to use it per item.

## 8. Iteration limits

Every agent loop has a hard limit; hitting it means escalate, not try harder.

| Loop                  | Limit                | On limit                                      | Enforced by       |
|-----------------------|----------------------|-----------------------------------------------|-------------------|
| Implement (stop hook) | 5 runs               | Escalate                                      | Hook (loop_count) |
| Same failure in a row | 3 runs               | Escalate early (triage first)                 | Hook (`MAX_SAME_FAILURE`) |
| Slice review → fix    | 3 rounds             | Escalate                                      | Orchestrator (slice loop), counting acceptance FIX rounds too |
| PR fix → re-run       | 2 rounds             | Escalate                                      | wf-pr skill       |
| Brainstorm, planning  | None (you are in it) | More than 3 planning rounds: revisit the spec | You               |

The numbers live in `.workflow/config.env` as MAX_STOP_RUNS=5, MAX_REVIEW_ROUNDS=3 and MAX_PR_FIX_ROUNDS=2. The hook enforces MAX_STOP_RUNS itself; Cursor's loop_limit (20) is only a backstop, so keep MAX_STOP_RUNS below 20.

**Never keep going past a limit. Never edit or loosen a locked test** (the one exception is a recorded lock override of an earlier slice's test on a hard conflict). A limit hit is information: the plan, the design or the spec is wrong somewhere, and more attempts will hide that.

## 9. Escalation

Escalation is the planned exit from a loop that is not converging: revert, record what you learned, and go back to design or planning.

**Triage first (in `/wf-build`).** Before anything reaches you, a fresh, read-only escalation-triage subagent reads the evidence and makes the real call:

| Verdict | When | What happens |
|---|---|---|
| **RESUME** | The plan is fine; the code has a defect a targeted change can fix, or the slice clashed with another (including a test an earlier slice locked: the builder overrides it the recorded way, or restores it and fixes the code) | The slice carries on from its own branch, keeping its work, with a fix round scoped to the smallest change |
| **REPLAN** | A small gap in the slice block (a contradictory criterion, wrong tests-to-write, wrong order, a slice too big), or an implementation that was poorly designed | A minor plan edit (reword, reorder, split, set the slice's `Approach:`, add a follow-up slice) that keeps every goal, req ID, hazard mitigation and design constraint; the slice then resumes. Only a poorly designed implementation is restarted from scratch, as part of the replan, with an `Approach:` note on what to do differently. Logged in `decisions.md` with the Was/Now text and listed in the build report's "Resolved without you" |
| **STOP** | Anything bigger: the design, spec, a requirement, a hazard, a lock override that would touch a hazard test or drop coverage (or any locked-test conflict with `LOCK_OVERRIDES=false`), a repeat after a resume or replan, or `MAX_TRIAGE_ROUNDS` (2) used up | You get one escalation brief and the build waits |

Triage only rewords a criterion when the spec or design settles its meaning; if it would have to choose between two readings of what you want, it stops and gives you both as options. Nothing is thrown away: a resume builds on the slice's branch, a restart keeps the old branch as `wf-backup/...`, and restores stash the edit first. A merge clash between slices is resumed too: the builder merges the development branch into its slice branch and resolves it there, under review. The stop hook also escalates early when the same failure comes back `MAX_SAME_FAILURE` (3) runs in a row. At your code read, `/wf-pr` lists every plan change, resume and lock override an agent made without you, as a checklist to sign off.

The **escalation brief** is the only thing you need to read: the question you must answer, what stopped, what happened, why the agents cannot fix it, what is safe so far, and numbered options with one recommended. Reply with a number. Set `AUTO_TRIAGE=low-risk` to allow only resuming high-risk or hazard slices, or `off` to send every escalation straight to you. Some triggers always come to you: a dirty tree, no subagents, a worktree or hook setup failure, and your own "no" at a show-me or code read.

**When it fires**

- A loop limit is hit (stop hook 5 runs, slice review 3 rounds, PR fixes 2 rounds).

- Slice review finds a plan issue, not a code issue.

- The acceptance verifier returns ESCALATE, or you reject at a show-me because the slice is wrong, not just unfinished.

- Branch review finds a BLOCKER.

- Your code read finds something the design or outline should have caught.

**What `/wf-escalate` does**

0.  Starts from the escalation brief and the option you picked (or writes the brief and asks, if you ran it yourself).

1.  Sets `PHASE=escalated` in `.workflow/active.env`.

2.  Proposes the git commands to revert the slice; **you confirm** before anything runs.

3.  Appends a dated entry to `decisions.md`.

4.  Routes to the option you picked: resume the slice, `/wf-brainstorm` (rethink) or `/wf-plan` (replan).

**Rethink or replan?**

| Choose                   | When the problem is                                                                                     | Example                                                                    |
|--------------------------|---------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------------|
| **Rethink** → brainstorm | The approach or design is wrong; a hazard or constraint was missed; a bug's root cause is a design flaw | Config apply and sync both own the device profile with no locking strategy |
| **Replan** → plan        | The design holds but the slicing is wrong: a slice too big, wrong order, missing slice, wrong tests     | Slice 3 needs a schema change that slice 2 should have made                |

If you cannot tell, rethink: a cheap design check beats a second failed plan.

**Decision-log entry format** (`decisions.md`)

\## 2026-11-20 — Escalation: slice 3 review limit  
- Trigger: slice review → fix hit 3 rounds; reviewer flagged a plan issue  
- What we learned: profile writes and sync reads race; design had no ownership rule  
- Decision: rethink; add a single-writer rule for the device profile to `design.md`  
- Affected req IDs: CFG-12, CFG-14

## 10. Code review

Review happens twice: per slice to catch local mistakes early, and on the whole branch to catch what only shows when slices meet.

|                           | Per-slice review (`/wf-build`)              | Branch review (`/wf-pr`)                                          |
|---------------------------|-------------------------------------------|-----------------------------------------------------------------|
| Reviewer                  | Fresh slice-reviewer subagent(s), scaled to the slice (read-only) | lens-reviewer subagents scaled to the diff + finding-verifier (read-only) |
| Compares against          | The slice in `outline.md`                   | `design.md`                                                       |
| Scope                     | One slice's diff                          | Whole branch diff                                               |
| Stages                    | 1: spec compliance; 2: code quality       | Lenses → verify → rank                                          |
| On a code issue           | Fix, max 3 rounds                         | NIT: fix. IMPORTANT: fix, max 2 rounds                          |
| On a plan issue / BLOCKER | Escalate                                  | Escalate                                                        |

### Review depth scales with the work

The agent sizes each diff before reviewing and picks a plan from `.workflow/kit/scaling.md`. High risk (a `high` risk flag, hazard IDs, threading or timing code, alarm or limit logic, config or data formats, device-facing interfaces) moves the tier up one step.

| Tier | Size (changed lines / files) | Slice review | Branch review |
|---|---|---|---|
| XS | up to 50 / 2 | 1 light reviewer | 1 reviewer covering every lens |
| S | up to 400 / 10 | 1 full reviewer | 2 reviewers (grouped lenses); verifier if more than 3 findings |
| M | up to 2,000 / 40 | 2 reviewers: spec, then quality | 5 lens reviewers + verifier |
| L | more | Stop: the slice is too big, split it | 5 lenses × file groups + an integration reviewer, up to 12, + verifier |

A dedicated safety/hazard reviewer always runs when hazard IDs are in scope. Research scales the same way: one researcher for a few questions in one area, up to four in parallel for a broad set. The agent tells you the plan in one line before it starts, and records it in the slice report and the PR description. The thresholds are in `.workflow/config.env`.

### The repo's own CI checks

Your CI pipeline already defines what passing means in this repo, so the workflow runs it locally and reviewers read it.

- **Finding the checks.** If `CI_CMD` is set (for example `make ci`), that is the entry point. Otherwise the agent reads the `Makefile` (targets such as `ci`, `check`, `lint`, `test`), `.github/workflows/` (jobs that run on pull requests and their steps), and other CI config, and writes the list to `.workflow/ci-checks.md`. Checks that need hardware, secrets or special runners are marked CI only.
- **Running them.** Before each slice is approved: the fast checks (format, lint, static analysis) on the files the slice touched. Before the PR: `CI_CMD` or every check that can run locally, on the whole branch. Results go in the slice report and the PR description, with the CI-only checks listed so you know what the real pipeline still has to prove.
- **Reviewing them.** Reviewers flag changes that would fail a CI check the local run could not cover (a stricter flag, another platform, a coverage threshold), new tests CI would not pick up, and any change that weakens CI (`|| true`, `continue-on-error`, skipped tests, lowered thresholds).
- **Never** silence a check, add a suppression or lower a threshold to get green without your agreement, logged in `decisions.md`.

### The six methods of branch review

1.  **Whole branch vs design**: review the full diff against `design.md`, not slice by slice. Cross-slice interactions only show here.

2.  **Parallel narrow lenses** (scaled to the diff, see above): one lens-reviewer per lens: safety/hazard, concurrency, error handling, compatibility/config, traceability + test adequacy. A narrow brief finds more than one broad one.

3.  **Verify pass**: finding-verifier keeps only findings with a concrete failure scenario. This cuts noise before you see it.

4.  **Severity ranking**: BLOCKER / IMPORTANT / NIT, each with its own rule (fix, fix within 2 rounds, or escalate).

5.  **A second model**: for high-risk changes, run the review again with a different model selected in Cursor; different models miss different things.

6.  **Test adequacy**: check that tests would fail if the behaviour broke, and that every req ID has a test.

### Example finding (illustrative)

> **BLOCKER · concurrency · verified** — ConfigStore::apply() (slice 2) writes the device profile while SyncSession::send() (slice 4) can read it. Each slice passed review alone. Failure: a sync during apply sends a half-old, half-new config. Req CFG-12.

This is a made-up example to show the format. Note the parts: severity, lens, verified, the code locations and slices, why per-slice review missed it, a concrete failure scenario, and the req ID. A BLOCKER like this goes to `/wf-escalate`, usually as a rethink.

## 11. Medical-device notes

The workflow produces evidence that fits a regulated process, but it does not make anything compliant by itself.

| Practice                 | What the kit gives you                                                                                           |
|--------------------------|------------------------------------------------------------------------------------------------------------------|
| **Traceability**         | Req IDs on every slice in `outline.md`, on the tests written for it, and in the PR description's "req IDs covered" |
| **Executable spec**      | Locked tests: written from acceptance criteria, shown to fail first, committed at LOCK_SHA, never loosened       |
| **Audit trail**          | `decisions.md`: dated entries of trigger, what was learned, decision and affected req IDs; summarised in the PR    |
| **Human design control** | Design approval (or root-cause approval for bugs) is a mandatory human gate                                      |
| **Human code review**    | Your PR code read is mandatory; the agent never merges                                                           |
| **Risk visibility**      | Risks/hazards section in `design.md`; risk flag per slice; a safety/hazard lens in branch review                   |

**Map it to your own process.** Work with your QA team to map each stage and artifact onto your SDLC procedures (for example, IEC 62304 activities for software development planning, requirements, design, verification and problem resolution). Decide together which .workflow/ files are records, where they are archived, and who signs what. Treat agent output as a draft that a qualified engineer reviews, as you would any other tool output.

## 12. Setup

The kit is one plugin for Cursor and Claude Code. Install it once, then let `/wf-start` set up each repo.

1.  **Install the plugin**, one of four ways:
    - **Team marketplace** (best for a team): in the Cursor dashboard, **Plugins & MCPs → Add Marketplace → Import from Repo**, paste `https://github.com/robbietuk/gated-agent-workflow`, then in Cursor open **Customize** and install **gated-agent-workflow**.
    - **Local plugin** (just you): copy (not symlink) the repo's `plugin/` folder to `~/.cursor/plugins/local/gated-agent-workflow` and reload the window. Your organisation may need to allow local plugins.
    - **Claude Code**: `/plugin marketplace add robbietuk/gated-agent-workflow`, then `/plugin install gated-agent-workflow@gated-agent-workflow`. Skills are typed as `/gated-agent-workflow:wf-start` and so on; a session-start hook adds the guardrails and maps the names, and "new chat" means `/clear`.
    - **Copy into a repo** (no plugins): `bash tools/install-into-repo.sh /path/to/repo` puts the skills, subagents, rule and hook in the repo's `.cursor/` and sets up `.workflow/`.

    The plugin contains the 8 workflow skills, `/wf-update` (which updates the kit itself), 8 subagents (the slice-orchestrator, pr-orchestrator and slice-builder, which write; the read-only `researcher`, `slice-reviewer`, `acceptance-verifier`, `lens-reviewer` and `finding-verifier`), the stop hook and the always-on rule.

2.  **Run `/wf-start` in the repo.** On first use it creates `.workflow/config.env` and `.workflow/kit/` (scaling tiers, CI procedure, templates) and asks for `TEST_CMD`, `BUILD_CMD` and `CI_CMD` (for example `make ci`). Leave the MAX\_\* limits at their defaults to start. After a plugin update it offers to refresh `.workflow/kit/` and never overwrites your settings.

3.  **Requirements**: Cursor 2.4 or later (2.5 or later for plugins), a trusted workspace (Cursor runs hooks only there), and `bash` and `git` on the PATH Cursor uses; on Windows that means Git Bash or WSL. An enterprise admin can restrict plugins, hooks, skills or subagents.

4.  **Commit `.workflow/config.env`, `.workflow/kit/` and `.workflow/ci-checks.md`** so the whole team gets the same settings.

5.  **Keep it up to date with `/wf-update`** (local plugin or copy install). It checks for a newer release, shows the files that would change, and on your yes backs up the old copy and installs the new one. It downloads with `git` (an internal mirror works too) or plain HTTPS; if your network blocks both, download the .zip in a browser and give `/wf-update` its path. Marketplace installs update themselves.

### First-run checklist

- [ ] The plugin shows as installed in Cursor (or, after a copy install, the files are in `.cursor/`)

- [ ] `/wf-start` created `.workflow/config.env` and `.workflow/kit/`

- [ ] BUILD_CMD and TEST_CMD each run cleanly from the repo root in a terminal

- [ ] Typing /wf- in Cursor chat lists the nine skills (the eight stages and `/wf-update`)

- [ ] The eight subagents appear in Cursor

- [ ] Pick a Small change; run `/wf-start` and see `.workflow/<YYYY-MM-DD>-<slug>/` and `.workflow/active.env` appear

- [ ] During `/wf-build`, each slice orchestrator launches its own subagents (the build report lists them), and the hook runs build + tests in the slice's worktree after each slice-builder run (`last-run-<slice>.log` updates)
- [ ] With two independent slices in one wave, both slice orchestrators run at once, each slice gets its own branch and worktree, and both merge back into your branch in outline order

- [ ] Locked tests commit appears as test(\<slice\>): lock failing tests

- [ ] Decide with your team whether .workflow/ work folders are committed or archived elsewhere

## 13. Rolling it out

Start strict and relax only when the numbers say the agent has earned it.

1.  **Phase 1 (optional) — show-me on every slice.** For a team new to the kit, set `AUTO_APPROVE=false` at first. Pick a few small changes and bugs first, then a feature. Read every slice report closely, and compare your verdict with what the acceptance verifier would have said.

2.  **Phase 2 — agent approval.** Once escalations per item are falling and you agree with the verifier's calls, set `AUTO_APPROVE=true` (the kit's default): the acceptance verifier approves each slice, and you read `build-report.md` and the slice reports afterwards, looking hardest at slice 1 (the thin end-to-end slice) and any slice that tripped a trigger: a risk flag, a review fix round, or a stop-hook run count near the limit. The design gate and the final code read never relax.

3.  **Review the numbers monthly** and move back to Phase 1 if they get worse.

| Metric                                                           | What it tells you                                          | Good direction                     |
|------------------------------------------------------------------|------------------------------------------------------------|------------------------------------|
| Escalations per item                                             | Whether designs and outlines are good enough to build from | Down                               |
| Rework after PR (changes asked at your code read or after merge) | Whether gates are catching problems early                  | Down                               |
| Time from approved outline to PR                                 | Whether the build loop is flowing                          | Down, without the other two rising |

## 14. Troubleshooting and FAQ

Most problems come from setup, a skipped gate, or a context that has grown too long.

**The stop hook doesn't fire.** Check the plugin is installed and enabled (or, after a copy install, that `.cursor/hooks.json` points both `stop` and `subagentStop` at `.cursor/hooks/stop-gate.sh`); in nested mode the hook gates only the slice-builder subagent's runs, so check `BUILD_MODE` in `.workflow/config.env`; if a plugin install's hook never fires, use the copy install for now; check the script is executable (`chmod +x`); check the workspace is trusted and Cursor is 2.4 or later; on Windows, check Git Bash or WSL is installed. Run BUILD_CMD and TEST_CMD by hand to confirm they work.

**The agent edited a locked test.** If it is an earlier slice's test and the change is recorded in `slices/<slice>.overrides` with a reason, it is a lock override: the reviews and the branch review judge it, and you see it in the PR description. Otherwise stop. Revert the test to LOCK_SHA (the files are listed in `locked-tests.txt`). If the test really is wrong, that is a plan issue: run `/wf-escalate`, record it in `decisions.md`, and re-lock in the next pass.

**Review keeps looping.** The limits stop it (3 rounds per slice, 2 at PR). If you reach them often, the slices are too big or the acceptance criteria are vague: replan with smaller slices and sharper criteria.

**The agent skips asking questions.** Say so and restart the stage: `/wf-brainstorm` should ask one question at a time. Check `spec.md` has real open points; a spec that answers everything leaves nothing to ask.

**The context is getting long or the agent is losing track.** Start a new chat; each command's hand-off recommends when (for `/wf-build` and `/wf-pr` only in inline mode: in nested mode the build runs in subagents). State lives in `.workflow/active.env` and the work folder, so the next command picks up where you left off.

**My Cursor version doesn't show skills, subagents or hooks.** The kit uses Cursor skills, subagents and a `hooks.json` stop hook (v1, stop hook with followup_message and loop_count). Update Cursor to a version that supports them; check the Cursor docs for each feature.

**The researcher's output is opinionated or vague.** It should only see `questions.md`. Rewrite the questions as factual ones ("where is X handled?", "what calls Y?") and re-run `/wf-research`.

**I want to change the design halfway through the build.** Run `/wf-escalate` and choose rethink. Don't edit `design.md` silently: the decision log is how reviewers and auditors see why it changed.

## 15. Cheat sheet

One page: commands per track, who acts at each gate, and the limits.

| Track               | Commands in order                                                                                       | Your gates                                |
|---------------------|---------------------------------------------------------------------------------------------------------|-------------------------------------------|
| **Feature**         | `/wf-start` → `/wf-research` → `/wf-brainstorm` → `/wf-plan` → `/wf-build` (per slice) → `/wf-pr`                   | Spec, design, outline, code read (+ escalations) |
| **Bug**             | `/wf-start` (bug) → `/wf-debug` (reproduce, lock failing test, root cause) → `/wf-build` (one slice) → `/wf-pr` | Root cause + fix, code read (+ escalations) |
| **Small change**    | `/wf-start` → `/wf-plan` (one slice) → `/wf-build` → `/wf-pr`                                                   | Outline, code read (+ escalations)        |
| **Any, when stuck** | `/wf-escalate` → `/wf-brainstorm` (rethink) or `/wf-plan` (replan)                                            | Confirm revert, choose route              |
| **Kit update**      | `/wf-update` (checks for a newer kit, installs it with a backup)                                        | Confirm the install                       |

| Limit              | Value       | Then             |
|--------------------|-------------|------------------|
| Stop hook runs     | 5           | Escalate         |
| Slice review → fix | 3 rounds    | Escalate         |
| PR fix → re-run    | 2 rounds    | Escalate         |
| Planning rounds    | More than 3 | Revisit the spec |

- **Hand-offs**: every command ends by asking to continue. Same chat through planning and, in nested mode, through `/wf-build` and the code read; in inline mode a new chat for `/wf-build` and `/wf-pr`, with a proposed title like `feature/foo · /wf-build`.

- **Per slice** (run by that slice's orchestrator, in its own branch and worktree; independent slices in parallel): lock failing tests → implement (hook) → review scaled to the slice → acceptance verifier → commit on the slice branch → merged into your branch once build + tests pass on the merged code.

- **CI checks**: fast ones before each slice is approved, all local ones before the PR (`CI_CMD`, e.g. `make ci`, or found in the Makefile / `.github/workflows/`).

- **Review depth**: XS 1 light reviewer · S 1–2 · M 5 lenses + verifier · L split by lens and files, up to 12. High risk moves up a tier.

- **Branch review**: lenses → verify → rank. NIT: fix. IMPORTANT: fix (2 rounds). BLOCKER: escalate.

- **Always**: never loosen a locked test (an earlier slice's may be overridden only on a hard conflict, with a note); never go past a limit; the agent never merges.

- **Files**: `.workflow/<YYYY-MM-DD>-<slug>/` — `spec.md` or `bug-report.md`, `questions.md`, `research.md`, `design.md`, `outline.md`, `decisions.md`, `pr-description.md`, `locked-tests.txt`. Pointer: `.workflow/active.env`.

## 16. Credits

- Brainstorming, planning, build loop, TDD, debugging and review skills are adapted from [obra/superpowers](https://github.com/obra/superpowers) v7.0.2 (MIT, © 2025 Jesse Vincent). See `THIRD-PARTY-NOTICES.md` in the kit.

- The research → plan → implement structure and the short design/outline artifacts follow HumanLayer's RPI/CRISPY lessons.

- Hooks, skills and subagents follow the Cursor docs: `hooks.json` v1, the stop hook's followup_message and loop_count, skills in `skills/`, subagents in `.cursor/agents`.
