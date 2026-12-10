# Handling an escalation in /wf-build: triage first, then the user only if needed

The agent running `/wf-build` (the scheduler, in the user's chat) follows this file whenever a slice or
the PR stage comes back with `RESULT: ESCALATE`, or a merge fails its integration tests. It is the only
place in the build where the user can be pulled in, so it has two jobs:
1. let an `escalation-triage` subagent make the real call (resume with a targeted fix, a minor replan, or
   stop), so a problem the agents can safely fix does not wait hours for the user;
2. when the user is needed, tell them in one short brief exactly what stopped, why, and what to answer.

**Nothing is thrown away.** No verdict discards work: RESUME carries on from the slice's branch, a REPLAN
restart keeps the old branch as `wf-backup/...`, and anything undone is stashed or committed as
`wip(...)` first. Only `/wf-escalate`, with the user, may propose more, and it also backs up first.

## 1. Collect the escalation
For each escalated slice of the wave (after the approved slices were merged, `scheduler.md` step 4), or
for the PR stage, note: the trigger and one-line reason from the `RESULT` block (or `integration
failure`), who escalated, the slice report, `slices/<SLICE>.env`, the logs, the branch and its `wip(...)`
commit if any. `TRIAGE_ROUNDS` for this slice = the number of `Triage <n>:` lines in its `Notes` in
`outline.md` (they survive every attempt; the state file is rewritten for every attempt). For the PR stage, count
the `decisions.md` entries titled `Escalation: PR stage` whose `Triage:` is RESUME or REPLAN.

## 2. Does it go to triage?
Go straight to step 4 (STOP), without triage, when any of these holds:
- `AUTO_TRIAGE=off` (or the key is missing in an older config: treat as `off` and say so in the brief).
- The trigger needs a person or a fix outside the repo: `dirty tree`, `no subagents`, `worktree setup`,
  `hook cannot find worktree`, `hook cannot identify slice`, `hook cannot count runs`, `show-me` (the user
  said "not what I meant"), `code read`, `other (user)`.
- `TRIAGE_ROUNDS` has reached `MAX_TRIAGE_ROUNDS` for this slice (the agents already had their chances).

Otherwise launch one `escalation-triage` subagent (foreground, read-only) per escalated slice, or one for
the PR stage, with everything its "Input" section lists, verbatim and with absolute paths. Several may
run at once within `MAX_CONCURRENT_AGENTS`. Include `LOCK_OVERRIDES` and the lock-override paths
(`slices/<SLICE>.overrides`, `lock-overrides.txt`, `locked-tests.txt`): many escalations are about a test
an earlier slice locked, and the triage decides whether the resumed builder should override it the recorded way
(`build-slice.md`), restore it, or stop.

## 3. Act on the verdict
Keep the work already done wherever possible. A slice is only built again from scratch when the triage
found its implementation poorly designed, and then only as part of a REPLAN that records why and which
approach to take instead. Every RESUME or REPLAN adds one `Triage <n>: <verdict> - <cause>` line to the
slice's `Notes` (that line is the count).
- **RESUME** (plan unchanged, work kept):
  - Set the slice `Status: resume` in `outline.md` and add to its `Notes`: `Triage <n>: RESUME - <cause>,
    guidance: <one line>`. Its branch, its locked tests and its `wip(...)` commit stay as they are;
    `scheduler.md` step 2 re-attaches a worktree to the same branch. With `Update branch: yes` the
    resumed builder's first job is to merge `DEV_BRANCH` into the slice branch in its worktree and resolve
    any conflict there (`slice-loop.md`, resumed slice).
  - Append a `decisions.md` entry (format below), `Decision: resume on the same branch with a targeted fix`.
  - Pass the triage's "Builder guidance" verbatim (its "Lock overrides" line included) to the next
    slice-orchestrator for this slice, under `Triage guidance (verbatim):` in its prompt, with `RESUME=yes`;
    it hands the guidance to the builder as a fix round.
  - A slice that clashed with another (merge conflict or integration failure) resumes in a later wave than
    the slices it clashed with.
- **REPLAN** (minor plan edit, goals unchanged):
  - Check the replan against the limits in `escalation-triage.md` yourself: every req ID, hazard ID
    and AC still present on exactly one slice, no goal or design change, no risk flag lowered, no slices
    grouped into a wave the user did not approve, no merged slice's block or locked tests changed, and
    with `Restart: yes` an `Approach:` note that names the poorly designed part (file:line) and the
    approach to take instead. If any check fails, treat the verdict as STOP.
  - Apply it to `outline.md` exactly as written ("Was" -> "Now"). The outline stays `approved`. Add to the
    slice's `Notes`: `Triage <n>: REPLAN <date> - <cause> (decisions.md)`.
  - `Restart: no` -> set the slice `Status: resume`: it carries on from its branch as for RESUME, now
    against the amended block.
  - `Restart: yes` -> set the slice `Status: todo`: `scheduler.md` step 2 renames its branch to
    `wf-backup/...` (nothing is deleted) and builds it again from the development branch, following the
    new `Approach:` note.
  - Append a `decisions.md` entry (format below) with the triage's cause, evidence, `Restart`, and the full
    Was/Now text, `Decision: plan amended by escalation-triage, not reviewed by the user`.
  - Pass the builder guidance on as for RESUME.
- Both RESUME and REPLAN: clear the hook's per-slice files for the slice (`.stop-runs-<SLICE>`,
  `.builder-escalated-<SLICE>`, `last-run-<SLICE>.log`) so the next attempt gets its full budget, add the
  slice to the report's "Resolved without you" list, and carry on with the next wave (`scheduler.md`
  step 1). Do not ask the user anything.
- **PR stage**: a REPLAN adds the follow-up slice(s) to `outline.md` (and the `Waves:` line, as a wave of
  their own after the last one); build them through `scheduler.md` steps 1-4, then run the PR stage again
  (step 5). A RESUME launches the `pr-orchestrator` again on the same development branch with the guidance
  under `Triage guidance (verbatim):`. Write the `decisions.md` entry as for a slice.
- **STOP**: step 4.

## 4. Stop and tell the user what to do
1. Write the `decisions.md` entry (format below) with `Decision: waiting for the user`.
2. Set the slice `Status: escalated` (`outline.md`), clear `WAVE` in `active.env`, keep its branch. Do
   not start another wave. Slices of this wave that were approved are already merged.
3. Fill "Needs you" in `build-report.md` with the **escalation brief**: the triage's brief when there is
   one; otherwise write it yourself in the same shape (the brief format is in `escalation-triage.md`).
   The brief always ends with what the user does next:
   ```
   To answer: reply with an option number. Nothing more runs until you do: /wf-escalate then sets the
   slice aside (you confirm any git command) and takes you to the route you picked.
   ```
4. End the run with `RESULT: ESCALATE`. The `/wf-build` skill shows the brief and asks its question.

## decisions.md entry
```
## <YYYY-MM-DD> - Escalation: <SLICE or PR stage> - <trigger>
- Trigger: <trigger>, from <who escalated>
- Context: <slice, wave, review rounds n/N, stop-hook runs n/N, triage rounds n/N>
- What we learned: <cause and evidence, from the triage when it ran: file:line, test output>
- Triage: <RESUME | REPLAN (restart: no|yes) | STOP | not run (<why>)>
- Decision: <resume on the same branch with a targeted fix | plan amended by escalation-triage, not reviewed by the user: Was/Now below | waiting for the user>
- Affected req / hazard IDs: <IDs>
- Route: <continue /wf-build | the user decides (see build-report.md "Needs you")>
```
`/wf-escalate` adds the user's decision to this same entry rather than writing a second one.
