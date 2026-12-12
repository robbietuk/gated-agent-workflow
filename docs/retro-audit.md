# How the self-correcting audit works (`/wf-retro`)

After every PR, the workflow looks back across all the work done in this repository, finds the problems
that keep coming back, and proposes a small number of fixes to the repo. You decide each one. Nothing
changes without your yes.

The audit never reads chats. Chats get long, get summarised and are gone in a new session. Instead, facts
are written down as they happen, into one file in the repo, and the audit reads only that file.

```mermaid
flowchart LR
  A["/wf-build<br/>each slice"] -->|gate failures, verdicts,<br/>briefs: automatic| H[(".workflow/<br/>failure-history.tsv")]
  A -->|"slice agent's own redos<br/>and friction (observe)"| H
  B["/wf-pr"] -->|"failing CI checks, what you<br/>send back (record)"| H
  B -->|"trends across the work<br/>item (observe PR)"| H
  H --> C["/wf-retro<br/>after you approve the PR"]
  C -->|"up to 3 proposals"| U{"You: yes / no / later"}
  U -->|yes| F["Fix on a wf/retro/&lt;date&gt; branch"]
  U -->|"every answer"| D[(".workflow/<br/>retro-decisions.tsv")]
  D --> C
```

## 1. The history file

`.workflow/failure-history.tsv` has one line per thing that went wrong, with a timestamp, the work item,
the slice, where it came from, a **key**, and an example line. The key is a stable name for the kind of
problem, so the same mistake counts as the same thing across work items:

| Key | Meaning |
|---|---|
| `lint:E722` | A Ruff rule failed (bare `except`) |
| `types:bad-assignment` | A Pyrefly or mypy type error |
| `build:-Wunused-variable` | A compiler warning |
| `test:tests/ui/test_screen.py::test_button` | A specific test failed |
| `guard:suppression` | An agent tried to switch a check off |
| `ci:windows-build` | A full-CI check failed at the PR stage |
| `review:missing-error-log` | Something you sent back at the code read |
| `plan:slice-too-big-for-ui` | An agent's own observation (see below) |

The file is committed, so the history builds up across features and is shared with the team. It is
union-merged (`.workflow/.gitattributes`), so two branches never conflict on it.

## 2. During `/wf-build`: each slice

**Recorded automatically by `wf.sh`** (the agent cannot skip or edit these, because the script running the
checks writes them):
- every red gate, with keys parsed from the tool output (Ruff, Pyrefly, mypy, ESLint, tsc, clang-tidy,
  gcc/clang, MSVC, dotnet, pytest, ctest, jest, ast-grep)
- an edit to a locked test, a retry limit being hit, a verifier FIX or STOP verdict (with a one-line
  reason), and an escalation brief to you

**Reported by the slice's build agent** (`wf.sh observe <slice> ...`), just before the slice is committed,
while the chat is still in its context: what cost a redo or real friction in this slice. Examples: a first
approach it threw away, a test that needed three tries because of timing, a tool that would not start, a
gap in the plan it had to guess around. At most 3; none is fine. It does not repeat failed checks, which
are already recorded.

## 3. During `/wf-pr`

**Recorded** (`wf.sh record`):
- each check in the full CI run that fails
- each thing you send back at your code read, written as a general kind of problem ("no logging on error
  paths"), not one line
- review comments people left on the GitHub PR, when the audit can reach GitHub

**Reported by the PR agent** (`wf.sh observe PR ...`): trends across the whole work item, which no single
slice agent could see. It reads the build report, the decision log, the parked notes, the work item's
lines in the history and its own chat, and reports patterns that showed up in two or more slices or
stages: one area taking most of the redos, the same plan gap twice, your code read catching what the
verifier missed. At most 3.

## 4. The audit: how it ranks

When you approve the PR, `/wf-pr` runs `/wf-retro` (turn this off with `RETRO_AFTER_PR=false`). Its
script, `retro.sh`, is read-only and prints:

- **Summary:** failures per area (lint, types, build, test, UI, CI, review, process).
- **Offenders:** measured failures whose key was hit in 2 or more work items (`RETRO_MIN_ITEMS`), or 3
  times in one, ranked by how many work items they hit. UI is recognised from paths (`ui/`, `qml`,
  `widgets/`, `.tsx`, ..., or your own `RETRO_UI_PATTERN`).
- **Observed:** the agents' own observations, listed apart. They are weaker evidence: they can back up
  an offender, but they never make one on their own.
- **This work item**, **earlier decisions**, and **ledger** rows (checkable review findings that are
  ready for a lint rule).

Each offender has a status: `open` (new), `REGRESSED` (you accepted a fix before and it failed again, so
the fix did not work), or `REOPENED` (you said no or later, and it has spread to more work items since).

## 5. The audit: how it comes up with the plan

For each big offender, the audit reads the code behind it, names the cause and labels that cause
**measured** (the logs show it), **inferred** (read from the code) or **guess**. Guess-only proposals are
dropped. It then picks the strongest fix that can hold it, in this repo only:

| What keeps happening | Proposed fix |
|---|---|
| The same mistake found by reading (verifier, you, reviewers) | A lint rule, banned API or import boundary (`/wf-rule`) |
| A full-CI check that fails but the fast gate never runs | Move a fast version into `LINT_CMD` / `TEST_CMD` |
| The same test failing in unrelated work | A bug work item to fix the test (never skip or quarantine it) |
| UI slices keep needing fix rounds | A `verify: run` check for UI slices, or a UI test helper |
| A tool that will not start, a wrong path | Fix the command in `.workflow/config.env` |
| Plan gaps, big slices, many escalations | A scoped line in `.workflow/lessons.md`, read by `/wf-plan` |

Deterministic checks come first and written lessons last. Each proposal shows the evidence, the cause, the
change, its effort, and its **success test**: the keys it should make disappear.

After a PR there are at most 3 proposals (up to 7 when you run `/wf-retro` by hand). Each run also proposes
pruning: delete lessons a check now enforces, merge overlapping ones, and move a fix that regressed to a
stronger layer instead of adding a second note.

## 6. You decide

You answer **yes**, **no** or **later** for each proposal, and can add anything you have noticed yourself
(it is recorded so the next audit counts it). Every answer goes into `.workflow/retro-decisions.tsv`:

- **yes:** the fix is made on a `wf/retro/<date>` branch, one commit each, with the checks run. You
  merge it. A rule goes through `/wf-rule`, which proves it on good and bad examples.
- **no / later:** the audit stays quiet about it until it spreads to more work items.
- An accepted fix that stops working comes back first, as `REGRESSED`.

The audit never loosens a check, skips a test, raises a limit, or changes anything outside this
repository. In medical-device repos, a new check is a change to the verification toolchain, and the audit
says so, so you can log it.

## Settings (`.workflow/config.env`)

| Setting | Default | Effect |
|---|---|---|
| `RETRO_AFTER_PR` | `true` | Run the audit at the end of `/wf-pr` |
| `RETRO_MIN_ITEMS` | `2` | Work items a key must hit to count as a repeat |
| `RETRO_UI_PATTERN` | built in | Regex that marks a test or check as UI |

## Files

| File | Written by | Commit it? |
|---|---|---|
| `.workflow/failure-history.tsv` | `wf.sh` (gate, `record`, `observe`) | Yes |
| `.workflow/retro-decisions.tsv` | `retro.sh --decide` | Yes |
| `.workflow/retro-log.md` | `/wf-retro` (what was shown and done) | Yes |
| `.workflow/lessons.md` | `/wf-retro` (accepted lessons, max 15) | Yes |
| `.workflow/.gitattributes` | `wf.sh`, `retro.sh` (union merge) | Yes |
