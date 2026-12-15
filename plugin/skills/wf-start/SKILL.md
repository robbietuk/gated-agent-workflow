---
name: wf-start
description: Starts a new work item in the gated agent workflow - picks the track (feature, bug or small) and co-writes the spec or bug report with the user. Use when the user runs /wf-start, asks to begin a feature, bug fix or small change, or the repo has no .workflow/ setup yet.
---

# wf-start: triage, work folder, spec

You and the user decide **what** gets built. You write nothing but workflow artifacts in this skill:
no product code, no tests, no design.

## 0. Set up the repo (first run, or after a plugin update)
The workflow keeps its per-repo files in `.workflow/`, copied from this skill's `kit/` folder. If
`.workflow/config.env` is missing (a new repo, or one on the older copy-in kit) or `.workflow/kit/VERSION`
differs from `kit/VERSION` (the plugin was updated): read `references/setup.md` and do the case that
matches first. Otherwise go straight to step 1.

**No work item given** (the user ran `/wf-start` with no description, for example just to refresh the kit
after a plugin update): do this step only, then report what was set up or refreshed (or that the repo is
already up to date) and stop. Do not create a work folder or change `.workflow/active.env`. If they want
to start something, they say what.

## 1. Check for active work
Read `.workflow/active.env` if it exists. If it points at a work item, tell the user which one
(`WORK_DIR`, `PHASE`) and ask: start the new item (the old folder stays as it is and can be resumed by
pointing `active.env` back at it) or continue the old one? Wait for the answer.

## 2. Triage the track
Pick one from the user's request, say which and why in one line, and let them override:

| Track | When | Flow |
|---|---|---|
| **feature** | new or changed behaviour worth designing | spec -> research -> brainstorm -> plan -> build -> PR |
| **bug** | existing behaviour is wrong | bug report -> /wf-debug (reproduce, failing regression test, root cause) -> build -> PR |
| **small** | about an hour, 1-3 files, no new behaviour worth designing | spec -> one-slice outline -> build -> PR |

If it is unclear (for example "it's a bug but the fix changes behaviour"), ask **one** question and wait.

## 3. Create the work folder
- Slug: 2-5 lowercase words joined by hyphens from the title. Date: today, `YYYY-MM-DD`.
- `WORK_DIR=.workflow/<YYYY-MM-DD>-<slug>` (append `-2` if it exists).
- Copy from `.workflow/kit/templates/`: feature/small -> `spec.md`; bug -> `bug-report.md`. Always copy
  `decisions.md`. Create an empty `questions.md`. Other artifacts are created by later skills.
- Write `.workflow/active.env` (overwrite) exactly as plain lines:
  ```
  WORK_DIR=.workflow/<YYYY-MM-DD>-<slug>
  TRACK=feature|bug|small
  PHASE=start
  SLICE=
  LOCK_SHA=
  DEV_BRANCH=
  ```
- Suggest a branch name (`feature/<slug>` or `bugfix/<slug>`). Create it only if the user says yes.
- Name this chat for this stage (rule: **Chat titles**), now that the work item and any branch exist.

## 4. Co-write the spec (or bug report) with the user
First restate the request in your own words (what changes for whom, and how anyone will see it is
done) and let the user correct it. Then ask **one question at a time**, each built on the last answer. Prefer a concrete proposal they can correct
over an open menu. Never ask what the repo or their message already answers; look first.
- **Spec:** what, why, "done when" (observable, testable statements with req IDs), out of scope, constraints.
- **Bug report:** observed, expected, steps to reproduce, environment / device / firmware, severity,
  linked requirement and hazard IDs. Leave the Investigation section for /wf-debug.
- Ask for requirement / hazard IDs explicitly; regulated work needs traceability. "None yet" is a valid answer.
- Write the file as you go. When it is complete, show it and ask "Anything wrong or missing?" Revise until
  the user approves. Record the approval as a dated entry in `decisions.md`.

## 5. Draft questions.md
From the approved spec/bug report, write 5-15 **factual questions about the current code** that the design
or fix will depend on. Rules (the researcher sees only this file):
- Ask about what exists, never about what to build. Bad: "How should we add retry?" Good: "Where are
  serial-port writes issued and how are write errors handled today?"
- Do not leak the plan or solution. Name components, behaviours, files, symbols, data flows, tests, config.
- One question per line, numbered. Show the list and ask the user to approve it; they may add or cut
  questions. Say that their approval starts the next stage (feature: "Approve these and I'll start
  `/wf-research`."; bug: `/wf-debug`).
- Small change: 0-5 questions is fine; research is optional.

## 6. Hand off
Set `PHASE` in `.workflow/active.env`. For feature and bug, the user's approval of `questions.md` is their
yes to the next stage (rule: **Hand-off**), so do not ask again: say in one line what this stage produced
(the spec or bug report and `questions.md`, in `WORK_DIR`) and which stage starts now, then read the next
skill and follow it in this chat. Stop instead only if the user asked to stop after the spec.
- **feature:** `PHASE=research`. "Starting `/wf-research`." Then follow `/wf-research`.
- **bug:** `PHASE=research`. "Starting `/wf-debug`." Then follow `/wf-debug`.
- **small:** `PHASE=plan`. Ask: "Continue with `/wf-plan` now? (one-slice outline). Optional first: `/wf-research`."

## Never
- Write product code or tests here.
- Ask several questions in one message.
- Put solution ideas in `questions.md`.

Question style adapted from obra/superpowers brainstorming (MIT).
