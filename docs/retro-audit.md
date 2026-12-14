# How the self-correcting audit works (`/wf-retro`)

After every PR, the workflow looks back across all the work done in this repository, finds the problems
that keep coming back, and proposes a few fixes to the repo. You decide each one; nothing changes without
your yes. The rules it adds are then checked at every later audit, so the set gets sharper over time
instead of only longer.

Turn the whole loop off with `SELF_AUDIT=false` in `.workflow/config.env` (see [Settings](#settings)).

The audit never reads chats. Chats get long, get summarised and are gone in a new session. Instead, facts
are written down as they happen, into files in the repo, and the audit reads only those.

It adds no agents in normal use: the reporting, ranking and replay are script calls, and `/wf-retro` and
`/wf-rule` run in the same chat as `/wf-pr`. The one exception is the gate check, once every
`GATE_AUDIT_EVERY` (10) work items, which launches one read-only verifier.

```mermaid
flowchart LR
  A["/wf-build, each slice"] -->|"gate failures, verdicts,<br/>briefs (automatic)"| H[(".workflow/<br/>failure-history.tsv")]
  A -->|"slice agent: own redos<br/>and friction (observe)"| H
  B["/wf-pr"] -->|"failing CI checks, what you<br/>send back (record)"| H
  B -->|"PR agent: trends across<br/>the work item (observe PR)"| H
  H --> C["/wf-retro<br/>after you approve the PR"]
  L[(".workflow/rules.tsv<br/>rule ledger")] --> C
  C -->|"up to 3 proposals"| U{"You: yes / no / later"}
  U -->|"yes: a rule"| R["/wf-rule: examples, replay,<br/>then a candidate on trial"]
  U -->|"yes: config, lesson"| F["wf/retro/&lt;date&gt; branch"]
  U -->|"yes: brittle test"| W["/wf-start brief<br/>in retro-log.md"]
  R --> L
  U -->|"every answer"| D[(".workflow/<br/>retro-decisions.tsv")]
  D --> C
```

## 1. The history file

`.workflow/failure-history.tsv` has one line per thing that went wrong: a timestamp, the work item, the
slice, where it came from, a **key**, an example line, and (for red gates) a pointer to the failing code.
The key is a stable name for the kind of problem, so the same mistake counts as the same thing across work
items:

| Key | Meaning |
|---|---|
| `lint:E722` | A Ruff rule failed (bare `except`) |
| `lint:TID251:time.sleep` | A banned API was used (Ruff `TID251`, keyed by the banned name) |
| `lint:no-swallowed-alarm-error` | An ast-grep rule failed |
| `types:bad-assignment` | A Pyrefly or mypy type error |
| `build:-Wunused-variable` | A compiler warning |
| `test:tests/ui/test_screen.py::test_button` | A specific test failed |
| `guard:suppression` | An agent tried to switch a check off |
| `ci:windows-build` | A full-CI check failed at the PR stage |
| `review:missing-error-log` | Something you sent back at the code read |
| `plan:slice-too-big-for-ui` | An agent's own observation (sections 2 and 3) |

`wf.sh keys <gate log>` prints the keys a log would give, to check the parsing for your tools. The file is
committed, so the history builds up across features and is shared with the team, and it is union-merged
(`.workflow/.gitattributes`), so two branches never conflict on it.

## 2. During `/wf-build`: each slice

**Recorded automatically by `wf.sh`.** The script that runs the checks writes these lines, so the agent
cannot skip or edit them:
- every red gate, with keys parsed from the tool output (Ruff, Pyrefly, mypy, ESLint, tsc, clang-tidy,
  gcc/clang, MSVC, dotnet, pytest, ctest, jest, ast-grep). The failing code is also kept as a local git
  ref under `refs/wf/snap/`, never pushed, so a new rule can later be replayed against it.
- an edit to a locked test, a retry limit being hit, a verifier FIX or STOP verdict (with a one-line
  reason), and an escalation brief to you.

**Reported by the slice's build agent** with `wf.sh observe <slice> <area> <key> "<text>"`, just before the
slice is committed, while the chat is still in its context. It reports what cost a redo or real friction
in this slice: a first approach it threw away, a test that needed three tries because of timing, a tool
that would not start, a gap in the plan it had to guess around. At most 3, and none is fine. It does not
repeat failed checks, which are already recorded.

## 3. During `/wf-pr`

**Recorded** with `wf.sh record`:
- each check in the full CI run that fails
- each thing you send back at the code read, written as a general kind of problem ("no logging on error
  paths"), not one line
- review comments people left on the GitHub PR (recorded by `/wf-retro` itself, step 1, when `gh` can
  reach GitHub)

**Reported by the PR agent** with `wf.sh observe PR ...`: trends across the whole work item, which no
single slice agent could see. It reads the build report, the decision log, the parked notes, this work
item's lines in the history and its own chat, and reports patterns that showed up in two or more slices or
stages: one area taking most of the redos, the same plan gap twice, your code read catching what the
verifier missed. At most 3.

**Tokens (optional).** `/wf-pr` asks once how many tokens the work item used. If you give a number,
`wf.sh usage <tokens>` stores it in `.workflow/work-items.tsv`, so the audit can tell whether its changes
cost or save tokens. `wf.sh pr` adds one row per work item there, clean ones too.

## 4. The audit: what it reads and ranks

When you approve the PR, `/wf-pr` runs `/wf-retro` (`RETRO_AFTER_PR=false` stops only this automatic run).
Its script, `retro.sh`, is read-only and prints:

| Section | What it shows |
|---|---|
| SUMMARY | Failures per area: lint, types, build, test, UI, CI, review, process. `process:` keys (briefs, limits hit, verifier verdicts) count only here; their causes show up as other keys |
| OFFENDERS | Measured failures whose key hit 2 or more work items (`RETRO_MIN_ITEMS`), or 3 times in one, most work items first. UI is recognised from paths (`ui/`, `qml`, `widgets/`, `.tsx`, ..., or `RETRO_UI_PATTERN`) |
| THIS WORK ITEM | What failed in the work item just finished |
| OBSERVED | The agents' own observations. They are weaker evidence: they can back up an offender, but never make one on their own |
| DECIDED | Your earlier answers that are still quiet, with how many work items have run since |
| RULES | Every rule in the ledger, re-checked (section 7) |
| MEASURE | For each decision, its keys per work item before and after; failure lines and tokens per work item |
| GATE CHECK | Whether the gate is due an independent check (section 8) |
| LEDGER | Checkable review findings ready for a lint rule |
| EXAMPLES | Shipped example rules (`wf-rule/examples/`) whose pattern fits an offender. The proposal starts from that example, narrowed to this repo, before writing a new rule |
| SHARED LESSONS | Only with `LESSONS_EXPORT_DIR`: lessons other repos exported that this one lacks (section 9) |
| BUGBOT | Only when the repo has `BUGBOT.md` files (section 9) |

Each offender has a status: `open` (new), `REGRESSED` (you accepted a fix and it failed again, so the fix
did not work), or `REOPENED` (you said no or later, and it has spread to more work items since).

## 5. The audit: how it comes up with the plan

For each big offender, the audit reads the code behind it, names the cause and labels it **measured** (the
logs show it), **inferred** (read from the code) or **guess**. It drops guess-only proposals. Then it picks
the strongest fix that can hold it, in this repo only. **Check first, words last:** it tries a
deterministic check (a linter setting, or an ast-grep or Semgrep rule) before a written lesson, and says
why when a check cannot do it.

| What keeps happening | Proposed fix |
|---|---|
| The same mistake found by reading (verifier, you, reviewers) | A lint rule, banned API or import boundary (`/wf-rule`) |
| A full-CI check fails, but the fast gate never runs it | Move a fast version into `LINT_CMD` / `TEST_CMD` |
| The same test fails in unrelated work | A bug work item to fix the test (never skip or quarantine it) |
| UI slices keep needing fix rounds | A `verify: run` check for UI slices, or a UI test helper |
| A tool will not start, or a path is wrong | Fix the command in `.workflow/config.env` |
| Plan gaps, big slices, many escalations | A scoped line in `.workflow/lessons.md`, read by `/wf-plan` |

Each proposal shows the evidence, the cause, the change, its effort and its **success test**: the keys it
should make disappear. After a PR there are at most 3 items in all (offenders, rule items and gate
findings together); run by hand, up to 7. If an EXAMPLES row fits, the proposal starts from that example.

## 6. You decide

Answer **yes**, **no** or **later** for each proposal, and add anything you have noticed yourself. What you
add is recorded, so the next audit counts it. Every answer goes into `.workflow/retro-decisions.tsv`:

- **yes:** config and lessons are changed on a `wf/retro/<date>` branch from your base branch, one commit
  each, with the checks run. You merge it. A rule goes through `/wf-rule` on the same branch (section 7).
  A brittle test is not fixed there: it becomes a `/wf-start` brief in `retro-log.md`, a bug work item you
  start.
- **no / later:** the audit stays quiet about it until it spreads to more work items.
- An accepted fix that stops working comes back first, as `REGRESSED`.

## 7. Rules: proven, trialled, re-checked

A new rule is not trusted because it looks right. `/wf-rule`:
1. **Proves it on examples:** at least one bad example it must flag and one good example it must pass.
2. **Replays it on real history** (`retro.sh --replay`): it runs the rule in a throwaway worktree at the
   kept snapshots of the failures it targets (it must flag at least 2), at recent work items' heads (it
   must pass), and on **decoys**, look-alike code it must leave alone. The result is KEEP, WEAK (narrow or
   sharpen it) or REFUSE (not committed).
3. **Adds it as a candidate** in `.workflow/rules.tsv`, with the key it fires as and the keys it should
   stop. For `RULE_TRIAL_ITEMS` (3) work items it runs on new or changed code only, or as a warning. If it
   flags good code, that is recorded as a false alarm.

Every audit then re-checks each rule in the RULES section:

| Verdict | Meaning | Proposal |
|---|---|---|
| WORKING | Its target mistakes dropped | Keep |
| NOT WORKING | Its targets still come back | A stronger layer or sharper rule, never a second rule |
| COSTLY | Agents trip on it in half the work items or more | Rewrite its message to name the fix, never weaken it |
| QUIET | It has not fired | Replay it: still catching its old failures means it is working |
| TOO EARLY | Under 2 work items since it was added | Nothing yet |
| CANDIDATE, trial n of m | A new rule still in its trial | Nothing yet |
| CANDIDATE, READY TO PROMOTE | Trial done, no false alarms | You choose: promote, keep on trial, revise or drop |
| CANDIDATE, FALSE ALARMS | It flagged good code in its trial | Revise it (recommended), keep on trial or drop; never promote |

After a trial the four choices are:

- **Promote:** make it an error on all code (`--rule-promote`). Refused until the trial is done with no
  false alarms.
- **Keep on trial:** nothing changes; the next audit asks again.
- **Revise:** the rule does not yet say what you meant. You say what it should catch; the agent reads
  the rule and its false alarms (`--rule-show`), drafts a new version, replays it with the false alarms as
  decoys, and on your yes records it with `--rule-revise`. The rule stays a candidate and goes back into
  a **fresh trial**: its counters and false alarms start again, its revision number goes up, and the old
  version, your note and the old false alarms stay in `rules-log.md` and the history. This is the only
  narrowing allowed, and only for a candidate; an active rule is sharpened, never sent back to a trial.
- **Drop:** removing a rule, asked on its own (below).

Rules that overlap are merged (`--rule-merge`; the merged rule covers both scopes) and long ones reworded
(`--rule-edit`). Each needs a yes.

**Removing a rule is hard on purpose.** A rule is never removed because it is inconvenient, costly or
quiet. The audit asks about that one rule on its own, never in the after-PR batch, and needs your explicit
yes. It records who approved it (`--rule-retire <id> --approved-by <name>`). The diff guard then shows the
removal at the code read, as it does for a rule row deleted or merged away, and for every deleted line of
`.workflow/lessons.md`. Deleting a lesson is asked the same way, on its own.

## 8. The gate checks itself

Every check trusts the gate, and gates miss their own holes. Every `GATE_AUDIT_EVERY` (10) work items
(the first time after the first 10), the
audit runs `retro.sh --gate` and launches one read-only verifier (`SCOPE=gate`). It looks for ways a broken
change could still pass: an exit code that can be hidden, a folder no test or lint covers, CI and gate
drifting apart, a stale suppression. Its findings only ever tighten the gate, and need a yes. Results go
in `.workflow/gate-audit.md`.

## 9. Beyond this repo (off by default)

With `LESSONS_EXPORT_DIR` set, a lesson that has worked across several work items can be exported to a
shared folder that other repos read, one at a time and with a yes. Otherwise lessons stay in the repo. If
the repo uses Cursor Bugbot, the audit checks its rules against the repo's lessons and rules for
contradictions.

The audit never loosens a check, skips a test or raises a limit, and changes nothing outside this
repository without a yes. In medical-device repos, a new check is a change to the verification toolchain;
the audit says so, so you can log it.

## Why it works this way: the research

The design follows published work on agents that learn rules, checked in December 2026. Coding tools with
memory (Grok Build memory, Cursor memories) save notes automatically, with no human gate and no test that a
note helps. The papers below show that a human gate and a test before a lesson is kept are what make it work.

| Source | What it found | Where it shows up here |
|---|---|---|
| [Self-Improving AI Coding Agents Through Accumulated Behavioral Rules](https://huggingface.co/papers/2607.13091) (arXiv 2607.13091) | Accepted review comments turned into repo rules: 0 recurrences across 9 error classes; human review was the largest source (39%). The rule file only grew | Code-read send-backs and GitHub review comments are recorded (sections 3 and 4); rules are re-checked and merged (section 7) |
| [Falsification-Gated Self-Evolution](https://arxiv.org/pdf/2611.14326) (arXiv 2611.14326) | Testing each lesson on target, falsification and regression cases before keeping it: harmful updates 3.6% with the tests, 10.6% without; broad lessons hurt more than narrow ones | `retro.sh --replay` with decoys and merged code; scoped one-line lessons (sections 5 and 7) |
| [Bounded, Human-Gated Recursive Self-Improvement](https://arxiv.org/pdf/2611.38501) (arXiv 2611.38501) | Only a human applies proposals: 0 of 123 ported rules recurred. Built-in gates missed all 10 gate defects an independent agent found | Yes / no / later per item (section 6); the gate check (section 8); opt-in sharing (section 9) |
| [All Code Is Slop](https://sozai.app/transcript/all-code-is-slop-lauren-tan-spacexsi/index.md), Lauren Tan | Every correction becomes a deterministic check whose message names the fix; block new cases first, clean up old ones after | Check first, words last (section 5); `--new-only` with a cleanup work item (section 7) |
| [Cursor Bugbot learned rules](https://forum.cursor.com/t/bugbots-learned-rules-disapeared/167484) | Rules learned per repo by the PR reviewer, with a trial before they apply | Candidate rules on trial (section 7); contradictions with Bugbot checked (section 9) |

## Settings

In `.workflow/config.env`:

| Setting | Default | Effect |
|---|---|---|
| `SELF_AUDIT` | `true` | **Master switch.** `false`: no history, snapshots or work-item rows are written; agents skip `observe`, `record` and `usage`; `/wf-pr` skips the trends report and `/wf-retro`; `/wf-rule` skips the ledger, replay and trial; `retro.sh` prints `OFF`. Checks, gates, reviews, lessons and rules are unchanged. Lower case `false`; Windows line endings are fine |
| `RETRO_AFTER_PR` | `true` | Run the audit at the end of `/wf-pr` (`false`: run `/wf-retro` by hand) |
| `RETRO_MIN_ITEMS` | `2` | Work items a key must hit to count as a repeat |
| `RETRO_UI_PATTERN` | built in | Regex that marks a test or check as UI |
| `RULE_TRIAL_ITEMS` | `3` | Work items a new rule runs as a candidate before it can be promoted |
| `GATE_AUDIT_EVERY` | `10` | Work items between independent gate checks |
| `LESSONS_EXPORT_DIR` | empty | Shared folder for exported lessons (empty: off) |

## Files

| File | Written by | Commit it? |
|---|---|---|
| `.workflow/failure-history.tsv` | `wf.sh` (gate, `record`, `observe`) | Yes |
| `.workflow/work-items.tsv` | `wf.sh pr`, `wf.sh usage` | Yes |
| `.workflow/retro-decisions.tsv` | `retro.sh --decide` | Yes |
| `.workflow/retro-log.md` | `/wf-retro` (what was shown and done) | Yes |
| `.workflow/lessons.md` | `/wf-retro` (accepted lessons, at most 15) | Yes |
| `.workflow/rules.tsv`, `.workflow/rules-log.md` | `retro.sh --rule-*`, `/wf-rule` | Yes |
| `.workflow/gate-audit.md` | `/wf-retro` (gate checks) | Yes |
| `.workflow/.gitattributes` | `wf.sh`, `retro.sh` (union merge for the `.tsv` files) | Yes |
| `refs/wf/snap/...`, `refs/wf/head/...` | `wf.sh` (failing code, work item heads) | No: local refs, never pushed. `retro.sh --prune-snaps --keep 20` trims them |
