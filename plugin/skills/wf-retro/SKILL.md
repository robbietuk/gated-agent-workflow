---
name: wf-retro
description: Self-correcting audit of this repository's workflow. Use when /wf-pr hands a branch over (it runs automatically then, unless RETRO_AFTER_PR=false), when the user runs /wf-retro, or when the user says the same things keep failing. Ranks the failures that keep coming back across work items (gate, lint, types, tests, UI, final CI, verifier and code-read findings) from .workflow/failure-history.tsv, finds the big repeat offenders, proposes one repo-level fix for each at the strongest layer (a check, a config change, a test fix, a repo lesson), and asks the user to accept, reject or park each one. Applies only what the user accepts, on its own branch. Also keeps the repo's rules adaptive (each run checks every rule is used, works and is not slowing work down; rewording and merging are proposed, removing one needs the user's explicit yes), measures whether its changes helped, and periodically has the verifier check the gate itself. Never loosens a check.
---

# wf-retro: find what keeps going wrong here, and fix the repo so it stops

Every red gate, verifier FIX, brief, final-CI failure and code-read send-back is written to
`.workflow/failure-history.tsv` by `wf.sh`, with a stable key (a lint rule id, a failing test, a CI check,
a compiler diagnostic). One failure is noise. The same key across several work items is a property of
**this repo**: a missing check, a brittle test, a slow CI step nobody runs locally, a trap in the code
that every agent falls into. This skill finds those, proposes a fix for each, and lets the user decide.
The user is the filter: nothing is added to the repo without their yes.

This skill is run by this chat, alone: no subagents, except the read-only `verifier` for the gate check
(step 7), because a gate cannot be trusted to find its own holes. It is not a work-item stage: it leaves
`.workflow/active.env` alone and does not run during `PHASE=build`.
**Chat titles:** run by hand, name this chat `retro · /wf-retro` (rule: **Chat titles**). Run from
`/wf-pr`, stay in that chat.

**Master switch:** `SELF_AUDIT=false` in `.workflow/config.env` turns the whole audit off. Then this skill
does nothing: say "The self-correcting audit is off (`SELF_AUDIT=false`)" in one line and stop
(`retro.sh` prints `OFF`; a replay, ledger change or export exits 2, never a KEEP). Existing lessons and
rules still apply: the switch stops the learning, not the checks. `RETRO_AFTER_PR=false` only stops the automatic run after a PR.

`<RETRO>` is `bash <this skill's folder>/scripts/retro.sh` (copy install: `.cursor/skills/wf-retro/scripts/retro.sh`).

## Two modes
- **After a PR (automatic):** `/wf-pr` calls this at its end with the work item's folder name. Short:
  at most **3** proposals, and only for offenders that this work item hit, or that are `REGRESSED` or
  `REOPENED`. Nothing to propose: one line, "Retro: no repeat offenders this time (N failures recorded
  for this work item)", and stop, unless GATE CHECK says `DUE`: then do step 7 only.
- **By hand (`/wf-retro`):** the full picture: at most **7** proposals, most work items first.

The cap counts **every** numbered item from steps 2 to 8 together (offenders, rule items, gate findings,
imports, housekeeping). After a PR, fill it in this order: offenders this work item hit first, then
`REGRESSED`/`REOPENED`, then rule items (step 6), then gate findings (step 7). The rest wait for a
`/wf-retro` run by hand; say how many are waiting. A rule or lesson removal is never one of them: it is
asked on its own (step 6).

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
- **EXAMPLES**: the kit's proven example rules (`wf-rule/examples/`) whose pattern fits an offender, by
  offender number. When one fits, propose it (narrowed to this repo) instead of inventing a rule.
- **OBSERVED**: what agents reported themselves (`wf.sh observe`): each slice agent's redos and friction,
  and the PR agent's trends across the work item. Listed when seen in `RETRO_MIN_ITEMS` work items, with
  how many work items also had a measured failure under the same key. Observations are weaker evidence
  than measured failures: they never make an offender on their own (step 2).
- **THIS WORK ITEM**, **DECIDED** (earlier answers that are still quiet, with how many work items have run
  since: an accepted fix quiet across several work items is working) and **LEDGER** (checkable review
  findings at `RULE_THRESHOLD` with no rule yet).
- **RULES**: every active rule in `.workflow/rules.tsv` (the adaptive rule ledger), re-evaluated: work items
  since it was added, how often it fired, its target keys per work item before -> after, and a verdict:
  `WORKING`, `NOT WORKING` (its targets did not drop), `COSTLY` (it trips in half the work items or more:
  agents keep paying a red gate for it), `QUIET` (no hits at all: preventing the mistake, or not running),
  `TOO EARLY`. Step 6.
- **MEASURE**: each decision's key per work item before -> after, failure lines per work item (last 5
  against the 5 before) and tokens per work item where `wf.sh usage` recorded them. This is how "the retro
  helps" is measured, not assumed. A decision marked "too early" has fewer than 2 work items since.
- **GATE CHECK**: `DUE` when the gate has not had an independent check for `GATE_AUDIT_EVERY` work items
  (the first one after the first `GATE_AUDIT_EVERY` work items). Step 7.
- **SHARED LESSONS** (only with `LESSONS_EXPORT_DIR`) and **BUGBOT** (only when the repo has `BUGBOT.md`
  files): step 8.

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
**Check first, words last.** For every offender, first try to make a machine catch it: a setting in a
linter the repo already runs (ruff, clang-tidy, ESLint, a Roslyn analyzer), a banned-API list, or a small
custom structural rule (ast-grep, or Semgrep if the repo has it) with a message that names the fix. Only
when no check can express it (it needs judgement, or the check would flag good code) fall back to a written
lesson in `.workflow/lessons.md` or a verifier instruction, and say in the proposal why a check could not do
it. Often the answer is both: a check for the part a tool can see, a lesson for the rest. The order, and
where the worked examples are: `references/check-first.md`.

| Pattern in the history | Remedy (first choice) |
|---|---|
| A rule in RULES is `NOT WORKING` or `COSTLY` | Not a new rule: change that one (step 6) |
| The same lint or type rule fails in the gate again and again | The rule is right and agents keep tripping on it: a narrower rule with a message that names the approved pattern (`/wf-rule`); a repo lesson only if the tool cannot carry a better message |
| A mistake the verifier or the user keeps finding by reading (`review:` keys, ledger rows) | `/wf-rule` (a lint rule, banned API, import boundary or type) |
| The final CI or the remote pipeline fails on something the gate never runs (`ci:` keys) | Move a fast equivalent into `LINT_CMD`/`TEST_CMD`, or record the local command in `.workflow/ci-checks.md` so `/wf-pr` runs it (`FINAL_CI=local`) |
| The same test fails in work items that did not touch its code | A brittle or flaky test: propose a bug work item (`/wf-start`) to fix it. Never skip, retry-loop or quarantine it |
| UI keys (`ui` area): screens, QML, widgets, visual checks | A check where the pattern is visible in code (e.g. no `time.sleep` in `ui/`, `qtbot.waitUntil` instead), else a `verify: run` check the planner adds to every slice touching that UI (a repo lesson), or a missing UI test helper as a work item |
| Tests that only cover the happy path (`review:happy-path-only`, `review:missing-edge-case`) | A structural check for what is visible (an ast-grep rule: a test of a validator or limit with no `parametrize` / `@given`), plus a lesson for `/wf-plan` to name edge cases per criterion |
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
3. Apply the accepted ones on a branch `wf/retro/<YYYY-MM-DD>` from `BASE_BRANCH` (not the work item's
   branch, which is still waiting for its merge), one commit each (`chore(retro): <what> [<key>]`):
   - **A rule:** add or update its row in `.workflow/findings-ledger.md`, then follow `/wf-rule` for it in
     this chat, on this same branch (one rule per accepted proposal; the accepted proposal is its
     candidate, so `/wf-rule` does not ask again which one). `/wf-rule` replays the rule against this repo's
     real history and on look-alike decoys (`retro.sh --replay --key <the offender's keys> --decoy ...`): a
     rule the replay REFUSES is not committed, whatever was accepted, and a WEAK one is narrowed first; tell
     the user and propose a sharper one. It adds the rule to `.workflow/rules.tsv` as a **candidate** with the
     offender's keys as its targets, so later runs can tell if it worked.
   - **Config / CI checks:** edit `.workflow/config.env` or `.workflow/ci-checks.md`, then run `LINT_CMD`
     and `TEST_CMD` once: green, or red only on violations you list (and propose a cleanup work item).
   - **A test to fix:** do not fix it here. Write the one-paragraph `/wf-start` brief (test, failures,
     work items, cause) into `retro-log.md` and tell the user to start it.
   - **A repo lesson:** add one line to `.workflow/lessons.md` (create it with a `# Repo lessons` heading
     and the note "Read by /wf-plan and printed by wf.sh slice-start. Each line: what to do, why, evidence
     key, date. When a check enforces a line, /wf-retro proposes deleting it, asked on its own."). One line, as narrow as the evidence: it starts
     with its scope (the folders or kind of slice it applies to), names the fix, and ends with the key and
     date: "- [ui/, *.qml] Add `verify: run` with the screenshot test for each screen touched: UI tests failed
     in 4 of the last 6 work items [test:tests/ui/...] (2026-12-12)". Broad, unscoped lessons do more harm
     than good. At most 15 lines: if full, propose which line a check could replace instead.
4. Show the user the commits and the check results. Leave merging and pushing to them. Medical-device
   repos: a new check or a changed gate command is a change to the verification toolchain; say so, so
   the user can log it the way their process asks.

## 6. Keep the rules adaptive and few (every run)
Rules are not added once and forgotten: every run re-evaluates them (RULES), and the set should get
sharper and smaller over time, not only longer. After the offender proposals, add numbered items for:
- **`NOT WORKING`**: its targets still come back. Propose the next stronger layer or a sharper version
  (a lesson becomes a check; a check gets a wider scope or a message that names the fix), never a second
  rule for the same key. An accepted remedy that is `REGRESSED` is the same case.
- **`COSTLY`**: agents trip on it in most work items, so each costs a red gate and a fix. The rule is
  usually right and its message is not steering them: propose a rewrite of the message that names the
  approved pattern, or a repo lesson that `/wf-plan` reads, never a weaker rule.
- **`QUIET`**: run `retro.sh --replay` for it, with the check command and decoys recorded for that rule in
  `.workflow/rules-log.md` (`/wf-rule` writes them there). Still flags its old failures: it is preventing them, keep it.
  Flags nothing (not running, or the code it guarded is gone): say so; that is evidence for the user, not a
  removal.
- **`CANDIDATE`**: a rule in its trial (new or changed code only, or a warning, for `RULE_TRIAL_ITEMS`
  work items). `READY TO PROMOTE`: propose making it an error on all code (`retro.sh --rule-promote <id>`,
  a normal yes). `FALSE ALARMS`: it flagged good code (`review:false-alarm-<id>` keys): propose a narrower
  version and a new replay, never promotion. Narrowing a **candidate** for its recorded false alarms is
  the one allowed narrowing: it has not yet become a check the repo relies on. A false alarm a person points out at the code read or in a
  PR reply to a bot is recorded the same way (`wf.sh record review false-alarm-<id> "<text>"`).
- **Wording and overlap:** rules or lessons that say the same thing, or say it at length. Propose a merge
  (`retro.sh --rule-merge <id> <into>`: the merged rule covers both scopes, never less than either) or a shorter wording (`--rule-edit`).
  Lessons: at most 15 lines, each one line. More than 15 active rules: propose merges.
These need a yes like any other item. Rewording, merging and moving to a stronger layer are normal changes.

**Removing a rule is hard on purpose.** A rule is never removed because it is inconvenient, costly or
quiet. Only when the user, asked about that one rule on its own (never inside the after-PR batch, never
bundled with other items), answers with an explicit yes: show the rule, its RULES line, its replay result
and why removal is proposed (a type or a stronger check now makes the mistake impossible, or the code it
guarded is gone), and ask "Remove rule <id>? This needs your explicit yes." Then record it with
`retro.sh --rule-retire <id> --approved-by "<the name the user gives when asked, or user>" "<reason>"` (refused during `PHASE=build`) and remove it
from the tool's config in its own commit, with a `decisions.md` entry. Show the user the line it prints.
The name alone proves nothing, so the change also shows up where a person reads: the diff guard reports
every `retired:` status in `rules.tsv` and every deleted line of `.workflow/lessons.md` as a `project-rule`
finding, and so does a rule row deleted outright or merged away (and a removed check as loosened lint), so it is in front of the user at the code read unless
their decision is in the allow-file. Deleting a lesson follows the same rule.

**Housekeeping:** `wf.sh` keeps the failing code of each red gate under local `refs/wf/snap/` (the files as
they were, untracked non-ignored ones included) and each work item's head under `refs/wf/head/`, for the
replay. When more than 20 work items have them, propose `<RETRO> --prune-snaps --keep 20` as a numbered
item and run it only on a yes. It deletes only those local refs, never branches or history.

## 7. Check the gate itself (when GATE CHECK says DUE, or the user asks)
Every check in the workflow trusts the gate; built-in gates miss their own defects. Run `<RETRO> --gate`
and launch the `verifier` subagent (read-only) with `SCOPE=gate` and that output as its packet. Its
findings are proposals in the same numbered list, at most 3 in after-PR mode, each a change that
**tightens** the gate (a `pipefail`, a test folder added, a stale suppression decision reopened). Then add
a dated entry to `.workflow/gate-audit.md` (create it with a `# Gate checks` heading):
`## <YYYY-MM-DD> - verifier: <HOLES n | NO HOLES FOUND>`, one line per finding and the user's answer. That date
resets the count. Medical-device repos: a changed gate command is a verification-toolchain change.

## 8. Lessons beyond this repo (only when set up)
- **Export (opt-in, off by default).** With `LESSONS_EXPORT_DIR` set, a repo lesson or rule that is
  `WORKING` across at least `RETRO_MIN_ITEMS x 2` work items may be offered for the shared template:
  "Export this lesson to <dir>/<tag>.md for other <language> repos?" On a yes:
  `<RETRO> --export <tag> "<the lesson line>"`. It writes the folder only; the user commits it there.
- **Import.** SHARED LESSONS lists lessons other repos exported that this repo does not have. Offer at most
  2 per run that fit this repo's languages and folders, as normal proposals: each needs a yes, and is
  rewritten to this repo's scope before it goes into `.workflow/lessons.md`.
- **Cursor Bugbot.** When BUGBOT lists files, or the user says the repo uses Bugbot: read the `BUGBOT.md`
  files, and ask the user once to paste Bugbot's learned rules (they live in Cursor's Bugbot dashboard,
  not in the repo, as far as we know). List any that contradict `.workflow/lessons.md` or `rules.tsv` (one
  says do X, the other forbids it) as proposals: which one wins, and the edit to the other. Contradictions
  make agents flip between fixes.

## Never
- Apply, commit or edit anything before the user answers.
- Loosen, disable or narrow a check (narrowing a candidate rule for its recorded false alarms, before
  promotion, is allowed), add a suppression, skip or quarantine a test, raise a limit
  (`MAX_*`), or lower a threshold to make a key go away. A failing check that is right stays.
- Re-propose a key the user rejected or parked unless the script marks it `REOPENED`.
- Change the kit, the global rules, or anything outside this repository (the one exception: `--export` into
  `LESSONS_EXPORT_DIR`, on a yes).
- Remove or retire a rule or lesson without the user's explicit yes to that one item, asked on its own.
- Edit locked tests, run during `PHASE=build`, merge, push or open a PR unless the user asks.
