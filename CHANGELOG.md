# Changelog

All notable changes to the gated agent workflow kit. Each section covers the
diff between one release tag and the one before it. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

Nothing yet.

## [4.0.0] - not yet tagged

Test locks are gone (issue #45). Tests are ordinary files: a slice's
acceptance criteria are checked by the gate, the verifier per slice, the branch
verifier and your code read at the PR stage, not by a lock on the test files.

### Removed

- `wf.sh lock` (it now exits 2 with a note), the locked-test check in every
  gate (exit 3, `LOCKED-TEST-CHANGED`), the fail-first check at lock time,
  `locked-tests.txt`, `LOCK_SHA` and the `gate-locked` failure-history key.
- The "locked test wrong" brief reason and its route through `/wf-escalate`.

### Added

- **Test edits** in `traceability.md`: `wf.sh pr` lists every test file that
  existed before the branch and changed on it, and every test changed after
  the commit that added it, with the commits and the diff, and prints
  `TEST-EDITS: <n>`. It blocks nothing; the PR description and your code read
  show each one. A test file is a planned test path or one that looks like a
  test (`tests/`, `test_*`, `*_test.*`, `*.test.*`, `*.spec.*`, `*Test.*`).

### Changed

- `wf.sh slice-start` marks the slice `implementing` straight away, so the stop
  hook gates from the start of the slice. Write the tests first and watch them
  fail (`references/tdd.md`), then the code; the slice is one commit.
- Traceability (`traceability.md`, slice reports, the verifier's packet) lists
  each slice's tests from its `Tests to write` lines in `outline.md`.
- A test may be changed when the test itself is wrong; the slice summary says
  why. The verifier treats a test loosened to get green as an IMPORTANT finding.
  The diff guard still fails on skipped or switched-off tests.
- `/wf-debug` commits its failing regression test on the work item branch
  (creating `wf/<work-item>` first if needed) instead of locking it.
- `/wf-retro` still reads `locked:` keys in history written before 4.0.0.

### Upgrading

A work item in progress keeps working: `slice-start` resumes an
`implementing`, `started` or `escalated` slice as before, and an old
`locked-tests.txt` is ignored.

## [3.8.0] - not yet tagged

### Added

- **Attack the premise after a failed fix** (#52, after pstack's
  `principle-attack-the-premise`). The first red gate run is a plain fix. From
  the second on, `wf.sh gate` prints `PREMISE`: before another fix, write down
  the one sentence the last fix assumed, test it with a probe that would come
  out differently if it were false, and record it with
  `wf.sh note <S> premise "<premise> - <probe> - held|false"`. A false premise
  means the next fix starts from what the probe showed. At the cap, `CAP` asks
  for the premise before the brief. A diff guard red does not ask (the cause
  is the line it names). The message also carries pstack's two other points:
  look at where the failures fall, not only how far off they are; and when
  the premise is false, change what puts the failure there instead of adding
  something that cleans up after it (a retry, a sleep, a catch-and-ignore).
- The gate warns (`WARNING`, never a refusal) when a red run comes after a
  premise was asked for and none was recorded.
- `wf.sh brief` lists each recorded premise under the evidence
  (`Premise checked:`), or leaves a `<...>` field for it when a premise was due
  and none was recorded, so `wf.sh unfilled brief` catches it.
- False premises go into the failure history (source `premise`, key
  `premise:false`). `/wf-retro` lists them in a new **PREMISES** section as rule
  candidates; they never count as failures, offenders or rule hits.
- `/wf-debug` step 3: after a failed hypothesis, attack its premise before the
  next one. The `slice-builder` does the same on `PREMISE` and returns
  a `Premise:` line when it escalates.

### Changed

- **Red-run cap 2 -> 3** (`MAX_STOP_RUNS`, and `MAX_SAME_FAILURE` 2 -> 3), so a
  slice gets a plain fix, then a premise-led fix, before the brief. Existing
  repos keep the values in their `.workflow/config.env`; change them there to
  adopt the new ones.

## [3.7.0] - not yet tagged

The PR description is now a one-minute briefing for the reviewer (#55), an idea
taken from pstack's "Opening a PR" playbook.

### Changed

- `pr-description.md` template: `Why`, `What changed`, `Scope`, `Tradeoffs`,
  `Blast Radius` and `Verification`, at most 40 lines, with logs and long lists
  linked instead of pasted. The traceability table and manual checks from
  `traceability.md` move into a folded `Traceability and evidence` block below
  the briefing, so every requirement and hazard ID stays in the PR.
- `/wf-pr` step 4 fills the new headings. Blast Radius names the one fact the
  change is safe because of, labelled measured, inferred or guess. Rule
  candidates go under Scope follow-ups.

### Added

- `wf.sh pr-check [<file>]`: fails with a list when the description is over 40
  lines above the traceability block, has headings missing, unknown or out of
  order, has `<...>` fields left, or leaves out a requirement or hazard ID that
  `traceability.md` names. Covered by `test-wf.sh`.

## [3.6.0] - 2026-12-14

Cursor is now **Grok Build** (renamed 30 November 2026). The kit and its docs
follow the new name; entries below this one keep the old name.

### Changed

- User-facing text in the README, docs site, guide, slides, cheat sheet,
  skills, rule, hooks and scripts says Grok Build instead of Cursor. Paths and
  identifiers that Grok Build still uses are unchanged: `.cursor/`,
  `.cursor-plugin/`, `~/.cursor/plugins/local/`, `rules/*.mdc`,
  `.cursor/hooks.json`, `CURSOR_PLUGIN_ROOT`, `hooks/cursor-hooks.json` and the
  `cursor-local` layout name in `/wf-update`. Nothing to change in an install.
- Team marketplace steps follow Grok Build's dashboard: **Plugins & MCPs ->
  Team marketplaces -> New marketplace -> Import from a repository**.
- Version requirements read "Grok Build, or Cursor 2.4 or later" (2.5 for
  plugins).

### Docs

- The docs site's front page has a card for the self-correcting audit and a
  list of all 12 commands, with links to the latest release and the changelog.
- The guide has a new section 11, Self-correcting audit (record, rank and
  propose, you decide, rules proven and trialled with promote / keep / revise /
  drop, the gate checking itself). Its link to `retro-audit.md` works from the
  site.
- The slides have a new slide on the audit (18 slides). The workflow diagrams
  no longer show a per-slice show-me by you: the verifier's PASS commits a
  slice, caps are 1 fix round, and an escalation keeps the work and offers
  resume, replan or rethink. The PR slide adds the retro and closing summary.
- The workflow picture (`docs/media/image1.png`) adds the retro and is now
  drawn from `docs/src/media/flow.html`.
- The cheat sheet's `/wf-build` and `/wf-pr` cards match the current flow, and
  the README lists `/wf-audit`, `/wf-rule` (with candidate trials) and
  `/wf-update` under "Run it".
- The guide's code review table says the verifier re-checks at most once.

## [3.5.0] - 2026-12-14

### Added

- **Revise a candidate rule.** After a candidate rule's trial, `/wf-retro` now
  offers four choices: promote, keep on trial, revise or drop. Revise is for a
  rule that does not yet say what it is for: you say what it should catch, the
  agent drafts a new version from your note and the rule's false alarms,
  replays it with those false alarms as decoys, and on your yes records it with
  `retro.sh --rule-revise <id> [--fires ...] [--targets ...] --note "<why>"
  "<new summary>"`. The rule stays a candidate and goes back into a fresh
  trial: its trial count and false alarms start again, and its revision number
  goes up (shown in RULES). The old version, your note and the earlier false
  alarms stay in `.workflow/rules-log.md` and the failure history. Only
  candidates can be revised; an active rule is never sent back to a trial.
- `retro.sh --rule-show <id>`: the rule, its log lines and every false alarm
  recorded for it, marked as current or earlier trial.
- `.workflow/rules.tsv` has two new columns, `trial_from` and `revision`.
  Older files without them keep working (the trial runs from `added`).

### Fixed

- A candidate rule narrowed for its false alarms could never be promoted:
  the old false alarms kept counting because the trial always ran from the
  date the rule was added. Its trial now runs from its last revision.

## [3.4.0] - 2026-12-14

### Changed

- `/wf-start` no longer asks "Continue with `/wf-research` now?" on a feature
  (or `/wf-debug` on a bug). Approving `questions.md` is the go-ahead, so it
  goes straight on to the next stage in the same chat. The small track still
  asks, since research is optional there.
- `/wf-start` with no description only sets up or refreshes the repo's
  `.workflow/` (for example after a plugin update) and stops; it creates no
  work folder and leaves `.workflow/active.env` alone.

## [3.3.0] - 2026-12-14

Escalations and hand-backs give clear context (#41).

### Changed

- **Briefs stand alone.** The user often runs other work in parallel and reads a
  brief cold. `wf.sh brief` now writes it in a fixed order: what we're doing
  (work item, slice and goal, branch), what we've done (every slice's state and
  commit, what is in place, each attempt and why it did not work), what we're
  stuck on (with the verifier's last finding and the failing lines of the last
  gate run quoted, not only a path), why we're stuck, and what we need from you
  (the decision as one statement and exactly 3 options, one recommended). The
  script fills the context, progress, counts and evidence; the agent fills the
  rest.
- `/wf-escalate` takes the user's own words as an answer, not only an option
  number, and shows an unanswered brief again in full.
- The `slice-builder` returns `Tried:` and `Evidence:` lines when it escalates.
- Every hand-back stands alone (rule): what we're doing, what happened, what we
  need from you. Stage hand-offs recap what the stage produced before asking to
  continue.
- **Lower retry caps**, so a problem the agents cannot fix quickly reaches you
  early: `MAX_STOP_RUNS` 5 -> 2, `MAX_VERIFY_ROUNDS` 2 -> 1,
  `MAX_SAME_FAILURE` 3 -> 2 (it only matters when `MAX_STOP_RUNS` is raised).
  Existing repos keep the values in their `.workflow/config.env`; change them
  there to adopt the new ones.

### Added

- `wf.sh unfilled [brief|summary|<file>]`: lists the `<...>` fields still to fill
  (exit 1 if any). Run before showing a brief or the summary.
- **Closing summary**: the last step of `/wf-pr`, after the approval and the
  retro audit, runs `wf.sh summary`. It writes `summary.md` in the work item
  from the new template `kit/templates/summary.md`: what we did (each slice,
  result, commit), how (the approach, and each decision and escalation with how
  it was answered), the checks, what the retro proposed and the answers, and
  what we need from you. Edit the template to change the format.
- CI checks that the skills keep the brief, the free-form answer and the
  summary.

## [3.2.2] - 2026-12-14

### Added (repository)

- A `release` GitHub Actions workflow: pushing a `vX.Y.Z` tag creates its
  GitHub release, with that version's section of this file as the notes
  (GitHub-generated notes when there is none). A tag that already has a
  release is left alone; running the workflow by hand backfills any tag
  without one.

### Fixed (repository)

- Compare links for 3.0.0 to 3.2.1 at the end of this file, and `[Unreleased]`
  now compares from the latest tag.

## [3.2.1] - 2026-12-14

### Changed

- Trimmed the skills for tokens (`docs/skill-review.md` has the before/after
  assessment). All 12 descriptions are now "what it is + Use when ...", about
  44% shorter; they are in context on every turn. `wf-start`'s first-run setup
  and four conditional parts of `wf-retro` (review comments, rule upkeep, the
  gate check, lessons beyond the repo) moved to `references/` files that load
  only when needed. CI now keeps descriptions short and each `SKILL.md` within
  about 5,000 tokens.

## [3.2.0] - 2026-12-14

`/wf-retro`, the self-correcting audit (#34), with the follow-ups from the
literature check (issue #35, PR #39) and the example rules (issue #36, PR #40),
both folded into #34.

### Added

- **`SELF_AUDIT`** (default true): the master switch for the whole audit.
  `false`: `wf.sh` writes no history, snapshots or work-item rows;
  `observe`, `record` and `usage` print SKIPPED; `/wf-pr` skips the trends
  report and `/wf-retro`; `/wf-rule` skips the ledger, replay and trial;
  `retro.sh` prints `OFF`. Checks, gates, lessons and rules are unchanged.
- **`/wf-retro`**, a self-correcting audit that runs at the end of every
  `/wf-pr` (and by hand). It ranks the failures that keep coming back in
  this repository across work items (lint and type rules, compiler
  diagnostics, failing tests, UI tests and checks, final-CI checks, code-read
  findings), reads the code behind the big repeat offenders, and proposes at
  most 3 repo-level fixes at the strongest layer: a `/wf-rule` rule, a fast
  check moved into `LINT_CMD`, a work item for a brittle test, or a line in
  `.workflow/lessons.md`. The user answers yes / no / later per item and can
  add their own observations; nothing is applied without a yes, on its own
  `wf/retro/<date>` branch, and no check is ever loosened.
- `skills/wf-retro/scripts/retro.sh`: the read-only ranking (offenders,
  per-area summary, this work item's failures, earlier decisions, ledger rule
  candidates) and `--decide` to record an answer. Rejected or parked keys stay
  quiet until they spread again (REOPENED); accepted ones that fail again are
  flagged REGRESSED. Self-test: `test-retro.sh`.
- `.workflow/failure-history.tsv`: `wf.sh` now records every red gate (with
  stable keys parsed from ruff, pyrefly, mypy, eslint, tsc, clang-tidy,
  gcc/clang, MSVC, dotnet, pytest, ctest and jest output), locked-test edits,
  caps, verifier FIX/STOP verdicts and briefs.
- `wf.sh record <area> <key> <text>`: `/wf-pr` records each failing final-CI
  check and each thing the user sends back at the code read.
- After a literature check (closed-loop behavioural rules, falsification-gated
  memory, human-gated self-improvement, Lauren Tan's lint-first pyramid):
  each proposal states what "works" means (its keys stop appearing), lessons
  must be scoped and evidence-backed, GitHub PR review comments from people
  are recorded when `gh` works, and every run proposes pruning: a regressed
  fix moves to a stronger layer, lessons a check now enforces are deleted.
- **Agent observations** (`wf.sh observe <S|PR> <area> <key> <text>`): the
  audit cannot read chats, so agents write what they noticed while it is still
  in context. Each slice's writer (or slice-builder) reports its own redos and
  friction before the commit; `/wf-pr` reports trends across the work item
  before the retro. `/wf-retro` lists them in `## OBSERVED` as weaker evidence:
  they support an offender, and at most one observation-only proposal is made
  per run.
- Failure keys understand ruff's full (multi-line) output and ast-grep's
  `error[rule-id]:` lines, not only the concise `path:line:col: CODE` form.
  `wf.sh keys <log>` prints the keys a log would give.
- The history files are union-merged (`.workflow/.gitattributes`, written by
  `wf.sh` and `retro.sh`), so parallel branches never conflict on them, and
  carry timestamps, so a failure later on the day of a decision counts.
- Settings `RETRO_AFTER_PR` (default true), `RETRO_MIN_ITEMS` (2),
  `RETRO_UI_PATTERN`.
- **Adaptive rule ledger** (`.workflow/rules.tsv`, `retro.sh --rule-add`,
  `--rule-edit`, `--rule-merge`, `--rule-retire`). `/wf-rule` registers each
  rule with the key it fires as and the keys it targets. Every `/wf-retro`
  run re-evaluates each active rule: how often it fired, its targets per work
  item before and after, and a verdict (WORKING, NOT WORKING, COSTLY, QUIET,
  TOO EARLY). It proposes rewording, merging or a stronger layer to keep the
  rules few and concise. Removing a rule needs the user's explicit yes to that
  one rule, asked on its own, and is recorded with who approved it. It is
  refused during a build, and the diff guard reports every retired rule and
  every deleted lesson line as a `project-rule` finding, so a person sees each
  removal at the code read.
- **Replay test for new rules** (`retro.sh --replay`). Runs a rule in a
  throwaway worktree at the kept snapshots of the failures it targets (it
  must flag them) and at recent work items' heads and HEAD (it must pass).
  `/wf-rule` runs it before keeping a rule; a REFUSE means the rule is not
  committed.
- `wf.sh` keeps the failing code of every red gate and `record` as a local
  commit under `refs/wf/snap/` (working tree and index untouched, never
  pushed), in a new `snapshot` column of `failure-history.tsv`, and each work
  item's head under `refs/wf/head/` so replay still finds it after a squash
  merge. `retro.sh --prune-snaps --keep N` drops the refs of older work items.
- Ruff `TID251` (banned API) failures are keyed by the banned name
  (`lint:TID251:time.sleep`), and a rule's fires key covers its sub-keys, so
  two ban rules can be told apart.
- **Measurements** (`## MEASURE`): each decision's key per work item before
  and after, failure lines per work item, and tokens per work item.
  `.workflow/work-items.tsv` (written by `wf.sh pr`) counts clean work items
  too; `wf.sh usage <tokens>` records tokens, offered by `/wf-pr`.
- **Independent check of the gate** (`retro.sh --gate`, verifier
  `SCOPE=gate`): every `GATE_AUDIT_EVERY` (10) work items the read-only
  verifier looks for ways a broken change could still pass the gate (hidden
  exit codes, unchecked folders, CI/gate drift, stale suppressions). Results
  in `.workflow/gate-audit.md`; findings only ever tighten the gate.
- **Opt-in lesson export** (`LESSONS_EXPORT_DIR`, `retro.sh --export`):
  proven lessons can be shared to a folder other repos read; they are offered
  there one by one. Off by default: lessons stay in the repo.
- `/wf-retro` lists Cursor Bugbot `BUGBOT.md` files and asks for Bugbot's
  learned rules once, to flag contradictions with the repo's lessons and rules.
- **Check first, words last**: `/wf-retro` now tries a deterministic check
  for every repeat offender (a linter setting, or an ast-grep / Semgrep
  structural rule) before a written lesson, and says why when it cannot.
  The order is in `skills/wf-retro/references/check-first.md`; the worked
  examples are in `/wf-rule`'s how-to (#36).
- Settings `GATE_AUDIT_EVERY` (default 10) and `LESSONS_EXPORT_DIR` (empty).
- **From the literature check** (arXiv 2611.14326 falsification-gated memory,
  Cursor Bugbot learning, Lauren Tan): `--replay` runs **decoys**
  (`--decoy "<cmd>"`, look-alike code the rule must pass) and needs at least
  one, plus `--min-flagged` (2) old failures, for a KEEP. Hits in today's
  code are WEAK, not a refusal; with `--new-only` they are a backlog for a
  cleanup work item (block new cases first). New rules start as
  **candidates** for `RULE_TRIAL_ITEMS` (3) work items; `--rule-promote`
  makes one active once its trial had no false alarms
  (`review:false-alarm-<id>`). Setting `RULE_TRIAL_ITEMS` (default 3).
- **Near misses in every example's proof** (literature check: falsification
  probes, arXiv 2611.14326): each ast-grep rule test lists look-alike code the
  rule must pass, the Ruff examples' good files carry decoys, and
  `test-examples.sh` fails if a rule test has none. "Adopting one" adds the
  step for a repo's own rules.
- **Example rules** (`skills/wf-rule/examples/`, issue #36): a starter set of
  proven checks for static analysis and tests, Python first with C++
  examples. Python: Ruff bug-finding families, TID251 bans with fix-it
  messages, import-linter boundaries, Pyrefly strict on new code, strict
  pytest settings, no network in unit tests (pytest-socket), no sleeps in
  tests and nothing blocking on the Qt GUI thread (ast-grep), Hypothesis
  property tests, parametrized edge-case tests, a diff-cover floor. C++:
  clang-tidy starter, strict warning flags, banned C functions and raw
  new/delete (ast-grep), an ASan/UBSan preset. Each has the config, the
  agent-facing message, a bad example it flags and a good one it passes,
  the `/wf-retro` keys it answers and the hazard it helps with. Nothing is
  switched on: `/wf-audit`, `/wf-rule` and `/wf-retro` offer them.
- `examples/how-to-write-a-check.md`: how to write your own deterministic
  check, with one worked example ("a test of a numeric input that is not
  parametrized") as an ast-grep rule, a Semgrep rule and a Pylint plugin.
- `examples/test-examples.sh` proves every example; a new CI job runs it with
  all tools installed.
- `retro.sh` prints an `## EXAMPLES` section: the shipped examples whose
  pattern fits each repeat offender (`examples/index.tsv`).

### Changed

- `/wf-pr` records CI and code-read failures and ends with the retro audit
  (new step 7: trends report, token question, then the retro).
- `/wf-build` step 6 and the slice-builder agent report each slice's own redos
  and friction with `wf.sh observe` (at most 3 per slice).
- The diff guard reports every rule removal in `.workflow/rules.tsv` (retired,
  merged away or deleted) and every deleted line of `.workflow/lessons.md`.
- `wf.sh verdict` takes an optional reason; `wf.sh slice-start` prints
  `.workflow/lessons.md`, and `/wf-plan` reads it.
- `/wf-retro` proposes a deterministic check before a line in
  `.workflow/lessons.md`; a lesson is for what no check can express.
- `/wf-audit` and `/wf-rule` start from the matching example when there is
  one.

### Added (docs, #42)

- `docs/retro-audit.md`: a "Why it works this way" section with the research the
  audit is built on (arXiv 2607.13091, 2611.14326, 2611.38501, Lauren Tan, Cursor
  Bugbot) and where each finding shows up in the kit.

### Fixed (docs, #42)

- The guide and the slide deck now count 12 skills and name `/wf-audit`,
  `/wf-rule` and `/wf-retro`.

## [3.1.0] - 2026-12-11

### Added

- **`/wf-audit`** (#30): checks which deterministic checks the repo gives its
  agents, for every language present (Python, C/C++ incl. Qt/QML, C#/.NET,
  TypeScript/JavaScript, shell, CI YAML, Rust, Go). For each area (format,
  lint, types, compiler settings, boundaries, bans) it reports enforced,
  configured but not enforced, or missing, ranks what to add by value to
  agents, proposes a fast `LINT_CMD` and a slow `CI_CMD`, and writes
  `.workflow/tooling-audit.md`. Read-only unless you pick recommendations,
  which go on a `wf/audit/<date>` branch. Never loosens a check or adds
  suppressions; repeat mistakes are handed to `/wf-rule`.
- `skills/wf-audit/scripts/audit.sh`: the scripted, read-only inventory
  (languages, tools and where they run, binaries on PATH or in a venv,
  suppression counts, prose rule files). Self-test: `test-audit.sh`.
- `skills/wf-audit/references/checklist.md`: the tools per language and area,
  with fast and slow commands and starter config.

### Changed

- `/wf-start` uses `audit.sh` to propose `LINT_CMD` and offers `/wf-audit`.
- `/wf-rule` reads `.workflow/tooling-audit.md` to pick a tool the repo runs.

## [3.0.0] - 2026-12-11

A leaner build stage (proposal: "lean build stage for the gated workflow").
Research on Grok Build / Cursor subagents, Anthropic, Cognition and HumanLayer
found the token cost came from the workflow's shape: up to 9 agents per slice,
fresh agents for every fix round, and control flow written as prose. v3 keeps
the gates and cuts the agents: one writer, one checker, one script.

### Added

- **`wf.sh`** (`skills/wf-build/scripts/`): the deterministic half of the build.
  `state`, `check-outline`, `slice-start`, `lock`, `gate`, `evidence`,
  `verdict`, `note`, `commit`, `brief`, `pr`, `report`. `commit` refuses unless
  the verifier's PASS is recorded and the gate is green on the exact tree hash;
  slice commits carry `Req-IDs:`, `Verified-by:` and `Gate:` trailers.
  Self-test: `test-wf.sh`.
- **`verifier`** subagent (read-only): one per slice, resumed for fix rounds
  (`MAX_VERIFY_ROUNDS=2`), and one for the branch when there are 2+ slices. It
  skips style and lint, which the gate proved.
- `wf.sh brief` keeps every change, committed or not, on a `wf-backup/...`
  branch without touching the working tree, then starts the decisions.md entry.
- `wf.sh pr` writes `traceability.md` (req ID -> slice -> locked tests -> commit,
  manual checks, parked notes) and runs the diff guard on the whole branch.
- Outline acceptance criteria say how they are verified: `verify: test` (a
  locked test), `verify: run \`<cmd>\`` (a command that drives the real
  program; every gate runs it) or `verify: manual` (your code read);
  `wf.sh check-outline` checks the outline before you approve it.

### Changed

- `/wf-build`: your chat writes each slice (`BUILD_MODE=chat`, default), one
  slice at a time on one work item branch; `BUILD_MODE=subagent` moves writing
  into one `slice-builder`. No worktrees, waves or merges.
- The stop hook is a backstop that runs `wf.sh gate`; the commit gate holds
  even if the hook does not fire. It also understands the Grok Build engine's
  hook input (`hookEventName`) and answers with `{"decision":"block"}`; at the
  cap it sends the agent to write the brief instead of stopping it.
- `/wf-start` and `/wf-debug` restate the request in the agent's own words
  before asking questions or investigating.
- Grok Build engine support (untested live): `hooks.json` also registers
  `SubagentStop` (Claude Code still gates only its main `Stop`); `/wf-build`
  asks for the verifier in the foreground and resumes it with `resume_from`;
  README section "Grok Build CLI / TUI". The engine allows subagents one level
  deep, which v3 never exceeds.
- Reports label each claim measured, inferred or guess; a verifier finding the
  chat disagrees with goes back to the verifier with counter-evidence instead
  of being dropped (from Lauren Tan's pstack).
- `/wf-pr`: gate on the final tree, final CI once, PR description from
  `traceability.md`; no lens reviewers.
- `/wf-escalate` carries out your answer to a brief (resume, replan, rethink).
- `/wf-debug` locks the regression test with `wf.sh lock`.
- `config.env`: 36 settings down to 20.

### Removed

- Subagents `slice-orchestrator`, `pr-orchestrator`, `slice-reviewer`,
  `acceptance-verifier`, `lens-reviewer`, `finding-verifier`,
  `escalation-triage` (the copy installer deletes old copies).
- Parallel slices, quick lane, escalation triage and lock overrides, with
  their settings (`PARALLEL_*`, `WORKTREE_*`, `QUICK_LANE`, `AUTO_APPROVE`,
  `AUTO_TRIAGE`, `NIT_POLICY`, `LOCK_OVERRIDES`, `MAX_REVIEW_ROUNDS`,
  `MAX_PR_FIX_ROUNDS`, `MAX_TRIAGE_ROUNDS`, `MAX_SLICES_PER_RUN`,
  `MAX_REVIEW_AGENTS`). For parallel work, run separate work items in Grok
  Build's own worktree agents.

## [2.4.0] - 2026-12-11

Moves checks a tool can do out of LLM review, following Lauren Tan's "make every
correction a deterministic check". A finding a reviewer catches costs a fresh
builder and a fresh re-reviewer; the same mistake caught by the stop hook goes
straight back to the builder that made it.

### Added

- **Diff guard** (`hooks/diff-guard.sh`, `DIFF_GUARD=true`): after build, tests
  and lint pass, the stop hook fails a slice whose added lines bring in an
  inline suppression, a skipped or focused test, a weakened CI step or a
  loosened lint config, unless the work item's `allowed-suppressions.txt` lists
  it with your decision. `/wf-pr` runs it over the whole branch.
  `DIFF_GUARD_EXCLUDE` skips paths; `DIFF_GUARD_EXTRA` adds one project pattern.
  Self-test: `hooks/test-diff-guard.sh`.
- **Checkable findings**: `slice-reviewer` and `lens-reviewer` tag findings a
  lint rule, banned API, import boundary, type or compiler flag could catch.
  Slice reports list them; `/wf-pr` counts them in `.workflow/findings-ledger.md`
  (new template) and lists repeats as rule candidates (`RULE_THRESHOLD=2`).
- **`/wf-rule`**: turns ledger rows that keep coming back into a rule in a tool
  the repo already runs, with an agent-directed error message, good and bad
  examples as proof, a cleanup of existing hits, and an offer to delete the
  prose the rule replaces. Commits on `wf/rule/<slug>`; never loosens a check.

### Changed

- Slice reviewers no longer hunt for suppressions line by line (the guard does),
  but treat an unexplained line added to `allowed-suppressions.txt` as Critical.
- `install-into-repo.sh` copies `diff-guard.sh` and its self-test too.

## [2.3.0] - 2026-12-11

Cuts the agents, tokens and test time a small change costs. A one-slice UI
tweak used to start at least 6 fresh subagents and run the full suite about 8
times; the quick lane runs 2 subagents and reuses green runs.

### Added

- **Quick lane** (`QUICK_LANE=auto`, `wf-build/references/quick-lane.md`): a
  small-track or one-slice work item with no hazard IDs and no high risk flag
  is built by your chat through one `slice-builder` and checked by one
  `slice-reviewer MODE=quick`, which is also the acceptance verdict and the
  branch review. No orchestrators, no worktree. It switches to the full lane if
  the diff is bigger than tier S.
- **`LINT_CMD`**: fast static analysis (for example ruff and pyrefly) that the
  stop hook runs after `TEST_CMD`; a failure is reported as `Failed step: lint`.
- **Full CI once, at the end.** The build loop runs only `BUILD_CMD`,
  `TEST_CMD` and `LINT_CMD`; `CI_CMD` and the slow checks run once at the PR
  stage. `FINAL_CI=local|remote` picks where, and `PUSH_FOR_CI=true` lets the
  PR stage push the development branch so the remote CI starts early.
- **Green-run reuse** (`REUSE_GREEN_RUNS=true`): the stop hook logs a hash of
  the working-tree files (`# tree <hash>`), and `wf-build/scripts/green-run.sh`
  tells a later check to reuse a green run of the same files instead of running
  the suite again (orchestrator check, acceptance log, merge, PR stage).
- **`NIT_POLICY=park`** (default): branch-review NITs are listed for your code
  read instead of each costing a builder and a re-review. `fix` restores the old
  behaviour.
- A "Cost" section in `build-report.md` (subagents new and resumed, test runs
  run and reused, fix rounds and their cause), and a `Test runs:` line in the
  slice orchestrator's result.
- README: suggested models per agent, and the Python virtual-environment setup
  that lets slice worktrees reuse one environment.

### Changed

- Fix rounds **resume** the slice's builder (and the reviewer that raised the
  findings) by agent ID instead of launching new ones; a fresh agent only when
  resuming is not possible.
- In nested mode a **wave of one slice** is run by your chat directly: no
  slice-orchestrator for a slice that runs alone.
- A **one-slice work item** in the full lane gets the branch lenses in its
  slice review, and the PR stage runs no lens reviewers (a `safety-hazard`
  reviewer still runs when hazard IDs are in scope).
- An internal call between the repo's own modules or services no longer counts
  as high risk on its own (no tier bump); device-facing, persisted or published
  interfaces still do.
- Reviewers no longer report what `TEST_CMD` and `LINT_CMD` already check.
- The resumed-slice steps moved from `slice-loop.md` into `resume.md`, read
  only for a resumed slice; the always-apply rule is shorter (the build
  mechanics live in the `/wf-build` skill).

## [2.2.0] - 2026-12-10

On `main`, but the `v2.2.0` tag has not been pushed yet.

### Added

- **Escalation triage.** An escalation in `/wf-build` goes first to a
  read-only escalation-triage subagent, launched by the scheduler. It decides:
  - **RESUME**: the slice keeps its branch and work and gets a fix round
    scoped to the smallest change.
  - **REPLAN**: a minor plan edit that keeps every goal, requirement ID and
    hazard mitigation, logged in `decisions.md`. A slice is rebuilt from
    scratch only when triage finds its implementation poorly designed, as part
    of a replan with `Restart: yes` and a note on what to do differently.
  - **STOP**: the only outcome that reaches you, as one escalation brief with a
    question and numbered options. Two readings of your intent is always a STOP.
- Settings: `AUTO_TRIAGE` and `MAX_TRIAGE_ROUNDS` (default 2).
- Triage takes lock overrides into account. For a test locked by an earlier
  slice it can resume with guidance to override it the recorded way or to
  restore it and fix the code. It stops for hazard-linked or coverage-dropping
  overrides or when `LOCK_OVERRIDES=false`, and never amends a merged slice.
- The stop hook escalates early when the same failure (failing lines, numbers
  masked) repeats `MAX_SAME_FAILURE` runs in a row (default 3).
- The `/wf-pr` code read lists every agent plan change, resume and lock
  override as a checklist for you to sign off.
- CI checks for the escalation-triage agent, its reference and the new
  settings.

### Changed

- Work is never thrown away. Locked-test restores stash the edit first,
  restarts keep `wf-backup` branches, and merge conflicts and integration
  failures go to triage, which resumes the slice so its builder merges the
  development branch and resolves the clash under review.
- Unrecorded locked-test edits now go through triage.

## [2.1.0] - 2026-12-10

On `main`, but the `v2.1.0` tag has not been pushed yet.

### Added

- **Lock overrides.** When a later slice's acceptance criteria and a
  test locked by an earlier slice truly cannot both hold, the builder may make
  the smallest change to that test and record it as
  `<path>|<owning slice>|<why>` in `slices/<SLICE>.overrides` and the slice
  report. A slice's own locked tests never change. Set `LOCK_OVERRIDES=false`
  for the old strict behaviour.
- slice-reviewer and acceptance-verifier check every override. The
  orchestrator commits overrides on their own, and the scheduler logs them in
  `lock-overrides.txt` and `decisions.md` and re-locks the path.
- The final branch review assesses every override (real conflict, minimal
  change, owner still covered, whole suite green). An unjustified one is a
  blocker.
- A merge that fails on a same-wave slice's locked tests reruns that slice
  alone once, so its builder can see the lock and override it with a note.
- Automated Claude PR reviews in `.github/workflows/claude-code-review.yml`,
  separate from `ci.yml`. The job skips itself until a
  `CLAUDE_CODE_OAUTH_TOKEN` or `ANTHROPIC_API_KEY` secret is set.

### Changed

- The repo's own checks now run as steps in `.github/workflows/ci.yml`, in
  four parallel jobs (hooks and skills, copy installer, `/wf-update` offline,
  manifests and `claude plugin validate`).
- `tools/release.sh` only bumps versions; the PR's Actions run does the checks.

### Removed

- `tools/ci.sh` and the `make ci` target.

## [2.0.0] - 2026-12-09

### Changed (breaking)

- **Independent slices run in parallel by default.** `/wf-build`'s chat is now
  the scheduler. It picks waves of slices from the approved outline's Waves
  line (no unmet dependencies, no shared files or build files, high-risk slices
  alone) and launches one slice-orchestrator per slice in one message.
- Every slice gets its own branch `wf/<work-item>/<slice>` and git worktree,
  and commits there. The chat merges approved branches into the development
  branch in outline order with `--no-ff`, commits the merge only when build
  and tests pass on the merged tree, and escalates an integration failure.
- build-orchestrator is replaced by **slice-orchestrator** and
  **pr-orchestrator**, which keeps Cursor's main, L1, L2 nesting depth.
- Stop hook reads the slice from the `[slice-builder <slice>]` tag, runs the
  locked-test check and build/test in that slice's worktree from
  `slices/<slice>.env`, keeps per-slice logs and escalation markers, accepts
  `<slice>|<path>` lines in `locked-tests.txt`, and fails closed during a wave
  if it cannot tie a builder to its slice. Hook timeout is now 1800 s.

### Added

- Config keys: `PARALLEL_SLICES`, `MAX_PARALLEL_SLICES`,
  `MAX_CONCURRENT_AGENTS`, `PARALLEL_SHARED_FILES`, `PARALLEL_HIGH_RISK`,
  `WORKTREE_DIR`, `WORKTREE_SETUP_CMD`.
- Per-slice state files, with a single writer for `outline.md`, `active.env`
  and `locked-tests.txt`.
- Worktree-aware `/wf-escalate` and per-slice lock checks in `/wf-pr`.
- An integration review lens after each parallel wave.
- 14 new hook tests.

### Fixed

- Every approved slice in a wave is merged even if another slice escalates,
  and leftover approved slices merge before the next wave.
- `/wf-plan` resets replanned or escalated slices to todo, so `/wf-build` can
  resume.
- Worktrees close at the end of each wave (unapproved work kept as a wip
  commit on its branch), so merged test runs never see another slice's copy.
- Rerunning a slice removes its old worktree and stale `.locked` file.
- Hook checks merged locked tests against `BASE_SHA` when there is no
  `LOCK_SHA` yet, and `LOCK_SHA` resets per slice.
- Uses `.git/info/exclude` instead of `.gitignore` for kit files.

## [1.5.0] - 2026-12-08

### Added

- **Three-tier `/wf-build` with agent acceptance.** Your chat launches one
  build-orchestrator, which launches a slice-builder, slice-reviewer(s) and an
  acceptance-verifier per slice, commits approved slices and runs the branch
  review. You are asked only on escalation.
- Fixed-format slice and build reports.
- Settings: `BUILD_MODE` (`nested` or `inline`), `AUTO_APPROVE` (`true`,
  `low-risk` or `false`), `MAX_SLICES_PER_RUN`.
- Acceptance evidence in `acceptance-run.log` with a HEAD and time header, and
  a `Verified-by` trailer for agent checks.

### Changed

- The build and test gate moves to Cursor's `subagentStop` for the
  slice-builder, counting failing runs per slice across builders. At the cap a
  subagent is told to escalate rather than ask the user.
- Review fixes at the PR stage go through a slice-builder. The base branch is
  resolved by `/wf-build` (`BASE_BRANCH`, or ask once).

### Fixed

- `/wf-build` writes `BUILD_MODE=inline` when the key is missing, so repos set
  up before 1.5 keep working.
- Builder prompts carry a `[slice-builder]` tag, and the hook falls back to it
  when Cursor reports no or a generic `subagent_type`.

## [1.4.0] - 2026-12-08

### Added

- **`/wf-update`** checks the installed `kit/VERSION` against the latest `v*`
  tag, lists the files that would change, and on your yes backs up the old copy
  and installs the new one. It downloads with git, then plain HTTPS from
  GitHub, or takes a `.zip` or folder you downloaded yourself with `--from`.

## [1.3.0] - 2026-11-23

### Added

- Chats are named `<topic> · /wf-<stage>` when a stage starts. The topic is
  the feature branch, else the work-item folder, else a few words. Cursor uses
  `rename_chat` where it can; Claude Code uses `/rename`.
- Hand-offs that recommend a new chat propose its title with the stage.
- CI fails if a "start a new chat" hand-off has no proposed title.

### Fixed

- `/wf-<stage>` in a title is the running skill, not the phase, so
  `/wf-debug` and `/wf-escalate` get their own names.
- `/wf-start` names the chat after the branch is created.

## [1.2.0] - 2026-11-20

### Added

- **Claude Code support.** The same `plugin/` folder installs in Claude Code,
  with `.claude-plugin/plugin.json`, a marketplace file, Stop and SessionStart
  hooks, and a session-start script that adds the rule file's guardrails.
- `make release VERSION=X.Y.Z` sets the version in both manifests, the Cursor
  marketplace and `kit/VERSION`.
- An upgrade path from the older `.cursor/` copy-in layout that keeps settings.
- Repo CI (`make ci`) and a GitHub Actions workflow that runs it.

### Fixed

- The Cursor plugin stop hook was never found, because Cursor runs it from the
  workspace root. It now runs via `${CURSOR_PLUGIN_ROOT}`.
- The locked-test check runs before the stop-count cap, so a locked edit is
  still caught past the cap.
- Project discovery walks up from `CLAUDE_PROJECT_DIR`, every Cursor workspace
  root, then cwd, and stops at the outermost git repo.
- Cursor multi-root workspace paths split portably (macOS).

### Changed

- Local Cursor plugins must be copied, not symlinked, into
  `~/.cursor/plugins/local`.
- Agents disallow Write and Edit.

## [1.1.0] - 2026-11-20

First tagged release.

### Added

- The agentic workflow kit for Cursor: `/wf-*` skills, read-only subagents,
  the stop hook, templates, guide and slides.
- Packaged as a Cursor plugin under `plugin/`, importable as a team
  marketplace. Per-repo files live in `.workflow/config.env` and
  `.workflow/kit/`, set up by `/wf-start`.
- `tools/install-into-repo.sh` for copy installs without plugins.
- Research and review subagents scale with the size of the work (tiers XS to
  L by changed lines and files). A safety-hazard reviewer always runs when
  hazard IDs are in scope.
- Skills run and review the repo's own CI checks (optional `CI_CMD`, or read
  from the Makefile and CI config and cached in `.workflow/ci-checks.md`).
- Every skill ends by asking whether to continue to the next stage, and
  hand-offs say when to start a new chat.
- Guide, slides and a printable cheat sheet published as HTML, with sources in
  `docs/src/` and `tools/build_docs.py` to rebuild them.

[Unreleased]: https://github.com/robbietuk/gated-agent-workflow/compare/v4.0.0...HEAD
[4.0.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.8.0...v4.0.0
[3.8.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.7.0...v3.8.0
[3.7.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.6.0...v3.7.0
[3.6.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.5.0...v3.6.0
[3.5.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.4.0...v3.5.0
[3.4.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.3.0...v3.4.0
[3.3.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.2.2...v3.3.0
[3.2.2]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.2.1...v3.2.2
[3.2.1]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.2.0...v3.2.1
[3.2.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.1.0...v3.2.0
[3.1.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v3.0.0...v3.1.0
[3.0.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v2.4.0...v3.0.0
[2.4.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v2.3.0...v2.4.0
[2.3.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v2.2.0...v2.3.0
[2.2.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v2.1.0...v2.2.0
[2.1.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v1.5.0...v2.0.0
[1.5.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/robbietuk/gated-agent-workflow/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/robbietuk/gated-agent-workflow/releases/tag/v1.1.0
