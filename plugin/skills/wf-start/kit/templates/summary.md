# Work item summary: @@WORK_ITEM@@

<!-- Written by `wf.sh summary` at the very end of /wf-pr, after the retro audit. A template line that is
     only a token between double at-signs becomes facts from the work item's files. Fill the <...> fields,
     then check with `wf.sh unfilled summary`. The reader may come to this cold: keep it short and self-contained.
     Edit this template (.workflow/kit/templates/summary.md) to change the format. -->

- **Work item:** @@WORK_ITEM@@ (@@TRACK@@), branch `@@BRANCH@@`, @@DATE@@

## What we did
<the goal of the work item in one sentence, in user or device terms>

@@SLICES@@

## How we did it
<the approach in two or three sentences, from design.md: what was built and the main choice made>

Decisions and escalations along the way (decisions.md):
@@DECISIONS@@

## Checks
@@CHECKS@@
- Final CI: <result of CI_CMD or each check, or "runs in the pipeline: pending">

## Retro audit
<what /wf-retro proposed and your answer to each (yes / no / later), "nothing repeating", or "audit off">

## What we need from you
<a checklist of actions, each with the exact command or link: review and merge the PR, run the manual checks, push the branch, tag a release; or "Nothing: the work item is complete.">
