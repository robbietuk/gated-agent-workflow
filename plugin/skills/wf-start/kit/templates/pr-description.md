# <type(scope): subject in the imperative, at most 72 characters>

<!-- A one-minute briefing: at most 40 lines above "Traceability and evidence". Link logs and tables; do not paste them. Drop an optional heading only when it would be empty. Check with: wf.sh pr-check -->

## Why
<the goal in user or device terms: what problem this solves, for whom, and the ticket>

## What changed
- <component>: <what changed, in one line>

## Scope
- **Not in this PR:** <what was left out on purpose, or "nothing">
- **Follow-ups:** <tickets, parked notes and rule candidates, or "none">

## Tradeoffs
- <rejected option> - <why not, with the decisions.md date>

## Blast Radius
- **Could affect:** <what outside the diff this can change: callers, persisted formats, config keys, other devices or firmware>
- **Safe because:** <the one fact the change is safe because of> (<measured, inferred or guess>)

## Verification
- **Gate:** green on tree <tree hash>, commit <short sha>, <date> (`<WORK_DIR>/runs/gate-PR.log`)
- **CI:** <local result per check, or "remote: pending">; CI-only checks still to prove: <list, or "none">
- **Independent checks:** <slice verdicts and fix rounds; branch check verdict>
- **Manual / bench:** <device, firmware and what was checked, or "none">
- **Open:** <none, or what and why>

## Traceability and evidence
<details>
<summary>Requirements and hazards covered (<how many> IDs)</summary>

<copy the table, the manual checks and the test edits from traceability.md, written by wf.sh pr>

</details>

- Work item: `<WORK_DIR>/` (`decisions.md`, `build-report.md`, `traceability.md`)
