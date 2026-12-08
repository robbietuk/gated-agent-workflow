# Build report: <work item>

<!-- Written by the build orchestrator at the end of each /wf-build run and shown to the user in their
     chat. Kept short: the details are in each slice report. Saved as $WORK_DIR/build-report.md. -->

- **Work item:** <WORK_DIR>
- **Run:** <YYYY-MM-DD HH:MM>, slices <first>-<last> of <total>
- **Result:** all slices done | stopped for escalation | paused (resume with /wf-build)

## Slices
| Slice | Goal | Verdict | Review rounds | Stop-hook runs | Commit | Report |
|---|---|---|---|---|---|---|
| S1 | <goal> | APPROVE | 1/3 | 2/5 | <sha> | slice-S1-report.md |

## Needs you
<!-- Only when the run stopped for escalation. Otherwise: "Nothing." -->
- **Trigger:** <stop-hook cap | review-round cap | plan issue from review | acceptance verifier | locked test wrong | locked tests edited | dirty tree | no subagents | PR-fix cap | branch review BLOCKER>
- **Slice:** <SLICE>
- **What happened:** <two or three lines with the evidence>
- **Options:** <the routes /wf-escalate will offer>

## PR stage
<!-- Only when every slice is done and the orchestrator ran the PR review. -->
- **Branch review:** tier <...>, <reviewers run>; fixed <n>, open <n>; PR fix rounds <n>/<MAX_PR_FIX_ROUNDS>
- **PR description:** <WORK_DIR>/pr-description.md
- **Next:** your code read (`/wf-pr` step c)

## Subagents used
<!-- Evidence that the work was delegated: one line per slice with the subagents launched. -->
- S1: slice-builder, slice-reviewer x1, acceptance-verifier
