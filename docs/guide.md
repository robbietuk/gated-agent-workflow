# Agentic workflow guide

*Last updated: 2026-11-20*

## 1. What this is

This guide explains how to run software features and bug fixes through a staged, agent-assisted workflow in Grok Build (formerly Cursor). A kit of skills, subagents, a hook and templates lives in your repo; you drive it with /wf-\* commands. Every work item leaves a trail of short Markdown files in `.workflow/<YYYY-MM-DD>-<slug>/`. The aim is to let the agent do the building while you keep control of what gets built and what gets merged.

**Principle: manual where you think, agentic where it builds.**

| Who   | Owns         | In practice                                |
|-------|--------------|--------------------------------------------|
| You   | The **what** | Spec, design, outline, final code read     |
| Agent | The **how**  | Research, implement, test, self-review     |
| Tests | **Done**     | A slice is done when its locked tests pass |

## 2. The workflow at a glance

A feature runs through seven stages and a retro; you hold the gates, the agent does the work between them.

![Feature track: 7 stages and a retro, with escalation routes](media/image1.png)

Feature track · 7 stages and a retro, with escalation routes (source: `docs/src/media/flow.html`)

Work flows left to right, then down into the build; a hit limit, plan issue or BLOCKER goes to Escalate, which routes back to brainstorm (rethink) or plan (replan).

| \#  | Stage           | Command        | Owner                        | Input                                 | Output artifact                                                | Gate                                                      |
|-----|-----------------|----------------|------------------------------|---------------------------------------|----------------------------------------------------------------|-----------------------------------------------------------|
| 1   | Start           | `/wf-start`      | You (agent drafts questions) | Your request or bug report            | `spec.md` (or `bug-report.md`), `questions.md`, `.workflow/active.env` | Track chosen, spec agreed                                 |
| 2   | Research        | `/wf-research`   | Agent (researcher subagent)  | `questions.md` only                     | `research.md` (facts, file:line refs, no opinions)               | None                                                      |
| 3   | Brainstorm loop | `/wf-brainstorm` | You + agent                  | spec, research                        | `design.md` (~200 lines)                                         | **You approve design**                                    |
| 4   | Planning loop   | `/wf-plan`       | Agent drafts, you approve    | `design.md`                             | `outline.md` (vertical slices)                                   | **You approve outline** (then `/wf-build` sets `PHASE=build`) |
| 5   | Per-slice loop  | `/wf-build`      | Your chat + `wf.sh` + one verifier subagent | Every slice of `outline.md`   | Locked tests, code, one commit per slice, slice reports, `traceability.md`, `build-report.md` | Gate green on the exact tree, **verifier PASS** (you only on a brief) |
| 6   | PR loop         | `/wf-pr`         | Agent, then you              | Whole branch, `traceability.md`, `decisions.md` | Final CI, `pr-description.md`                             | **Your code read** (agent never merges)                   |
| 7   | Escalate        | `/wf-escalate`   | You                          | A brief: a cap, a plan issue or a STOP | Dated entry in `decisions.md`, work kept on a backup branch     | You pick resume, rethink or replan                        |
| 8   | Retro           | `/wf-retro`      | Agent, then you              | `.workflow/failure-history.tsv` (every red gate, CI failure, code-read finding, agent observation) | Numbered proposals, `retro-log.md`, accepted changes on a `wf/retro/<date>` branch | **You answer yes / no / later per item** |

After every PR, `/wf-retro` ranks what keeps failing in this repository and proposes at most 3 fixes, a check first and a written lesson last. Nothing changes without your yes. `SELF_AUDIT=false` turns the whole audit off. Section 11 has the outline; the full process is in [retro-audit.md](https://github.com/robbietuk/gated-agent-workflow/blob/main/docs/retro-audit.md).

### Definitions

- **Spec** (`spec.md`): what you want, why, and how you will know it is done. Written with you at `/wf-start`.

- **Research** (`research.md`): facts about the current code, with file:line references and no opinions. Written by the researcher subagent, which sees only `questions.md`, never the spec or design.

- **Design doc** (`design.md`): about 200 lines covering current state, desired end state, patterns to follow, decisions, open questions, and risks/hazards.

- **Outline** (`outline.md`): the plan as a list of vertical slices.

- **Slice**: one thin, end-to-end piece of work with an id, req IDs, acceptance criteria, tests to write, files likely touched and a risk flag.

- **Locked tests**: tests written from a slice's acceptance criteria, confirmed to FAIL, then committed by `wf.sh lock` as test(\<slice\>): lock failing tests. The files are listed in `locked-tests.txt` as `<slice>|<path>`. Nobody loosens them: every gate compares each one with the lock commit of the slice that locked it. A locked test that looks wrong is a plan problem, and the slice stops with a brief.

- **`wf.sh`**: the kit's script (in the `wf-build` skill's `scripts/` folder). It does everything that has a right answer: slice state, locking tests, the gate, recording verdicts, refusing a commit that is not green on the exact tree, briefs, traceability and the build report. The agent decides what code to write; the script decides whether it counts.

- **Gate** (`wf.sh gate`): build, tests, `LINT_CMD`, the slice's `verify: run` commands (which drive the real program), the locked-test check and the diff guard, logged with a hash of the exact files it checked.

- **Stop hook**: `stop-gate.sh` in the plugin's `hooks/` folder (or `.cursor/hooks/` after a copy install). A backstop: while a slice is implementing, it runs the gate when the writer stops and sends any failure back, up to 5 red runs. The commit gate holds even if the hook does not fire.

- **Verifier**: a fresh, read-only subagent that never saw the code being written. It checks one slice (or, with two or more slices, the whole branch) against the acceptance criteria, the design and the lenses, and returns PASS (the slice is committed), FIX (the chat fixes and the same verifier re-checks, at most 2 rounds) or STOP (you decide).

- **Slice report** (`slice-<id>-report.md`, written by `wf.sh commit`) and **build report** (`build-report.md`, `wf.sh report`): fixed-format summaries with exact counts.

- **Brief**: what the chat shows you when a slice cannot finish: the question, the evidence, what was tried, and numbered options with one recommended. `wf.sh brief` first keeps all the work on a `wf-backup/...` branch.

- **Escalate**: carry out your answer to a brief: resume the slice, rethink (brainstorm) or replan (plan). Run with `/wf-escalate`.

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

Every command ends by asking “Continue with the next command now?”. Say yes and it carries on in the same chat; say no and run the next command later, or in a fresh chat. It never moves on without a yes, with one exception: in `/wf-start` (feature or bug), approving `questions.md` is the yes, so it goes straight on to `/wf-research` (or `/wf-debug`). It also recommends where: keep going in the same chat through spec, research, brainstorm and plan, then a new chat for `/wf-build` (and again after about three slices), and for `/wf-pr` if the chat is long. Every stage reads its inputs from `.workflow/`, so a new chat loses nothing and keeps the agent's context small.

Each stage names the chat it runs in, `<topic> · /wf-<stage>`: the branch when you are on a feature branch (`feature/<slug> · /wf-build`), otherwise the work-item folder (`<YYYY-MM-DD>-<slug> · /wf-build`). When a hand-off recommends a new chat, it proposes that title. Grok Build renames the chat itself where its rename tool is available; otherwise, and in Claude Code (`/rename <title>`), the skill prints the title for you to set.

1.  **Start: `/wf-start`**

    - You: describe the feature; confirm the Feature track; agree `spec.md` (what, why, done).

    - Agent: creates the work folder, writes `.workflow/active.env` (WORK_DIR, TRACK, PHASE, SLICE), drafts `questions.md` from the spec. When you approve the questions, it starts research without asking again.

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

5.  **Build: `/wf-build`** (all slices, one at a time)

    - Your chat writes each slice on the work item branch (`wf/<work-item>`), in outline order. For each slice: `wf.sh slice-start`; write the failing tests; `wf.sh lock` (refuses tests that already pass); implement until `wf.sh gate` is GREEN (the stop hook re-runs the gate when the chat stops); `wf.sh evidence` and one **verifier** subagent; `wf.sh verdict`; on PASS `wf.sh commit`, which refuses unless the gate is green on the exact tree. FIX: the chat fixes and the same verifier is resumed. MINOR findings are parked with `wf.sh note`. With two or more slices a branch verifier runs at the end.

    - You: nothing, unless a slice stops with a brief. At the end you read `build-report.md`.

    - Files: `locked-tests.txt`; `slices/<id>.env`, `runs/gate-<id>.log` and `slice-<id>-report.md` per slice; `traceability.md`; `build-report.md`; one commit per slice with `Req-IDs:`, `Verified-by:` and `Gate:` trailers.

    - Parallel work: run different work items at once with Grok Build's own worktree agents (one chat each). Inside one work item, keep one writer: parallel subagents cost several times the tokens and make conflicting choices. `BUILD_MODE=subagent` moves the writing into one `slice-builder` subagent if your chat gets too long; in Claude Code the chat writes and the Stop hook gates it.

6.  **PR loop: `/wf-pr`**

    - Agent: re-runs the gate on the final tree, runs the full CI once (locally or on the remote), writes `pr-description.md` as a short briefing (Why, What changed, Scope, Tradeoffs, Blast Radius, Verification, at most 40 lines, checked by `wf.sh pr-check`) with the `traceability.md` table folded below it, and updates the findings ledger.

    - You: read the code and tick off any plan changes made without you; approve or send back. Nits are fixed in the PR.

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

- Risky slices are flagged so the verifier, and you when you read the slice reports, know where to look hardest.

## 5. Bug walkthrough

A bug goes from report to PR through a locked regression test and a root cause you approve; there is no design or outline stage unless the root cause demands one.

1.  **`/wf-start` (bug)**: you and the agent write `bug-report.md` in place of `spec.md`: what happens, what should happen, how to trigger it, req IDs affected. The agent drafts `questions.md`.

2.  **Reproduce** (`/wf-debug`): the agent reproduces the failure and records how.

3.  **Lock a failing regression test**: the agent writes a test that shows the bug and runs `wf.sh lock S1 <test>`, which confirms it **fails**, commits test(S1): lock failing tests and records it.

4.  **Root cause with evidence**: logs, traces, file:line references and the chain from cause to symptom. No guesses.

5.  **You approve root cause + fix approach.** This is the bug track's design gate.

6.  **One-slice build loop** (`/wf-build`): implement until the gate is green, one verifier, commit.

7.  **PR loop** (`/wf-pr`): final CI, PR description, your code read.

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

3.  `/wf-build`: lock tests, implement until the gate is green, one verifier, commit.

4.  `/wf-pr`: final CI, PR description, your code read.

If the work grows past 1–3 files or turns up a real design choice, escalate and move it to the Feature track.

## 7. Gates and loops

There are four human gates; each has a short checklist. The agent-run loops between them (implement, verifier fix rounds) are bounded by limits (section 8).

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

**Slice check** (end of each slice in `/wf-build`; `wf.sh` and the verifier check this, you only see it on a brief)

- [ ] Gate green on the exact tree being committed (build, tests, lint, locked tests, diff guard)

- [ ] Locked tests failed before (lock log), pass now

- [ ] Every `verify: test` criterion has a test that would fail if the behaviour broke

- [ ] No changes outside the slice's goal; design patterns followed

**Final code read** (end of `/wf-pr`)

- [ ] PR description says why, what changed, what is out of scope, the blast radius and the evidence; every req ID is in its traceability block

- [ ] Verifier findings resolved; parked notes and manual checks read; plan changes ticked off

- [ ] Code reads clearly; error paths handled

- [ ] Matches `design.md`; any drift is in `decisions.md`

- [ ] You merge; the agent never does

Ticks in this doc are shared; copy a list into your notes or PR to use it per item.

## 8. Iteration limits

Every agent loop has a hard limit; hitting it means a brief to you, not trying harder.

| Loop                  | Limit                | On limit                                      | Enforced by       |
|-----------------------|----------------------|-----------------------------------------------|-------------------|
| Red gate runs         | 3 per slice          | Brief                                         | `wf.sh` (`MAX_STOP_RUNS`) |
| Same failure in a row | 3 runs (only matters if you raise the red-run cap) | Brief, early                                  | `wf.sh` (`MAX_SAME_FAILURE`) |
| Verifier fix rounds   | 1 per slice, 1 for the branch | Brief                                | `wf.sh` (`MAX_VERIFY_ROUNDS`) |
| Brainstorm, planning  | None (you are in it) | More than 3 planning rounds: revisit the spec | You               |

When a fix does not work, the agent attacks the premise before trying another. From the second red gate
run on (not for the diff guard, whose cause is the line it names) `wf.sh gate` prints `PREMISE`: the
agent writes down the one sentence its fix assumed, tests it with a probe that would come out differently if it were false, and records it with
`wf.sh note <S> premise "<premise> - <probe> - held|false"`. A brief then shows what was assumed and what
was checked, and `/wf-retro` lists false premises as rule candidates.

The numbers live in `.workflow/config.env`. They are low on purpose: a problem the agents cannot fix quickly reaches you early, with a brief that says what was tried. Grok Build's loop_limit (20) is only a backstop, so keep MAX_STOP_RUNS below 20.

**Never keep going past a limit. Never edit or loosen a locked test.** A limit hit is information: the plan, the design or the spec is wrong somewhere, and more attempts will hide that.

## 9. Escalation

Escalation is the planned exit from a loop that is not converging: keep the work, record what you learned, and let you choose the route.

**The brief.** When a slice cannot finish (a cap, a STOP verdict, a locked test that looks wrong, a slice too large, or any doubt about what you want), the chat runs `wf.sh brief`. It keeps every change, committed or not, on a `wf-backup/<work-item>/<slice>-<n>` branch without touching your files, sets `PHASE=escalated` and writes the brief into `decisions.md`, and the chat shows it and stops.

A brief is written for someone coming back cold from other work, so it stands alone and always reads in the same order: **what we're doing** (one line), **what we've done** (each slice, what is in place, every attempt and why it did not work), **what we're stuck on** (with the evidence quoted), **why we're stuck** (opinion, marked as such) and **what we need from you** (the decision as one statement, 3 options, one recommended). `wf.sh` fills the context, progress, counts and evidence; the agent fills the rest, and `wf.sh unfilled brief` catches any field left empty. Reply with a number or in your own words.

**What `/wf-escalate` does with your answer**

- **Resume**: the plan holds and the slice is close. Your hint goes into the slice; `/wf-build` resumes it with its work in place and a fresh budget.

- **Replan** → `/wf-plan`, or **rethink** → `/wf-brainstorm`. If a slice must restart from its base, the agent proposes the exact git commands and runs them only once you confirm.

- Every decision is logged in `decisions.md`, and `/wf-pr` lists every plan change made since you approved the outline as a checklist at your code read.

**The closing summary.** The very last step of `/wf-pr`, after your approval and the retro audit, is `wf.sh summary`. It writes `summary.md` in the work item from the template `.workflow/kit/templates/summary.md`: what we did (each slice, its result and commit), how we did it (the approach, and every decision and escalation with how it was answered), the checks, what the retro proposed and what you said, and what we need from you (each action with its command or link, or "nothing"). Edit the template to change the format.

**Rethink or replan?**

| Choose                   | When the problem is                                                                                     | Example                                                                    |
|--------------------------|---------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------------|
| **Rethink** → brainstorm | The approach or design is wrong; a hazard or constraint was missed; a bug's root cause is a design flaw | Config apply and sync both own the device profile with no locking strategy |
| **Replan** → plan        | The design holds but the slicing is wrong: a slice too big, wrong order, missing slice, wrong tests     | Slice 3 needs a schema change that slice 2 should have made                |

If you cannot tell, rethink: a cheap design check beats a second failed plan.

**Example brief** (`decisions.md`, made up to show the format)

\## 2026-11-20 - Brief: S3 - verify-round cap  
- Status: waiting for the user

**What we're doing.** Work item 2026-11-18-profile-sync (feature), slice S3 (3 of 4): sync applies the device profile without losing local edits. Branch `feature/profile-sync`.

**What we've done.**
- S1: done (4f2a91c) - profile is read from the device on connect
- S2: done (b81c07e) - local edits are saved to the profile store
- S3: this slice, stopped here. Sync merges remote and local profiles; the locked tests for AC1 and AC2 pass.
- Attempts on S3 (from the event log): 1 red gate run(s) and 2 green (cap 2); verifier 2 FIX / 0 PASS / 0 STOP (cap 1 fix round(s)); 0 earlier brief(s).
- Tried: a lock around the profile write (the verifier showed sync still reads half-written state); writing to a temp copy and swapping (fixed the race, but a config apply during the swap is lost).

**What we're stuck on.** Config apply and sync both write the device profile, and the design says nothing about which one wins.
- Verifier's last finding: config apply during sync loses the applied value (CFG-14), `sync.py:88`

**Why we're stuck.** In our reading this is a design gap, not a code bug: any fix picks an owner for the profile, and that is your call (CFG-12 and CFG-14 both touch it).

**What we need from you.** Who owns the device profile while a sync is running?
1. Sync owns it; config apply waits for sync to finish (recommended) - a small design change, then S3 resumes (`/wf-brainstorm`, then `/wf-build`).
2. Config apply wins; sync retries afterwards - S3 is replanned with a retry criterion (`/wf-plan`).
3. Keep both and record the conflict as a known limitation - S3 resumes as is; you sign it off at the code read.
Or reply with your own instruction. Safe: the work is kept on `wf-backup/2026-11-18-profile-sync/S3-1`; nothing was reset or deleted.

- Decision: 1, sync owns the profile; added a single-writer rule to `design.md` (rethink)

## 10. Code review

Deterministic checks are the gate; one fresh reader judges what they cannot see; your code read is the final check.

|                           | Slice check (`/wf-build`)                 | Branch check (end of `/wf-build`, 2+ slices) |
|---------------------------|-------------------------------------------|-----------------------------------------------|
| Checker                   | One `verifier` subagent, `SCOPE=slice` (read-only) | One `verifier`, `SCOPE=branch` (read-only) |
| Compares against          | The slice in `outline.md` and `design.md` | `design.md` and every slice                    |
| Looks for                 | Criteria met with tests that would fail, design followed, lenses | Slices that clash, contracts changed in one slice and used the old way in another |
| Skips                     | Style, lint, types: the gate proved those | Same                                           |
| On a code issue           | FIX: the chat fixes, the same verifier re-checks (max 1) | Same                              |
| On a plan issue / BLOCKER | STOP: a brief to you                      | Same                                           |

### Why one verifier and not many

LLM reviewers are not a strong gate on their own: in published studies they accept a large share of wrong patches, and reviewers from the same model family miss the same things. Adding more of them adds tokens faster than it adds catches. So the kit moves everything checkable into the gate (tests, lint, locked tests, diff guard), keeps one fresh reader for what is left, and repeat findings become lint rules (`/wf-rule`). For high-risk work, give the verifier a different model family from your chat.

The tier of a slice (changed lines and files, `.workflow/kit/scaling.md`) decides only how closely the verifier reads; a tier L slice is too big and is briefed for a split. Research still scales from one researcher to four in parallel.

### The repo's own CI checks

Your CI pipeline already defines what passing means in this repo, so the workflow runs it locally and reviewers read it.

- **Finding the checks.** If `CI_CMD` is set (for example `make ci`), that is the entry point. Otherwise the agent reads the `Makefile` (targets such as `ci`, `check`, `lint`, `test`), `.github/workflows/` (jobs that run on pull requests and their steps), and other CI config, and writes the list to `.workflow/ci-checks.md`. Checks that need hardware, secrets or special runners are marked CI only.
- **Running them.** At every gate: the fast checks in `LINT_CMD` (format, lint, static analysis). Once, in `/wf-pr`: `CI_CMD` or every check that can run locally, on the whole branch (or the remote pipeline, `FINAL_CI=remote`). Results go in the PR description, with the CI-only checks listed so you know what the real pipeline still has to prove.
- **Reviewing them.** The verifier flags changes that would fail a CI check the local run could not cover (a stricter flag, another platform, a coverage threshold), new tests CI would not pick up, and any change that weakens CI (`|| true`, `continue-on-error`, skipped tests, lowered thresholds).
- **Never** silence a check, add a suppression or lower a threshold to get green without your agreement, logged in `decisions.md`.

### What the verifier checks

1.  **Each acceptance criterion**: its locked test would fail if the behaviour broke (it names the line), and the code delivers it.

2.  **Design**: the change follows the design's patterns and interfaces; nothing outside the slice's goal.

3.  **Lenses**, where the diff touches them: safety/hazard, concurrency, error handling, compatibility/config, traceability.

4.  **Severity**: BLOCKER (the plan must change: a brief), IMPORTANT (fix in this slice), MINOR (parked for your code read). Every finding needs a concrete failing input with `file:line`.

5.  **Checkable findings**: a finding a lint rule could catch is tagged, counted in the findings ledger, and turned into a rule once it repeats.

### Example finding (illustrative)

> **BLOCKER · concurrency** — ConfigStore::apply() (slice 2) writes the device profile while SyncSession::send() (slice 4) can read it. Each slice passed its own check. Failure: a sync during apply sends a half-old, half-new config. Req CFG-12.

This is a made-up example to show the format. Note the parts: severity, lens, the code locations and slices, why the slice checks missed it, a concrete failure scenario, and the req ID. A BLOCKER like this stops with a brief, usually answered with a rethink.

## 11. Self-correcting audit

The workflow learns from its own failures, so the same mistake does not keep coming back. It only proposes; nothing changes in the repo without your yes. The full process, with the research behind it: [retro-audit.md](https://github.com/robbietuk/gated-agent-workflow/blob/main/docs/retro-audit.md).

1.  **Record.** `wf.sh` writes every red gate, locked-test edit, cap, verifier FIX or STOP and brief to `.workflow/failure-history.tsv`, each with a stable key (`lint:E501`, `test:tests/test_x.py::test_y`). `/wf-pr` adds each failing final-CI check and each thing you send back at the code read (`wf.sh record`). Agents add what they noticed while it is still in context (`wf.sh observe`): each slice its own redos, `/wf-pr` the trends across the work item. Observations count as weaker evidence.

2.  **Rank and propose.** `/wf-retro` runs at the end of every `/wf-pr` (and by hand any time). It ranks what keeps failing across work items, reads the code behind the big repeat offenders, and proposes at most 3 fixes (7 by hand) at the strongest layer: a `/wf-rule` rule, a fast check moved into `LINT_CMD`, a work item for a brittle test, or a line in `.workflow/lessons.md` as the last resort. Each proposal says how you will know it worked: its keys stop appearing.

3.  **You decide.** Answer yes, no or later per proposal, and add your own observations. Accepted changes go on a `wf/retro/<date>` branch; no check is ever loosened. A rejected idea stays quiet until it spreads again, and an accepted fix that fails again is flagged REGRESSED.

4.  **Rules are proven and trialled.** `/wf-rule` turns a repeat finding into a lint rule, banned API or import boundary with a fix-it message. Before it is kept, `retro.sh --replay` runs it against the real failing code it targets (it must flag it) and recent merged code (it must pass). It then runs as a **candidate** for `RULE_TRIAL_ITEMS` (3) work items. After the trial you choose: **promote** it to an error on all code, **keep it on trial**, **revise** it (you say what it should catch; it goes back into a fresh trial) or **drop** it. Every audit re-checks each rule (WORKING, NOT WORKING, COSTLY, QUIET), and removing one needs your yes to that rule alone.

5.  **The gate checks itself.** Every `GATE_AUDIT_EVERY` (10) work items, `/wf-retro` has the read-only verifier independently check that the gate still catches what it should, and writes the result to `.workflow/gate-audit.md`.

Related commands: `/wf-audit` lists which formatters, linters, type checkers and analyzers each language in the repo has and proposes `LINT_CMD` and `CI_CMD`; `/wf-rule` adds a rule by hand. `SELF_AUDIT=false` in `.workflow/config.env` turns the whole audit off (no history, no retro); the gates, lessons and rules keep working.

## 12. Medical-device notes

The workflow produces evidence that fits a regulated process, but it does not make anything compliant by itself.

| Practice                 | What the kit gives you                                                                                           |
|--------------------------|------------------------------------------------------------------------------------------------------------------|
| **Traceability**         | Req IDs on every slice in `outline.md`, on the tests written for it, and in the PR description's "req IDs covered" |
| **Executable spec**      | Locked tests: written from acceptance criteria, shown to fail first, committed by `wf.sh lock`, never loosened       |
| **Audit trail**          | `decisions.md`: dated entries of trigger, what was learned, decision and affected req IDs; summarised in the PR    |
| **Human design control** | Design approval (or root-cause approval for bugs) is a mandatory human gate                                      |
| **Human code review**    | Your PR code read is mandatory; the agent never merges                                                           |
| **Risk visibility**      | Risks/hazards section in `design.md`; risk flag per slice; a safety/hazard lens in branch review                   |

**Map it to your own process.** Work with your QA team to map each stage and artifact onto your SDLC procedures (for example, IEC 62304 activities for software development planning, requirements, design, verification and problem resolution). Decide together which .workflow/ files are records, where they are archived, and who signs what. Treat agent output as a draft that a qualified engineer reviews, as you would any other tool output.

## 13. Setup

The kit is one plugin for Grok Build and Claude Code. Install it once, then let `/wf-start` set up each repo.

1.  **Install the plugin**, one of four ways:
    - **Team marketplace** (best for a team): in the Grok Build dashboard, **Plugins & MCPs → Team marketplaces → New marketplace → Import from a repository**, paste `https://github.com/robbietuk/gated-agent-workflow`, then in Grok Build open **Customize** and install **gated-agent-workflow**.
    - **Local plugin** (just you): copy (not symlink) the repo's `plugin/` folder to `~/.cursor/plugins/local/gated-agent-workflow` and reload the window. Your organisation may need to allow local plugins.
    - **Claude Code**: `/plugin marketplace add robbietuk/gated-agent-workflow`, then `/plugin install gated-agent-workflow@gated-agent-workflow`. Skills are typed as `/gated-agent-workflow:wf-start` and so on; a session-start hook adds the guardrails and maps the names, and "new chat" means `/clear`.
    - **Copy into a repo** (no plugins): `bash tools/install-into-repo.sh /path/to/repo` puts the skills, subagents, rule and hook in the repo's `.cursor/` and sets up `.workflow/`.

    The plugin contains 12 skills: the 8 workflow stages, `/wf-audit` and `/wf-rule` (checks and rules), `/wf-retro` (the audit after each PR) and `/wf-update` (which updates the kit itself); 3 subagents (the read-only `verifier` and `researcher`, and the optional `slice-builder` for `BUILD_MODE=subagent`), the `wf.sh` script, the stop hook and the always-on rule.

2.  **Run `/wf-start` in the repo.** On first use it creates `.workflow/config.env` and `.workflow/kit/` (scaling tiers, CI procedure, templates) and asks for `TEST_CMD`, `BUILD_CMD` and `CI_CMD` (for example `make ci`). Leave the MAX\_\* limits at their defaults to start. After a plugin update it offers to refresh `.workflow/kit/` and never overwrites your settings; run `/wf-start` with no description to only refresh.

3.  **Requirements**: Grok Build, or Cursor 2.4 or later from before the rename (2.5 or later for plugins), a trusted workspace (Grok Build runs hooks only there), and `bash` and `git` on the PATH Grok Build uses; on Windows that means Git Bash or WSL. An enterprise admin can restrict plugins, hooks, skills or subagents.

4.  **Commit `.workflow/config.env`, `.workflow/kit/` and `.workflow/ci-checks.md`** so the whole team gets the same settings.

5.  **Keep it up to date with `/wf-update`** (local plugin or copy install). It checks for a newer release, shows the files that would change, and on your yes backs up the old copy and installs the new one. It downloads with `git` (an internal mirror works too) or plain HTTPS; if your network blocks both, download the .zip in a browser and give `/wf-update` its path. Marketplace installs update themselves.

### First-run checklist

- [ ] The plugin shows as installed in Grok Build (or, after a copy install, the files are in `.cursor/`)

- [ ] `/wf-start` created `.workflow/config.env` and `.workflow/kit/`

- [ ] BUILD_CMD and TEST_CMD each run cleanly from the repo root in a terminal

- [ ] Typing /wf- in Grok Build chat lists the 12 skills (the eight stages, `/wf-audit`, `/wf-rule`, `/wf-retro` and `/wf-update`)

- [ ] The three subagents (verifier, researcher, slice-builder) appear in Grok Build

- [ ] Pick a Small change; run `/wf-start` and see `.workflow/<YYYY-MM-DD>-<slug>/` and `.workflow/active.env` appear

- [ ] `bash <wf-build skill folder>/scripts/test-wf.sh` and `bash <hooks folder>/test-stop-gate.sh` print only PASS lines

- [ ] During `/wf-build`, the stop hook runs the gate when the chat stops with a red tree (`runs/gate-<slice>.log` updates and the failure comes back as a follow-up)

- [ ] Locked tests commit appears as test(\<slice\>): lock failing tests

- [ ] Decide with your team whether .workflow/ work folders are committed or archived elsewhere

## 14. Rolling it out

Start strict and relax only when the numbers say the agent has earned it.

1.  **Phase 1 — read every slice.** For a team new to the kit, pick a few small changes and bugs first, then a feature. Read every slice report and the verifier's verdict closely, and note where you disagree.

2.  **Phase 2 — read by exception.** Once briefs per item are falling and you agree with the verifier's calls, read `build-report.md` and look hardest at slice 1 (the thin end-to-end slice) and any slice that used fix rounds or many gate runs. The design gate and the final code read never relax.

3.  **Review the numbers monthly** and move back to Phase 1 if they get worse.

| Metric                                                           | What it tells you                                          | Good direction                     |
|------------------------------------------------------------------|------------------------------------------------------------|------------------------------------|
| Escalations per item                                             | Whether designs and outlines are good enough to build from | Down                               |
| Rework after PR (changes asked at your code read or after merge) | Whether gates are catching problems early                  | Down                               |
| Time from approved outline to PR                                 | Whether the build loop is flowing                          | Down, without the other two rising |

## 15. Troubleshooting and FAQ

Most problems come from setup, a skipped gate, or a context that has grown too long.

**The stop hook doesn't fire.** Check the plugin is installed and enabled (or, after a copy install, that `.cursor/hooks.json` points both `stop` and `subagentStop` at `.cursor/hooks/stop-gate.sh`); the hook gates your chat's `stop` with `BUILD_MODE=chat` and only the slice-builder's `subagentStop` with `BUILD_MODE=subagent`, so check `BUILD_MODE` in `.workflow/config.env`; it is a backstop, and `wf.sh commit` still refuses a slice that is not green; if a plugin install's hook never fires, use the copy install for now; check the script is executable (`chmod +x`); check the workspace is trusted and Grok Build is 2.4 or later; on Windows, check Git Bash or WSL is installed. Run BUILD_CMD and TEST_CMD by hand to confirm they work.

**The agent edited a locked test.** The gate fails and prints the commands to keep the edit in a stash and restore the test. If the test really is wrong, that is a plan issue: `wf.sh brief <slice> "locked test wrong"`, then replan.

**Review keeps looping.** The limits stop it (3 rounds per slice, 2 at PR). If you reach them often, the slices are too big or the acceptance criteria are vague: replan with smaller slices and sharper criteria.

**The agent skips asking questions.** Say so and restart the stage: `/wf-brainstorm` should ask one question at a time. Check `spec.md` has real open points; a spec that answers everything leaves nothing to ask.

**The context is getting long or the agent is losing track.** Start a new chat; each command's hand-off recommends when (a new chat for `/wf-build`, and again after about three slices). State lives in `.workflow/active.env` and the work folder, so the next command picks up where you left off.

**My Grok Build version doesn't show skills, subagents or hooks.** The kit uses Grok Build skills, subagents and a `hooks.json` stop hook (v1, stop hook with followup_message and loop_count). Update Grok Build to a version that supports them; check the Grok Build docs for each feature.

**The researcher's output is opinionated or vague.** It should only see `questions.md`. Rewrite the questions as factual ones ("where is X handled?", "what calls Y?") and re-run `/wf-research`.

**I want to change the design halfway through the build.** Run `/wf-escalate` and choose rethink. Don't edit `design.md` silently: the decision log is how reviewers and auditors see why it changed.

## 16. Cheat sheet

One page: commands per track, who acts at each gate, and the limits.

| Track               | Commands in order                                                                                       | Your gates                                |
|---------------------|---------------------------------------------------------------------------------------------------------|-------------------------------------------|
| **Feature**         | `/wf-start` → `/wf-research` → `/wf-brainstorm` → `/wf-plan` → `/wf-build` (per slice) → `/wf-pr`                   | Spec, design, outline, code read (+ escalations) |
| **Bug**             | `/wf-start` (bug) → `/wf-debug` (reproduce, lock failing test, root cause) → `/wf-build` (one slice) → `/wf-pr` | Root cause + fix, code read (+ escalations) |
| **Small change**    | `/wf-start` → `/wf-plan` (one slice) → `/wf-build` → `/wf-pr`                                                   | Outline, code read (+ escalations)        |
| **Any, when stuck** | brief → `/wf-escalate` → resume, `/wf-brainstorm` (rethink) or `/wf-plan` (replan)                          | Pick an option, or say what you want      |
| **Kit update**      | `/wf-update` (checks for a newer kit, installs it with a backup)                                        | Confirm the install                       |
| **After each PR**   | `/wf-retro` (automatic at the end of `/wf-pr`; by hand any time)                                        | Yes / no / later per proposal             |
| **Checks and rules**| `/wf-audit` (which checks the repo gives agents) → `/wf-rule` (turn a repeat finding into a check)       | Pick what to add                          |

| Limit              | Value       | Then             |
|--------------------|-------------|------------------|
| Red gate runs      | 2 per slice | Brief            |
| Same failure       | 2 in a row  | Brief            |
| Verifier fix rounds| 1           | Brief            |
| Planning rounds    | More than 3 | Revisit the spec |

- **Hand-offs**: every command ends by asking to continue. Same chat through planning; a new chat for `/wf-build` (and after about three slices), with a proposed title like `feature/foo · /wf-build`.

- **Per slice** (one at a time, on the work item branch): `wf.sh slice-start` → failing tests → `wf.sh lock` → implement until `wf.sh gate` is GREEN → `wf.sh evidence` → one verifier → `wf.sh verdict` → `wf.sh commit`.

- **CI checks**: fast ones (`LINT_CMD`) at every gate, the full CI once in `/wf-pr` (`CI_CMD`, e.g. `make ci`, or found in the Makefile / `.github/workflows/`).

- **Checks**: one verifier per slice; one branch verifier with 2+ slices. MINOR: parked. IMPORTANT: fix (1 round). BLOCKER: brief. A tier L slice is split.

- **Always**: never loosen a locked test; never go past a limit; never throw work away; the agent never merges.

- **Files**: `.workflow/<YYYY-MM-DD>-<slug>/` — `spec.md` or `bug-report.md`, `questions.md`, `research.md`, `design.md`, `outline.md`, `decisions.md`, `pr-description.md`, `summary.md`, `locked-tests.txt`. Pointer: `.workflow/active.env`.

## 17. Credits

- Brainstorming, planning, build loop, TDD, debugging and review skills are adapted from [obra/superpowers](https://github.com/obra/superpowers) v7.0.2 (MIT, © 2025 Jesse Vincent). See `THIRD-PARTY-NOTICES.md` in the kit.

- The research → plan → implement structure and the short design/outline artifacts follow HumanLayer's RPI/CRISPY lessons.

- Hooks, skills and subagents follow the Grok Build docs: `hooks.json` v1, the stop hook's followup_message and loop_count, skills in `skills/`, subagents in `.cursor/agents`.
