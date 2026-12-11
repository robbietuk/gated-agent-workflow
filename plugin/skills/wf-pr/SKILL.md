---
name: wf-pr
description: PR loop of the agentic workflow. Use when the user runs /wf-pr after all slices are done (PHASE=pr). Writes pr-description.md, runs a whole-branch review with parallel lens-reviewer subagents and a finding-verifier, fixes NIT/IMPORTANT findings (max 2 rounds), escalates BLOCKERs, then hands the branch to the user for their code read. Never merges or pushes unless the user asks.
---

# wf-pr: describe, review the whole branch, hand over

Slice reviews were scoped gates. This is the one broad look at the whole branch against the design,
through the lenses that matter for device software, before a human reads it.

## Who runs which step
- **Nested `/wf-build`** (the default in Cursor): the `pr-orchestrator` subagent runs Preconditions, a
  and b after the last slice is merged, launching the reviewers itself, and the user's chat then does step c. If
  `$WORK_DIR/pr-description.md` already has a filled "Branch review" section from that run and nothing has
  been committed since, go straight to step c.
- **Run directly** (`/wf-pr` typed by the user, or inline mode): this chat runs every step.
- The orchestrator skips chat naming and never asks or tells the user anything directly: what this skill
  says to tell the user goes in `build-report.md`; where it says to ask or stop and wait, the orchestrator
  ends its run with `RESULT: ESCALATE`. It uses the base branch it was given, and launches a `slice-builder`
  for review fixes (it writes no code itself).

## Preconditions
- Read `.workflow/active.env`, `.workflow/config.env`, `outline.md` (every slice `done`), `design.md` (or
  `spec.md` / `bug-report.md`), `decisions.md`, `locked-tests.txt`, `lock-overrides.txt` (if any). Set `PHASE=pr`. Name this chat for this stage (rule: **Chat titles**).
- Any slice not `done`: stop, "Run `/wf-build`."
- Base branch: from the user or the branch's upstream; if unsure, ask once.
  `MERGE_BASE=$(git merge-base <base> HEAD)`.
- **Fresh evidence:** run `BUILD_CMD` and `TEST_CMD` now (the stop hook is silent in this phase) and check
  no locked test changed: for each slice, `git diff --name-only <its Lock SHA> -- <its files>` is empty
  (`locked-tests.txt` lines are `<SLICE>|<path>`; Lock SHAs are in the outline; a bare `<path>` line from an
  older kit uses `LOCK_SHA` in active.env). A path in `lock-overrides.txt` is checked against its latest
  `OVERRIDE_SHA` instead. Red? Stop: report it, and `/wf-escalate`
  if it is not a trivial fix.
- **Fresh evidence, not repeated evidence:** if `REUSE_GREEN_RUNS` is not `false` and
  `wf-build`'s `scripts/green-run.sh <repo> <WORK_DIR>/merge-<last slice>.log` says `REUSE`, the last
  merge's green `BUILD_CMD` + `TEST_CMD` + `LINT_CMD` run is this exact tree: use it. Otherwise run them.
- **Final CI** (once per branch, never in the build loop; `.workflow/kit/ci-procedure.md` section 2):
  refresh `.workflow/ci-checks.md` if the CI files changed, then by `FINAL_CI`:
  - `local` (default): run `CI_CMD` if set, otherwise every check marked "runs locally", on the whole
    branch.
  - `remote`: skip the slow local checks. With `PUSH_FOR_CI=true`, push the development branch now
    (`git push -u origin <DEV_BRANCH>`; never force, never the base branch) so the remote pipeline runs
    while the branch review does; otherwise say it runs when the user pushes. Record "Remote CI: pending
    (<run link if known>)" in the PR description; the code read lists it as not yet proven.
  Failures become findings for step b (fix within the PR fix rounds; plan-level ones escalate). Never
  silence a check. Record checks run, results and CI-only checks in the PR description's test evidence.

## a. PR description
Fill `$WORK_DIR/pr-description.md` from `.workflow/kit/templates/pr-description.md`: summary, req/hazard IDs
-> slice -> tests table, changes, test evidence (command, counts, commit, date), decisions summarised from
`decisions.md`, lock overrides (every line of `lock-overrides.txt`: file, owning slice, overriding slice,
commit, why), known risks and follow-ups, reviewer guide. Facts only; every claim backed by the run above.

## b. Branch code review
Read `references/branch-review.md` for the dispatch prompts and ranking rules.
0. **One-slice work item?** If the slice review already covered the branch lenses (`Lenses: all`, the
   quick lane or `scaling.md` section 3), skip steps 0-2 (a `safety-hazard` reviewer still runs when
   hazard IDs are in scope) and say so in the PR description.
   **Size the review.** Measure the branch diff against `MERGE_BASE` and its risk, pick the tier and the
   review plan from `.workflow/kit/scaling.md` (sections 1, 2 and 4), and tell the user in one line
   before dispatching ("tier M: 5 lens reviewers + verifier"). Record it in the PR description.
1. Invoke the planned **`lens-reviewer` subagents in parallel**: from one combined reviewer (`LENS=all`,
   tier XS) up to one per lens per file group plus an integration reviewer (tier L; also whenever
   `/wf-build` ran two or more slices in one wave, to look for slices that each passed alone but clash; at most
   `MAX_REVIEW_AGENTS`). Each prompt is self-contained: lens(es), file group if any, MERGE_BASE, HEAD,
   artifact paths, the req/hazard IDs, parked Minor notes from outline.md, the CI check results and the path
   `.workflow/ci-checks.md`. A dedicated
   `safety-hazard` reviewer always runs when hazard IDs are in scope.
   **Lock overrides:** when `lock-overrides.txt` has lines, the `traceability-tests` lens (a dedicated
   reviewer for it at tier S and up) also gets that file and the override commits, and assesses every
   override across the whole branch: the conflict was real; the change is the smallest that resolves it;
   the owning slice's acceptance criteria and req/hazard IDs are still covered by a test that would fail
   without them (or were changed only as the design or `decisions.md` records); and the full suite passes
   on the merged branch, so both slices' behaviour works together. An unjustified override, or one that
   leaves a requirement or hazard ID uncovered, is a BLOCKER.
2. Invoke the **`finding-verifier`** subagent with all lens findings verbatim when the tier calls for it
   (S with more than 3 findings, M, L). Keep only its KEPT list. At tier XS, check each finding yourself.
3. Act on the ranked findings:
   - **NIT:** `NIT_POLICY=park` (default): no fix round; list them in the PR description's "Known risks
     and follow-ups" for the user's code read. `NIT_POLICY=fix`: fix them with the IMPORTANT ones.
   - **IMPORTANT:** fix. One fix round = fix all open IMPORTANT findings (and NITs if `fix`), re-run `BUILD_CMD` +
     `TEST_CMD`, then re-run only the lenses that raised them, scoped to the fix diff. Count rounds in
     `pr-description.md` ("PR fix rounds: n/2"). Still open after `MAX_PR_FIX_ROUNDS` (2): `/wf-escalate`
     (reason "PR-fix cap").
   - **BLOCKER:** do not fix in the PR loop. `/wf-escalate` (reason "branch review BLOCKER").
   - Any fix that would touch a locked test, or change the design or outline, is a BLOCKER. (Lock overrides
     happen only in slice builds, never in the PR loop.)
4. Commit review fixes locally as separate commits: `fix(review): <what> [<req IDs>]`. Update the
   "Branch review" section of the PR description with what was fixed and what is open.

## c. The user's code read
Hand over: the PR description path, `git log --oneline MERGE_BASE..HEAD`, `git diff --stat MERGE_BASE`,
the fresh test evidence, the review summary (fixed / open), and where to start reading.
**Agent decisions to sign off.** List, as a checklist the user ticks one by one, every plan change and
judgement an agent made without them during the build: each escalation-triage REPLAN in `decisions.md`
(slice, Was -> Now, why, and "restarted" if it was rebuilt; the old branch is under `wf-backup/...`),
each triage RESUME (one line), and each lock override (`lock-overrides.txt`). An approval of the code
read covers only the items ticked; an item the user rejects is "anything bigger" below. If there are
none, say "No agent plan changes to sign off." Then **stop and wait**. The user:
- **Approves** -> dated `decisions.md` entry "PR approved for submission", naming the agent decisions
  signed off. Offer the next steps (push the
  branch, open the PR with pr-description.md as the body) and do them **only if the user asks**.
  `PHASE` stays `pr`; the work item is complete.
- **Sends back nits** -> fix them in the PR (verify, commit, show again). These do not count as rounds.
- **Sends back anything bigger** -> `/wf-escalate` (reason "code read").

## End of every invocation
Say where things stand (review status, rounds used, open findings) and the next step: wait for code read,
`/wf-pr` again after fixes, or `/wf-escalate`.

## Never
- Merge, push, force-push, rebase or open a PR without the user asking for that action. (One standing
  exception the user grants in config: `PUSH_FOR_CI=true` lets the Final CI step push the development
  branch, plainly, so the remote CI runs.)
- Claim "ready" without a fresh green run in this turn.
- Downgrade a BLOCKER to keep the loop going, or drop a finding silently.

Adapted from obra/superpowers requesting-code-review, subagent-driven-development (final review) and
finishing-a-development-branch (MIT).
