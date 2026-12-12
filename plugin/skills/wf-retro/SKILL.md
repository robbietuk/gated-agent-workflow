---
name: wf-retro
description: Self-correcting audit of this repository's workflow. Use when /wf-pr hands a branch over (it runs automatically then, unless RETRO_AFTER_PR=false), when the user runs /wf-retro, or when the user says the same things keep failing. Ranks the failures that keep coming back across work items (gate, lint, types, tests, UI, final CI, verifier and code-read findings) from .workflow/failure-history.tsv, finds the big repeat offenders, proposes one repo-level fix for each at the strongest layer (a check, a config change, a test fix, a repo lesson), and asks the user to accept, reject or park each one. Applies only what the user accepts, on its own branch. Never loosens a check.
---

# wf-retro: find what keeps going wrong here, and fix the repo so it stops

Every red gate, verifier FIX, brief, final-CI failure and code-read send-back is written to
`.workflow/failure-history.tsv` by `wf.sh`, with a stable key (a lint rule id, a failing test, a CI check,
a compiler diagnostic). One failure is noise. The same key across several work items is a property of
**this repo**: a missing check, a brittle test, a slow CI step nobody runs locally, a trap in the code
that every agent falls into. This skill finds those, proposes a fix for each, and lets the user decide.
The user is the filter: nothing is added to the repo without their yes.

This skill is run by this chat, alone: no subagents. It is not a work-item stage: it leaves
`.workflow/active.env` alone and does not run during `PHASE=build`.
**Chat titles:** run by hand, name this chat `retro · /wf-retro` (rule: **Chat titles**). Run from
`/wf-pr`, stay in that chat.

`<RETRO>` is `bash <this skill's folder>/scripts/retro.sh` (copy install: `.cursor/skills/wf-retro/scripts/retro.sh`).

## Two modes
- **After a PR (automatic):** `/wf-pr` calls this at its end with the work item's folder name. Short:
  at most **3** proposals, and only for offenders that this work item hit, or that are `REGRESSED` or
  `REOPENED`. Nothing to propose: one line, "Retro: no repeat offenders this time (N failures recorded
  for this work item)", and stop.
- **By hand (`/wf-retro`):** the full picture: at most **7** proposals, most work items first.

## 1. Read the numbers (scripted)
Run `<RETRO> --item <work item folder name>` (by hand, without `--item`; `--since <YYYY-MM-DD>` to look at
recent history only). It is read-only. It prints:
- **SUMMARY**: failure lines and work items hit, per area (lint, types, build, test, ui, ci, review,
  guard, locked-test, run-check, process).
- **OFFENDERS**: keys hit in at least `RETRO_MIN_ITEMS` work items (default 2), or 3 times in one; with
  their area, counts, last date, hits in this work item, a status and an example line. Briefs, caps
  and verifier verdicts (`process:` keys) only count in SUMMARY: their causes show up as other keys. Status `open` is
  new; `REGRESSED` means the user accepted a fix before and it failed again (the fix did not work: say
  so first); `REOPENED` means a rejected or parked key spread again.
- **OBSERVED**: what agents reported themselves (`wf.sh observe`): each slice agent's redos and friction,
  and the PR agent's trends across the work item. Listed when seen in `RETRO_MIN_ITEMS` work items, with
  how many work items also had a measured failure under the same key. Observations are weaker evidence
  than measured failures: they never make an offender on their own (step 2).
- **THIS WORK ITEM**, **DECIDED** (earlier answers that are still quiet, with how many work items have run
  since: an accepted fix quiet across several work items is working) and **LEDGER** (checkable review
  findings at `RULE_THRESHOLD` with no rule yet).

Trust the counts; do not recount by hand. No history yet: say so in one line and stop.

**Review comments from people (optional, when the PR is on GitHub and `gh` works):** human review is the
richest source of repeat mistakes, and the code read is only one reviewer. Read the PR's review comments
(`gh api repos/<owner>/<repo>/pulls/<n>/comments` and `.../reviews`), leave out bots and your own, and
record each one that names a kind of mistake (not a one-off taste call) with
`wf.sh record review <short-kebab-key> "<the comment, in general terms>"`, reusing existing keys. Then run
`<RETRO>` again. No `gh`, no PR, or another host: skip this silently.

## 2. Look at each offender before proposing anything
For each offender you will propose (mode caps above), read enough to name the cause, not the symptom:
the example line, the gate log if it still exists (`<work item>/runs/gate-<S>.log`), the code or test it
points at, `decisions.md` entries for briefs, and `.workflow/ci-checks.md` for CI keys. Label the cause
**measured** (the logs show it), **inferred** (read from the code) or **guess**. A proposal resting only on a guess is not shown: a lesson
without evidence is how memories go wrong.
An OBSERVED key that matches an offender is supporting evidence for it: say so. An OBSERVED key with no
measured failures can still be proposed, but at most one per run, labelled "observed only (agents'
reports)", and only when the examples agree on what happened.
Group keys with one cause into one proposal (five ruff `E501` hits and a `B008` in the same module may be
one config gap). Leave out anything that needs judgement only, or happened for a reason that is gone.

## 3. Pick the remedy: the strongest layer that can hold it, in this repo only
| Pattern in the history | Remedy (first choice) |
|---|---|
| The same lint or type rule fails in the gate again and again | The rule is right and agents keep tripping on it: a repo lesson that names the approved pattern (step 5), or, if a narrower rule with a better message would steer them, `/wf-rule` |
| A mistake the verifier or the user keeps finding by reading (`review:` keys, ledger rows) | `/wf-rule` (a lint rule, banned API, import boundary or type) |
| The final CI or the remote pipeline fails on something the gate never runs (`ci:` keys) | Move a fast equivalent into `LINT_CMD`/`TEST_CMD`, or record the local command in `.workflow/ci-checks.md` so `/wf-pr` runs it (`FINAL_CI=local`) |
| The same test fails in work items that did not touch its code | A brittle or flaky test: propose a bug work item (`/wf-start`) to fix it. Never skip, retry-loop or quarantine it |
| UI keys (`ui` area): screens, QML, widgets, visual checks | A `verify: run` check the planner adds to every slice touching that UI (a repo lesson), or a missing UI test helper as a work item |
| A tool that cannot start, a missing dependency, a wrong path (`build:` / `*:unclassified` with a setup error) | Fix the command in `.workflow/config.env` |
| `locked:` keys, and many briefs, caps or verifier FIX rounds (`process` in SUMMARY) | Slices there are too big or the design is unclear: a repo lesson for `/wf-plan` (smaller slices, a design note) |
| A one-off, or the cause is gone | Nothing: say so |

Every remedy is **repo-level**: config, checks, tests, or the repo's own lessons file. Never change the
kit's skills, the global rules, or other repos from here.

## 4. Ask the user (the human analysis)
Show one numbered list. For each proposal:
```
<n>. <offender in plain words> - <area>, <work items> work items, <times> times, last <date>[, REGRESSED]
   Evidence: <key(s)>; <example line or file:line>   Cause: <one line> (<measured|inferred|guess>)
   Proposal: <the change, where it goes, effort S/M/L>   Without it: <what keeps happening>
   Works if: <key(s)> stop appearing in the next <RETRO_MIN_ITEMS x 2> work items
```
Then ask: "Reply with a decision per number: **yes** (do it), **no** (not a problem here), or **later**.
And is anything else going wrong again and again that is not on this list?" Then **stop and wait**.
Do not apply anything before the answer.

What the user adds by hand is a finding too: `bash <wf-build>/scripts/wf.sh record <area> <key> "<text>"`
for each, so the next retro counts it, and propose a remedy for it the same way if they want one now.

## 5. Record and apply (only what the user picked)
1. Record every answer, including no and later: `<RETRO> --decide <key> accepted|rejected|later "<remedy or
   reason>"`, once per key in the proposal. A rejected or parked key stays quiet until it spreads to
   `RETRO_MIN_ITEMS` more work items; an accepted key that fails again comes back as `REGRESSED`.
2. Add a dated entry to `.workflow/retro-log.md` (create it): the offenders shown, the answers, and what
   was done.
3. Apply the accepted ones on a branch `wf/retro/<YYYY-MM-DD>` from the current development branch, one
   commit each (`chore(retro): <what> [<key>]`):
   - **A rule:** add or update the ledger row, then follow `/wf-rule` for it in this chat (its own
     branch rules apply; one rule per accepted proposal).
   - **Config / CI checks:** edit `.workflow/config.env` or `.workflow/ci-checks.md`, then run `LINT_CMD`
     and `TEST_CMD` once: green, or red only on violations you list (and propose a cleanup work item).
   - **A test to fix:** do not fix it here. Write the one-paragraph `/wf-start` brief (test, failures,
     work items, cause) into `retro-log.md` and tell the user to start it.
   - **A repo lesson:** add one line to `.workflow/lessons.md` (create it with a `# Repo lessons` heading
     and the note "Read by /wf-plan and printed by wf.sh slice-start. Each line: what to do, why, evidence
     key, date. Delete a line when a check enforces it."). One line, as narrow as the evidence: it starts
     with its scope (the folders or kind of slice it applies to), names the fix, and ends with the key and
     date: "- [ui/, *.qml] Add `verify: run` with the screenshot test for each screen touched: UI tests failed
     in 4 of the last 6 work items [test:tests/ui/...] (2026-12-12)". Broad, unscoped lessons do more harm
     than good. At most 15 lines: if full, propose which line a check could replace instead.
4. Show the user the commits and the check results. Leave merging and pushing to them. Medical-device
   repos: a new check or a changed gate command is a change to the verification toolchain; say so, so
   the user can log it the way their process asks.

## 6. Keep it small (every run)
The rules and lessons only grow unless something removes them. Each run, after the proposals:
- An accepted remedy that is `REGRESSED` did not work: propose the next stronger layer (a lesson becomes a
  check; a check gets a better message or a narrower scope), never a second lesson for the same key.
- A lesson whose key has been quiet for 10 or more work items (DECIDED) and that a check now enforces, or
  that no longer matches the code: propose deleting it.
- Conflicting or overlapping lessons: propose merging them, with the narrower scope winning.
Show these as numbered items in the same list; they need a yes like any other.

## Never
- Apply, commit or edit anything before the user answers.
- Loosen, disable or narrow a check, add a suppression, skip or quarantine a test, raise a limit
  (`MAX_*`), or lower a threshold to make a key go away. A failing check that is right stays.
- Re-propose a key the user rejected or parked unless the script marks it `REOPENED`.
- Change the kit, the global rules, or anything outside this repository.
- Edit locked tests, run during `PHASE=build`, merge, push or open a PR unless the user asks.
