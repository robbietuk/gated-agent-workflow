# Build report: <work item>

<!-- Written by /wf-build (the scheduler in the user's chat) at the end of each run. Kept short: the
     details are in each slice report. Saved as $WORK_DIR/build-report.md. -->

- **Work item:** <WORK_DIR>
- **Run:** <YYYY-MM-DD HH:MM>, slices <first>-<last> of <total>
- **Result:** all slices done | stopped for escalation | paused (resume with /wf-build)

## Slices
| Wave | Slice | Goal | Verdict | Review rounds | Stop-hook runs | Merged | Report |
|---|---|---|---|---|---|---|---|
| 1 | S1 | <goal> | APPROVE | 1/3 | 2/5 | <merge sha> | slice-S1-report.md |
| 2 | S2 | <goal> | APPROVE | 0/3 | 1/5 | <merge sha> | slice-S2-report.md |
| 2 | S3 | <goal> | APPROVE | 1/3 | 1/5 | <merge sha> | slice-S3-report.md |

## Lock overrides
<!-- Tests locked by an earlier slice that a later slice changed on a hard conflict (lock-overrides.txt). Otherwise: "None." -->
- <file> - locked by <slice>, overridden by <slice> (<sha>) - <why>

## Needs you
<!-- Only when the run stopped for escalation (escalation-triage said STOP, or the trigger needs a person).
     Otherwise: "Nothing." This is the escalation brief: the user reads it cold, so plain words, under 15 lines. -->
- **Question:** <the one question you must answer>?
- **What stopped:** <SLICE> "<goal>" at <stage>, trigger <stop-hook cap | review-round cap | plan issue from review | acceptance verifier | locked test wrong | locked tests edited | same failure | merge conflict | dirty tree | worktree setup | no subagents | integration failure | PR-fix cap | branch review BLOCKER>
- **What happened:** <two or three lines, evidence first>
- **Why the agents cannot fix it:** <triage's reason, or "needs a person: <trigger>">
- **Already tried:** <review rounds n/N, stop-hook runs n/N, triage RESUME/REPLAN n/N>
- **Safe so far:** <slices merged>; <SLICE>'s work is kept on <branch> (<wip sha or "no wip">); nothing else runs until you answer.
- **Options:**
  1. <option> (recommended) - <what happens next, and the /wf-* command>
  2. <option> - <what happens next>
- **To answer:** reply with an option number. `/wf-escalate` then sets the slice aside (you confirm any git command) and takes you to the route you picked.

## Resolved without you
<!-- Escalations that escalation-triage resolved this run (RESUME or REPLAN). Otherwise: "None."
     Check plan amendments at your code read: the full Was/Now text is in decisions.md. -->
| Slice | Trigger | Triage | What changed | decisions.md |
|---|---|---|---|---|
| S3 | review-round cap | REPLAN (no restart) | AC2 reworded to match the design's timeout (2 s, not 2000 ticks) | <YYYY-MM-DD> entry |

## PR stage
<!-- Only when every slice is done and the orchestrator ran the PR review. -->
- **Branch review:** tier <...>, <reviewers run>; fixed <n>, open <n>; PR fix rounds <n>/<MAX_PR_FIX_ROUNDS>
- **PR description:** <WORK_DIR>/pr-description.md
- **Next:** your code read (`/wf-pr` step c)

## Cost
<!-- Where the agents and test runs went, so a small change that cost a lot is easy to spot. -->
| Slice / stage | Lane | Subagents (new / resumed) | Test runs (run / reused) | Fix rounds (cause) |
|---|---|---|---|---|
| S1 | quick | 2 / 1 | 2 / 2 | 1 (IMPORTANT: missing error path) |
| PR stage | - | 0 | final CI: local, 1 | 0 (NITs parked: 2) |

## Subagents used
<!-- Evidence that the work was delegated: one line per slice with the subagents launched. -->
- S1: slice-orchestrator -> slice-builder, slice-reviewer x1, acceptance-verifier
- PR stage: pr-orchestrator -> lens-reviewer x<n>, finding-verifier
- Escalations: escalation-triage x<n> (<slice: verdict>, ...)
