---
name: wf-pr
description: PR stage of the gated agent workflow - final checks, the PR description and the user's code read, then the retro audit and a closing summary. Use when the user runs /wf-pr, or when /wf-build hands over after every slice is done.
---

# wf-pr: prove it once, describe it, hand it over

The slices were checked one by one and, with two or more slices, the branch was checked by a fresh
verifier at the end of `/wf-build`. This stage adds the slow checks that only run once, writes the PR
description from facts the script recorded, and puts the branch in front of the user.

`<WF>` is `bash <wf-build skill folder>/scripts/wf.sh` (copy install: `.cursor/skills/wf-build/scripts/wf.sh`).

## 1. Preconditions
- `<WF> state`. Every slice must be `done`; if not: "Run `/wf-build`." Set `PHASE=pr` in active.env. Name
  this chat for this stage (rule: **Chat titles**).
- `<WF> pr` (again, if `/wf-build` ran it: it is cheap and refreshes `traceability.md` after any fix).
  Note `MERGE_BASE`. Each diff-guard line it prints is a finding for step 3.
- `<WF> gate PR --reuse`: build, tests, lint and every slice's run checks on the final tree. It reuses a
  green run of this exact tree. RED: fix it if trivial (`fix(review): ...` after a green gate), otherwise
  `<WF> brief PR "<reason>"` and stop.

## 2. Final CI (once per branch, never in the build loop)
Follow `.workflow/kit/ci-procedure.md` section 2: refresh `.workflow/ci-checks.md` if the CI files changed,
then by `FINAL_CI`:
- `local` (default): run `CI_CMD` if set, otherwise every check marked "runs locally".
- `remote`: skip the slow local checks. With `PUSH_FOR_CI=true`, push the work item branch now
  (`git push -u origin <DEV_BRANCH>`; never force, never the base branch); otherwise say the pipeline runs
  when the user pushes. Record "Remote CI: pending" in the PR description; the code read lists it as not
  yet proven.
Failures are findings for step 3. Never silence a check. Record each failing check once, so `/wf-retro`
can see which checks keep failing in this repo: `<WF> record ci <check name> "<first error line>"`.

## 3. Findings from this stage
Diff-guard lines, final CI failures and anything the gate turned up. Fix what is a plain defect in at most
`MAX_VERIFY_ROUNDS` rounds, each one `<WF> gate PR` to GREEN then a `fix(review): <what> [<req IDs>]` commit.
Anything that would loosen a test, change the design or outline, or is still open after the rounds:
`<WF> brief PR "<reason>"` and stop.

## 4. PR description
Fill `$WORK_DIR/pr-description.md` from `.workflow/kit/templates/pr-description.md`. It is a one-minute
briefing for the reviewer, at most 40 lines, under the template's headings in order: **Why** (the goal in
user or device terms, the ticket), **What changed** (one line per component), **Scope** (left out on
purpose; follow-ups and parked notes from `notes.md`), **Tradeoffs** (only rejected options a reviewer would
ask about, from `decisions.md`), **Blast Radius** (what outside the diff this can affect, and the one fact
it is safe because of, labelled measured, inferred or guess), **Verification** (the gate log and CI results
with commit and date, verifier verdicts and fix rounds from `build-report.md`, manual or bench checks; one
line each). Link logs and long lists; do not paste them. Below the briefing, copy the traceability table,
manual checks and **Test edits** from `traceability.md` unchanged into the folded **Traceability and evidence** block,
so every req/hazard ID stays in the PR. Every claim is backed by a run or a file; no estimates. Run
`<WF> pr-check` and fix what it lists (again after step 5).

## 5. Findings ledger
Lines in `notes.md` that start `checkable:` go into `.workflow/findings-ledger.md` (create it from
`.workflow/kit/templates/findings-ledger.md`): a pattern already there gets `Seen` + 1, its last-seen work
item and one more example; a new one gets a row, written in general terms. A pattern whose `Rule` cell is
already filled means the rule is missing from `LINT_CMD` or was bypassed: that is a step 3 finding. List
rows at `RULE_THRESHOLD` (default 2) with no rule under **Scope** follow-ups as "Rule candidates:
run `/wf-rule`".

## 6. The user's code read
Hand over: the PR description path, `git log --oneline MERGE_BASE..HEAD`, `git diff --stat MERGE_BASE`, the
fresh evidence, the manual checks, every **Test edit** from `traceability.md` (tests are not locked: say for
each whether the test was wrong or got weaker, and why), and where to start reading. Label each claim **measured** (a run in
this turn), **inferred** (read from the code) or **guess**; anything not measured is listed as such.
**Agent decisions to sign off:** list, as a checklist, every plan change an agent made without the user
(dated `decisions.md` entries since the outline was approved, including `/wf-escalate` replans). An
approval covers only the items ticked. None? Say "No agent plan changes to sign off." Then **stop and wait**.
Before acting on the answer, record each thing the user sent back, in general terms, so repeats show up:
`<WF> record review <short-kebab-key> "<what the user found>"` (UI issues: area `ui`). Reuse a key from
`.workflow/failure-history.tsv` when it is the same kind of problem. Then:
- **Approves** -> dated `decisions.md` entry "PR approved for submission". Offer to push the branch and open
  the PR with pr-description.md as the body, and do it **only if the user asks**. The work item is complete;
  go on to step 7.
- **Sends back nits** -> fix them (gate, commit, show again). They do not count as rounds.
- **Sends back anything bigger** -> `/wf-escalate` (reason "code read"). Skip steps 7 and 8 until the
  work item comes back here and is approved.

## 7. Retro audit (automatic, after the user approves)
In this order: (a) the trends report, (b) the token question, (c) the retro.
Skip this whole step, and the `record` calls above, when `.workflow/config.env` has `SELF_AUDIT=false` (the
audit's master switch; `wf.sh` ignores them then anyway).
**(a) Report the trends you saw across this work item**, while they are in context: the slice agents
reported their own steps, so look across them. Read `build-report.md`, `decisions.md`, `notes.md`, the
work item's lines in `.workflow/failure-history.tsv` and this chat. For each pattern that showed up in two
or more slices or stages (the same kind of fix round, the same plan gap, one area that took most of the
redos, the code read finding what the verifier missed), run `<WF> observe PR <area> <short-kebab-key>
"<the trend, with the slices it covers>"`. At most 3; none is fine. Do not repeat single failures: they
are recorded already.

**(b)** Ask once (no need to wait if they skip it): "How many tokens did this work item use, if you know (your
editor's usage view)?" A number: `<WF> usage <tokens>`, so `/wf-retro` can measure whether its changes cost
or save tokens. No answer: go on.
**(c)** Once the user has approved (and the branch is pushed or the PR opened, if they asked for that), and
unless `RETRO_AFTER_PR=false` in `.workflow/config.env`: run the `wf-retro` skill in this chat in its
**after a PR** mode, with `--item <basename of WORK_DIR>`. It ranks what keeps failing in this repo,
proposes at most 3 items in all, and waits for the user's yes / no / later on each. It changes
nothing without a yes. No repeat offenders: it says so in one line. The work item is complete either way.

## 8. Closing summary (always last)
After everything else, the retro included (straight after the approval when step 7 is skipped), run
`<WF> summary`. It writes `$WORK_DIR/summary.md` from `.workflow/kit/templates/summary.md` with the slices,
the decisions and escalations (with how each was answered) and the checks filled in. Fill its `<...>`
fields: the goal in one sentence, how it was done (two or three sentences from `design.md`), final CI,
what the retro proposed and the user's answer to each, and **what we need from you**: a checklist of the
user's actions with the exact command or link (merge the PR, manual checks, push, tag), or "Nothing".
Check with `<WF> unfilled summary`, show it as it is, and stop. The user may read it cold, days later.

## Never
- Merge, push, force-push, rebase or open a PR without the user asking. (Standing exception from config:
  `PUSH_FOR_CI=true` lets step 2 push the work item branch, plainly.)
- Claim "ready" without a green gate on the final tree in this turn.
- Downgrade a finding to keep going, or drop one silently.

Adapted from obra/superpowers requesting-code-review and finishing-a-development-branch (MIT).
