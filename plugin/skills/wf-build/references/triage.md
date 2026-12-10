# Handling an escalation in /wf-build: triage first, then the user only if needed

The agent running `/wf-build` (the scheduler, in the user's chat) follows this file whenever a slice or
the PR stage comes back with `RESULT: ESCALATE`, or a merge fails its integration tests. It is the only
place in the build where the user can be pulled in, so it has two jobs:
1. let an `escalation-triage` subagent make the real call (rerun, small plan fix, or stop), so a
   problem the agents can safely fix does not wait hours for the user;
2. when the user is needed, tell them in one short brief exactly what stopped, why, and what to answer.

## 1. Collect the escalation
For each escalated slice of the wave (after the approved slices were merged, `scheduler.md` step 4), or
for the PR stage, note: the trigger and one-line reason from the `RESULT` block (or `integration
failure`), who escalated, the slice report, `slices/<SLICE>.env`, the logs, the branch and its `wip(...)`
commit if any. `TRIAGE_ROUNDS` for this slice = the number of `Triage <n>:` lines in its `Notes` in
`outline.md` (they survive reruns; the state file is rewritten for every attempt). For the PR stage, count
the `decisions.md` entries titled `Escalation: PR stage` whose `Triage:` is RETRY or AMEND.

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
an earlier slice locked, and the triage decides whether the rerun should override it the recorded way
(`build-slice.md`), restore it, or stop.

## 3. Act on the verdict
Every RETRY or AMEND adds one `Triage <n>: <verdict> - <cause>` line to the slice's `Notes` (that line
is the count).
- **RETRY** (plan unchanged):
  - Set the slice `Status: todo` in `outline.md` and add to its `Notes`: `Triage <n>: RETRY - <cause>,
    guidance: <one line>`. The next attempt starts from a fresh branch (`scheduler.md` step 2 renames
    the old one to `wf-backup/...`).
  - Append a `decisions.md` entry (format below), `Decision: rerun unchanged`.
  - Pass the triage's "Builder guidance" verbatim (its "Lock overrides" line included) to the next slice-orchestrator for this slice, under
    `Triage guidance (verbatim):` in its prompt; it hands it to the builder.
  - If the cause was another slice (a merge conflict or integration failure), the slice reruns alone,
    in a later wave than the slices it clashed with.
- **AMEND** (minor plan edit, goals unchanged):
  - Check the amendment against the limits in `escalation-triage.md` yourself: every req ID, hazard ID
    and AC still present on exactly one slice, no goal or design change, no risk flag lowered, no slices
    grouped into a wave the user did not approve, no merged slice's block or locked tests changed. If any check fails, treat the verdict as STOP.
  - Apply it to `outline.md` exactly as written ("Was" -> "Now"). The outline stays `approved`. Set the
    slice(s) `Status: todo` and add to `Notes`: `Triage <n>: AMEND <date> - <cause> (decisions.md)`.
  - Append a `decisions.md` entry (format below) with the triage's cause, evidence and the full
    Was/Now text, `Decision: plan amended by escalation-triage, not reviewed by the user`.
  - Pass the builder guidance on as for RETRY.
- Both RETRY and AMEND: clear the hook's per-slice files for the slice (`.stop-runs-<SLICE>`,
  `.builder-escalated-<SLICE>`, `last-run-<SLICE>.log`) so the new attempt gets its full budget, keep the
  slice's branch (step 2 renames it), add the slice to the report's "Resolved without you" list, and
  carry on with the next wave (`scheduler.md` step 1). Do not ask the user anything.
- **PR stage, RETRY or AMEND**: an AMEND adds the follow-up slice(s) to `outline.md` (and the `Waves:`
  line, as a wave of their own after the last one); build them through `scheduler.md` steps 1-4, then run
  the PR stage again (step 5). A RETRY launches the `pr-orchestrator` again with the guidance under
  `Triage guidance (verbatim):`. Write the `decisions.md` entry as for a slice.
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
- Triage: <RETRY | AMEND | STOP | not run (<why>)>
- Decision: <rerun unchanged | plan amended by escalation-triage, not reviewed by the user: Was/Now below | waiting for the user>
- Affected req / hazard IDs: <IDs>
- Route: <continue /wf-build | the user decides (see build-report.md "Needs you")>
```
`/wf-escalate` adds the user's decision to this same entry rather than writing a second one.
