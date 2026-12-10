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
<!-- Only when the run stopped for escalation. Otherwise: "Nothing." -->
- **Trigger:** <stop-hook cap | review-round cap | plan issue from review | acceptance verifier | locked test wrong | locked tests edited | dirty tree | worktree setup | no subagents | integration failure | PR-fix cap | branch review BLOCKER>
- **Slice:** <SLICE>   **Worktree:** <path, left as it was>
- **What happened:** <two or three lines with the evidence>
- **Options:** <the routes /wf-escalate will offer>

## PR stage
<!-- Only when every slice is done and the orchestrator ran the PR review. -->
- **Branch review:** tier <...>, <reviewers run>; fixed <n>, open <n>; PR fix rounds <n>/<MAX_PR_FIX_ROUNDS>
- **PR description:** <WORK_DIR>/pr-description.md
- **Next:** your code read (`/wf-pr` step c)

## Subagents used
<!-- Evidence that the work was delegated: one line per slice with the subagents launched. -->
- S1: slice-orchestrator -> slice-builder, slice-reviewer x1, acceptance-verifier
- PR stage: pr-orchestrator -> lens-reviewer x<n>, finding-verifier
