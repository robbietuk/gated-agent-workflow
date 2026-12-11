# <PR title: imperative, <= 72 chars>

## Summary
<Two or three sentences: what changed and why, in user/device terms.>

- **Work item:** .workflow/<YYYY-MM-DD>-<slug>/
- **Track:** feature | bug | small change
- **Ticket:** <link or ID>

## Requirements and hazards covered
<Copy the table and the manual checks from traceability.md (written by `wf.sh pr`).>

| Req / hazard ID | Slice | Tests (locked) | Commit |
|---|---|---|---|

## Changes
- <component>: <what changed>

## Test evidence
- **Command:** `<TEST_CMD>`
- **Result:** <N passed, 0 failed> on commit <sha>, <date>
- **CI checks (local):** <`CI_CMD` or each check from .workflow/ci-checks.md -> result, time>
- **CI-only checks still to prove in the pipeline:** <list, or "none">
- **Locked tests:** <list from locked-tests.txt> - unchanged since their lock commits (`wf.sh gate PR`)
- **Gate:** green on tree <hash> (`<WORK_DIR>/runs/gate-PR.log`); every slice commit carries a `Gate:` trailer
- **Manual / bench verification:** <device, firmware, what was checked> (or "none")

## Decisions
<Summarised from decisions.md: date - decision - why.>

## Verification
- **Slices:** <per slice: verifier verdict and fix rounds used, from build-report.md>
- **Branch check:** <verifier SCOPE=branch verdict, or "one slice: covered by the slice check">
- **Fixed:** <IMPORTANT findings fixed, with commit>
- **Open:** <none, or what and why>

## Known risks and follow-ups
- <risk / limitation / follow-up ticket>
- <parked MINOR notes from notes.md>

## Reviewer guide
<Where to start reading, what deserves the closest look.>
