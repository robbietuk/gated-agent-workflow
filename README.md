# Agentic workflow for Grok Build

**[Open the docs site: guide, slides and cheat sheet](https://robbietuk.github.io/gated-agent-workflow/)**

Skills, subagents, a stop hook and templates that turn a manual research -> plan -> implement -> review
routine in [Grok Build](https://docs.grok.com/build) (formerly Cursor) into a gated, mostly agentic workflow for software features and bug
fixes. Built for regulated (medical-device) software, where traceability and human sign-off matter.

![Feature track: you approve at each gate; the agent builds between them](docs/media/image1.png)

- **Docs site:** [robbietuk.github.io/gated-agent-workflow](https://robbietuk.github.io/gated-agent-workflow/) - the guide, slides and cheat sheet as web pages (sources in [`docs/`](docs)).
- **Guide:** [docs/guide/index.html](docs/guide/index.html) (Markdown source: [docs/guide.md](docs/guide.md)) - tracks, walkthroughs, gates, limits, setup, FAQ.
- **Slides:** [docs/slides/index.html](docs/slides/index.html) - 18 slides with speaker notes; arrow keys to move.
- **Self-correcting audit:** [docs/retro-audit.md](docs/retro-audit.md) - how build and PR reporting feed `/wf-retro`, and how it ranks repeats and proposes fixes.
- **Cheat sheet:** [docs/cheatsheet.html](docs/cheatsheet.html) - one printable page with every command.
- **Kit:** one plugin in [`plugin/`](plugin) for both Grok Build and Claude Code: install it from this repo as a marketplace, as a local plugin, or copy it into a repo with [`tools/install-into-repo.sh`](tools/install-into-repo.sh). See [Install](#install).

> Status: the formats follow Grok Build's documentation (any Grok Build release, or Cursor 2.4+ from before the rename), and `wf.sh` and the stop hook have
> self-tests, but the kit has not yet been exercised end to end inside Grok Build.
> Try it on a small change first and open an issue with what you find.

---

## Start here

**What it is.** A set of skills, three subagents, a script and a stop hook for Grok Build (and
Claude Code) that turn feature and bug work into a gated flow. You stay in the loop while the work is
planned (spec, brainstorm, outline). Then the build runs on its own: your chat writes each slice
test-first, `wf.sh` gates it (build, tests, lint, locked tests, diff guard) and refuses to commit
anything not green, and one fresh read-only verifier checks each slice against its acceptance criteria.
You come back for any brief and for the final code read. Built for regulated (medical-device) work.

### How it works

**Stage to stage.** Yellow steps are yours to approve or decide; the agent does the purple ones. Any
stage that cannot finish comes back to you as a brief, and `/wf-escalate` carries out the option you pick.

```mermaid
flowchart TD
  start["/wf-start<br/>spec.md"] --> research["/wf-research<br/>research.md<br/>(optional)"]
  research --> brain["/wf-brainstorm<br/>design.md"]
  brain --> plan["/wf-plan<br/>outline.md"]
  start -. bug .-> debug["/wf-debug<br/>failing test + root cause"]
  start -. small change .-> plan
  debug --> build
  plan --> build["/wf-build<br/>one slice at a time"]
  build --> pr["/wf-pr<br/>final CI + PR description"]
  pr --> read(["Your code read"])
  read -- approved --> retro["/wf-retro<br/>self-correcting audit:<br/>up to 3 repo fixes"]
  retro --> decide(["You: yes / no / later"])
  decide -. "rules, checks, lessons<br/>for the next work item" .-> plan
  build -- "brief (a slice cannot finish)" --> esc["/wf-escalate<br/>you pick an option"]
  pr -- "you send it back" --> esc
  esc -- resume --> build
  esc -- replan --> plan
  esc -- rethink --> brain
  classDef you fill:#fff3cd,stroke:#b8860b,color:#000
  class start,brain,plan,debug,read,esc,decide you
```

**Learning from every PR.** Every red gate, verifier verdict, failing CI check and thing you send back is
written to `.workflow/failure-history.tsv` as it happens, and each agent adds what it noticed (`wf.sh
observe`). After you approve a PR, `/wf-retro` ranks what keeps coming back and proposes fixes to the repo:
a lint rule first, a written lesson last. Each rule is proven on real history, trialled, and re-checked at
every audit. How it works end to end: [docs/retro-audit.md](docs/retro-audit.md). Off switch:
`SELF_AUDIT=false`.

**Inside `/wf-build`, per slice.** Two loops run without you: the gate loop (implement until `wf.sh gate`
is green) and the verifier loop (1 fix round, resuming the same verifier). Each has a low cap on purpose,
and a cap ends in a brief to you, never "one more try". Nothing is committed unless the gate is green on the
exact files and the verifier said PASS.

```mermaid
flowchart TD
  s["wf.sh slice-start S"] --> t["Write the failing tests"]
  t --> lock{"wf.sh lock<br/>do the tests fail?"}
  lock -- "no, they already pass" --> t
  lock -- "yes: committed and locked" --> impl["Implement"]
  impl --> gate{"wf.sh gate<br/>build, tests, lint,<br/>verify: run, locked tests,<br/>diff guard"}
  gate -- "RED (the stop hook also re-runs it;<br/>wf.sh records what failed)" --> impl
  gate -- "3 red runs" --> brief["wf.sh brief<br/>work kept on wf-backup/...<br/>you choose an option"]
  gate -- GREEN --> ver{"One verifier subagent<br/>(fresh, read-only)"}
  ver -- "FIX: fix, re-gate,<br/>resume the same verifier (max 1)" --> impl
  ver -. "MINOR findings" .-> note["wf.sh note<br/>parked for your code read"]
  ver -- "STOP, or FIX cap" --> brief
  ver -- PASS --> obs["wf.sh observe<br/>the slice's own redos and friction<br/>(for /wf-retro, max 3)"]
  obs --> commit["wf.sh commit<br/>only if green on this exact tree"]
  commit --> more{"More slices?"}
  more -- yes --> s
  more -- "no (2+ slices: one branch verifier first)" --> pr(["/wf-pr"])
```

### Install (work PC: copy by hand, no marketplace)
1. Get the files: `git clone https://github.com/robbietuk/gated-agent-workflow`, or download the latest
   release as a .zip from GitHub in a browser and unzip it.
2. Either copy `plugin/` to `~/.cursor/plugins/local/gated-agent-workflow` and reload the window
   (one copy for every repo), or run `bash tools/install-into-repo.sh <your repo>` to copy the kit into
   that repo's `.cursor/` (works even where plugins are blocked).
3. Windows: install Git for Windows so `bash` is on the PATH the app uses (the hook and `wf.sh` are bash).
4. In your repo, type `/wf-start`. The first time, it creates `.workflow/config.env` and asks for
   `TEST_CMD` (required), `BUILD_CMD`, `LINT_CMD` (fast checks, e.g. `ruff check . && pyrefly check`) and
   `CI_CMD` (the slow full CI, run once at the end).

Other ways (team marketplace, Claude Code, Grok Build CLI): see [Install](#install).

### Update
Type `/wf-update`. It finds the newest release (a `vX.Y.Z` tag on `main`) through git, then HTTPS, and
installs it after showing what changes, keeping a backup. No GitHub access at work? Download the release
.zip in a browser and give `/wf-update` its path (`--from <zip>`). Then run `/wf-start` once in each repo to
refresh `.workflow/kit/`. Details: [Updating](#updating).

### Run it
| Step | You get | You approve? |
|---|---|---|
| `/wf-start` | The track (feature, bug, small change), `spec.md` or `bug-report.md`, and research questions | Yes: the spec |
| `/wf-research` (feature, optional) | `research.md`: facts about the code with `file:line`, from a researcher that sees only the questions | No |
| `/wf-brainstorm` | `design.md` (about 200 lines), after one question at a time and 2-3 approaches | Yes: the design |
| `/wf-plan` | `outline.md`: thin vertical slices, each with req IDs, acceptance criteria (`verify: test`, `run` or `manual`) and tests to write | Yes: the outline |
| `/wf-build` (start a new chat) | One commit per slice, each locked test-first, gated by `wf.sh` and passed by the verifier; `build-report.md` | Only if a slice stops with a brief |
| `/wf-pr` | Final CI once, `pr-description.md`: a 40-line briefing (why, scope, blast radius, evidence) with the traceability table folded below | Yes: your code read. It never merges |
| `/wf-retro` (runs at the end of `/wf-pr`) | Up to 3 proposed fixes for what keeps failing in this repo, with evidence (up to 7 when run by hand); skipped with `RETRO_AFTER_PR=false` or `SELF_AUDIT=false` | Yes: each one, yes / no / later |
| Closing summary (last step of `/wf-pr`) | `summary.md`: what was done, how, the checks, the retro, and what you need to do next | No: read it and act on its list |

Bugs: `/wf-start` -> `/wf-debug` (reproduce, lock a failing test, root cause; you approve) -> `/wf-build` ->
`/wf-pr`. Small change: `/wf-start` -> `/wf-plan` (one slice) -> `/wf-build` -> `/wf-pr`. When a slice
stops, answer its brief with an option number or in your own words; `/wf-escalate` carries it out.

Any time: `/wf-audit` lists which checks the repo gives agents and proposes `LINT_CMD` / `CI_CMD`;
`/wf-rule` turns a finding that keeps coming back into a lint rule, replayed on real failures and then trialled
as a candidate for 3 work items (promote, keep on trial, revise or drop); `/wf-update` installs a newer kit.

### How to use it in Grok Build
- **One work item, one writer.** Inside a work item, let the kit run its own
  loop: your chat writes, one read-only verifier subagent checks each slice. Don't fan slices out to
  parallel agents: it multiplies tokens (about 5x for 5 subagents) and parallel writers make conflicting
  choices.
- **Parallel work = separate work items.** Use the tool's own parallel agents (each in its own worktree,
  or a cloud agent) to run *different* work items at once, each running the kit in its own branch.
- **Best-of-N** (several models try the same task) is worth it only for a risky design choice; run it in
  `/wf-brainstorm` to compare approaches, not in the build.
- **Start a new chat for `/wf-build`,** and again after about three slices; everything is on disk in
  `.workflow/`, so nothing is lost.
- **Bugbot or another reviewer on the PR** is a good extra check where your organisation allows it.
- Cloud agents do not run subagent hooks; the commit gate in `wf.sh` still holds there.

---

## About the kit

A drop-in set of Grok Build skills, subagents, a stop hook and templates that turns a manual
research -> plan -> implement -> review routine into a gated, mostly agentic workflow. The rule is
**manual where you think, agentic where it builds**: you own the *what* (spec, design, outline, final code
read); the agent owns the *how* (research, implement, test, self-review); **tests decide when a slice is
done**. Every stage writes a short artifact into `.workflow/<date>-<slug>/`, every loop has an iteration
limit, and every limit ends in an explicit escalation back to you, which suits regulated work where
traceability matters.

```
             you                        agent                          you
  /wf-start ------> spec.md + questions.md
                         |
  /wf-research           +--> researcher (sees questions ONLY) --> research.md
                         |
  /wf-brainstorm    <---- one question at a time, 2-3 approaches ----> design.md   [you approve]
                         |
  /wf-plan          <---- vertical slices + req IDs + tests ---------> outline.md  [you approve]
                         |
  /wf-build   your chat builds the slices one at a time, in outline order, on one branch:
               slice-start -> write failing tests -> wf.sh lock -> implement until wf.sh gate is GREEN
               (build, tests, lint, locked tests, diff guard; the stop hook re-runs it as a backstop)
               -> ONE read-only verifier (fresh context) -> PASS: wf.sh commit | FIX: fix, re-check the
               same verifier (max 1) | STOP: wf.sh brief -> you pick an option
             2+ slices: wf.sh pr (traceability) + one branch verifier -> build-report.md
                         |
  /wf-pr            final CI once, pr-description.md, your code read  <-------------> [you approve]
                    then /wf-retro, then summary.md: what was done, how, and what you need to do
                         |
  /wf-escalate  <--- you answer a brief: resume, replan (/wf-plan) or rethink (/wf-brainstorm)
                     nothing is thrown away (wf-backup/... branch) -> decisions.md

  Bug track:   /wf-start -> /wf-debug (reproduce, lock regression test, root cause) [you approve] -> /wf-build -> /wf-pr
  Small change: /wf-start -> /wf-plan (one slice) [you approve] -> /wf-build -> /wf-pr
```

## What is in the kit

The kit is one plugin in [`plugin/`](plugin) that works in both Grok Build and Claude Code:

| Path in `plugin/` | What it is |
|---|---|
| `.cursor-plugin/plugin.json` | Plugin manifest (name, version, author) |
| `skills/wf-start` ... `wf-pr` | Eight workflow skills, invoked as `/wf-start`, `/wf-research`, `/wf-brainstorm`, `/wf-plan`, `/wf-build`, `/wf-debug`, `/wf-pr`, `/wf-escalate` |
| `skills/wf-rule` | `/wf-rule`: turns review findings that keep coming back into lint rules, banned APIs or import boundaries, with a fix-it message, proven by good and bad examples, replayed on real failures and trialled as a candidate before it counts. Ships proven example rules for Python and C++ (`skills/wf-rule/examples/`) and a how-to for writing your own check |
| `skills/wf-audit` | `/wf-audit`: checks which formatters, linters, type checkers, compiler warning settings, analyzers and import/ban rules each language in the repo has and enforces, recommends what to add for agents, and proposes `LINT_CMD` / `CI_CMD`. `scripts/audit.sh` is the read-only inventory, `test-audit.sh` its self-test |
| `skills/wf-retro` | `/wf-retro`: the self-correcting audit. Runs at the end of every `/wf-pr` (and by hand): ranks the failures that keep coming back in this repo (lint, types, tests, UI, final CI, code-read findings), proposes at most 3 repo-level fixes, and applies only the ones you accept. `scripts/retro.sh` is the read-only ranking, `test-retro.sh` its self-test |
| `skills/wf-update` | `/wf-update`: checks for a newer version of the kit and installs it in place (local plugins and copy installs) |
| `agents/` | Three subagents. Read-only: `verifier` (one per slice, and one for the branch) and `researcher`. Writing, optional: `slice-builder` (only with `BUILD_MODE=subagent`). In Claude Code read-only agents cannot write or edit files but can run Bash, so read-only there rests on their instructions |
| `skills/wf-build/scripts/wf.sh` | The deterministic half of the build: slice state, locking tests, the gate (build, tests, lint, locked tests, diff guard), verdicts, refusing a commit that is not green on the exact tree, briefs, traceability, the build report and the closing summary. `test-wf.sh` is its self-test |
| `.claude-plugin/plugin.json` | The same plugin's manifest for Claude Code |
| `hooks/stop-gate.sh` | Stop hook (Grok Build and Claude Code), a backstop: in build phase, while a slice is implementing, it runs `wf.sh gate` when the writer stops (your chat's `stop`, or `subagentStop` with `BUILD_MODE=subagent`) and sends the failure back |
| `hooks/cursor-hooks.json`, `hooks/hooks.json` | Hook registration for Grok Build and for Claude Code (`hooks.json` also adds the guardrails at session start) |
| `hooks/session-start.sh` | Claude Code only: adds the rule file's guardrails to each session |
| `hooks/diff-guard.sh` | Run by `wf.sh gate` and `wf.sh pr`: fails when a change adds a suppression, a skipped or focused test, a weakened CI step or a loosened lint config |
| `hooks/test-stop-gate.sh`, `hooks/test-diff-guard.sh` | Self-tests for the hook and the diff guard (temp git repo, all scenarios, JSON validation) |
| `rules/agentic-workflow.mdc` | Always-on guardrails (repo setup, locked tests, limits, hand-offs, escalate, no merge/push) |
| `skills/wf-start/kit/` | Per-repo files that `/wf-start` sets up in `.workflow/` on first use: `config.env`, `scaling.md`, `ci-procedure.md`, `templates/` |

The repo root also has `.cursor-plugin/marketplace.json` and `.claude-plugin/marketplace.json`, which let Grok Build
and Claude Code add this repository as a marketplace containing the plugin.

In each repo that uses it, the workflow keeps:

| Path | What it is |
|---|---|
| `.workflow/config.env` | Your build/test/CI commands, the iteration limits and the size thresholds |
| `.workflow/kit/scaling.md` | How many researchers to run and how deep the verifier reads, scaled to the size and risk of the work |
| `.workflow/kit/ci-procedure.md` | How the skills find and run the repo's own CI checks (`make ci`, `.github/workflows/`, ...) |
| `.workflow/kit/templates/` | `spec.md`, `bug-report.md`, `design.md`, `outline.md`, `decisions.md`, `pr-description.md`, `summary.md` (edit it to change the closing summary's format) |
| `.workflow/ci-checks.md` | The repo's CI checks, found on first use |
| `.workflow/tooling-audit.md` | The last `/wf-audit` report: checks per language, recommendations, proposed commands |
| `.workflow/findings-ledger.md` | Review findings a tool could have caught, counted across work items; `/wf-rule` turns repeats into rules |
| `.workflow/failure-history.tsv` | Every red gate, verifier FIX, brief, final-CI failure and code-read send-back, one stable key per line (`lint:E501`, `test:tests/ui/test_x.py::test_btn`, `ci:windows-build`), across work items. Written by `wf.sh`; read by `/wf-retro`. Agents' own observations (`wf.sh observe`) go here too, marked as weaker evidence. Commit it |
| `.workflow/retro-decisions.tsv`, `.workflow/retro-log.md` | Your yes / no / later on each `/wf-retro` proposal, so a rejected idea is not proposed again until it spreads, and an accepted fix that fails again is flagged |
| `.workflow/lessons.md` | Repo lessons you accepted from `/wf-retro` (at most 15 lines). `/wf-plan` reads it and `wf.sh slice-start` prints it |
| `.workflow/rules.tsv`, `.workflow/rules-log.md` | The adaptive rule ledger: each rule `/wf-rule` added, the key it fires as and the keys it targets, and whether it is still a candidate on trial (with its revision). Every `/wf-retro` re-checks each rule (used, working, costly) and asks you to promote, keep, revise or drop a candidate after its trial; removing one needs your explicit yes. Commit it |
| `.workflow/work-items.tsv` | One row per work item at the PR stage (head commit, tokens if you gave them), so `/wf-retro` measures per work item, clean ones included, and replays new rules against merged code. Commit it |
| `.workflow/gate-audit.md` | Dated results of the verifier's independent check of the gate itself (every `GATE_AUDIT_EVERY` work items) |
| `refs/wf/snap/...`, `refs/wf/head/...` (local git refs) | The failing code at each red gate and recorded finding, and each work item's head, kept so `retro.sh --replay` can test a new rule on them. Never pushed |
| `<work item>/allowed-suppressions.txt` | Suppressions you agreed to (`<path>\|<text>\|<decision>`), which the diff guard lets through |

## Requirements

- **Grok Build, or Cursor 2.4 or later.** Skills, custom subagents and the improved `stop` hook arrived in
  Cursor 2.4 (January 2026), before the rename to Grok Build. On an older Cursor the `/wf-*` skills and subagents will not appear.
- Hooks run only in a **trusted workspace**, and an enterprise admin can restrict hooks, skills or
  subagents. If `/wf` shows nothing or the hook never fires, check those settings first.
- `bash` and `git` on the PATH Grok Build uses (the stop hook is a bash script).
- Installing as a plugin needs Grok Build, or Cursor 2.5 or later. On Enterprise, an admin may
  need to allow team marketplaces or local plugins.

## Install

Pick one way (A-C for Grok Build, D for Claude Code, E for the Grok Build CLI). All give you the same skills.

### A. Team marketplace (recommended for a team)
1. In the Grok Build dashboard, go to **Plugins & MCPs**, under **Team marketplaces** click **New marketplace**, choose **Import from a repository** and
   paste `https://github.com/robbietuk/gated-agent-workflow` (or your fork, or an internal mirror).
2. In Grok Build, open **Customize**, find **gated-agent-workflow** and click **Install** (project or user scope).

### B. Local plugin (just you, no admin needed unless your organisation blocks local plugins)
1. Clone this repo, then copy its `plugin/` folder to `~/.cursor/plugins/local/gated-agent-workflow`:
   `mkdir -p ~/.cursor/plugins/local && cp -R plugin ~/.cursor/plugins/local/gated-agent-workflow`
   (Copy, do not symlink: Grok Build does not load a symlink that points outside that folder. After a
   `git pull`, copy it again.) To try an unmerged branch, check it out before copying.
2. Restart Grok Build or run **Developer: Reload Window**.

### C. Copy into a repo (no plugins at all)
`bash tools/install-into-repo.sh /path/to/your/repo` copies the skills, subagents, rule and hook into its
`.cursor/` and sets up `.workflow/`. Run it again to update; it never overwrites `.workflow/config.env` or an
existing `.cursor/hooks.json`.

### D. Claude Code
The same `plugin/` folder is also a Claude Code plugin (it passes `claude plugin validate`). In Claude Code:
```
/plugin marketplace add robbietuk/gated-agent-workflow
/plugin install gated-agent-workflow@gated-agent-workflow
```
Claude Code namespaces plugin skills, so `/wf-start` is typed as `/gated-agent-workflow:wf-start` (and so on
for every skill). Claude Code has no always-on rules, so a `SessionStart` hook adds the guardrails to every
session, along with how the kit's names map (`/wf-x`, the subagents, "new chat" = `/clear`). The stop hook
is the same script as in Grok Build. You can use the kit in both tools, but install it
only once per tool: in Grok Build, the plugin or a copy install, not both (two copies run two stop hooks).
The guardrails are added to every Claude Code session, including repos that do not use the workflow
(about 1,300 tokens).

### E. Grok Build CLI / TUI (untested)
The Grok Build engine reads Claude Code marketplaces and plugins, so the same files should load there:
```
grok plugin marketplace add robbietuk/gated-agent-workflow
grok plugin install gated-agent-workflow --trust
```
Its hooks need the plugin to be trusted. Run `grok inspect` to see the skills, agents and hooks it loaded.
The stop hook recognises the engine's JSON (`hookEventName`) and answers in the form it honours. Two
differences matter for the kit: subagents start in the background unless told otherwise (`/wf-build`
asks for the verifier in the foreground), and a fix round resumes the verifier with `resume_from`.
Not yet run end to end: report what you find on issue #1.

### Upgrading from the older `.cursor/` copy-in layout
Before installing the plugin, remove the old copy so its skills and stop hook do not run alongside it:
`.cursor/skills/wf-*`, this kit's `.cursor/agents/*.md`, `.cursor/rules/agentic-workflow.mdc`,
`.cursor/hooks/stop-gate.sh`, `.cursor/hooks/test-stop-gate.sh` and the stop entry in `.cursor/hooks.json`. Then run `/wf-start`: it moves your
settings from `.cursor/workflow.env` to `.workflow/config.env`. (`tools/install-into-repo.sh` does the same
move for copy installs.) Afterwards `.cursor/workflow.env`, `.cursor/workflow-scaling.md`,
`.cursor/ci-checks.md` and `.workflow/templates/` can be deleted.

### Then, in each repo
1. Type `/wf-start` (Claude Code: `/gated-agent-workflow:wf-start`). On first use it sets the repo up: it creates `.workflow/config.env` and `.workflow/kit/`
   and asks for your commands: `TEST_CMD` (required), `BUILD_CMD` (optional), `LINT_CMD` (fast static
   analysis, for example `ruff check . && ruff format --check . && pyrefly check`) and `CI_CMD` (the slow
   full CI, for example `make ci`, run once at the end). Examples: `BUILD_CMD="cmake --build build -j"` /
   `TEST_CMD="ctest --test-dir build --output-on-failure"`, or `TEST_CMD="dotnet test"`, or `TEST_CMD="pytest -q"`.
2. Commit `.workflow/config.env`, `.workflow/kit/` and `.workflow/ci-checks.md` so the team shares them.
   Decide whether work folders are committed (a traceability record) or ignored; either way ignore the local
   state:
   ```
   .workflow/active.env
   .workflow/*/slices/
   .workflow/*/runs/
   .workflow/*/build-log.tsv
   ```
3. Check the hook and the script on your machine: `bash plugin/hooks/test-stop-gate.sh` and
   `bash plugin/skills/wf-build/scripts/test-wf.sh` from this repo (or the same files under `.cursor/` after
   a copy install). All lines should say PASS.

**After a plugin update,** `/wf-start` notices the new version and offers to refresh `.workflow/kit/`. It
never overwrites `.workflow/config.env`; it lists any new settings and offers to add them. Run `/wf-start`
with no description to only refresh; with a description it refreshes first and then starts the work item.

### Updating
From 1.4.0 the kit updates itself. Type `/wf-update` in Grok Build: it compares the installed version with the
latest release, lists the files that would change, and on your yes backs up the installed copy and installs
the new one. It works for a local plugin (`~/.cursor/plugins/local/gated-agent-workflow`) and for a copy
install (`.cursor/` in a repo); marketplace and Claude Code installs are updated by their own tools, and it
says so.

- **How it downloads:** first with `git` (so your git proxy and credentials apply, and an internal mirror
  works: say "update from <url>" or set `WF_UPDATE_SOURCE`), then with a plain HTTPS download from GitHub.
- **No network to GitHub at all?** Download the release as a .zip in a browser (GitHub: **Code → Download
  ZIP**, or a release's source .zip), then run `/wf-update` and give it the path; it uses `--from <path>`.
- **Backups** go to `~/.cache/gated-agent-workflow/backups/<old version>-<time>/`, outside Grok Build's plugin
  folder so Grok Build never loads them. To roll back, copy one back, or run `/wf-update` and ask for a version
  (`--version 1.4.0 --force`).
- It never touches `.workflow/config.env` or work folders. After a local-plugin update, reload Grok Build and
  run `/wf-start` in each repo to refresh `.workflow/kit/`.
- Coming from 1.3.0 or older: copy the 1.4.0 `plugin/` folder by hand one last time (as in install B or C);
  from then on `/wf-update` does it.
- The script behind it runs on its own too: `bash ~/.cursor/plugins/local/gated-agent-workflow/skills/wf-update/scripts/wf-update.sh check`.

**Not yet verified live:** neither install has run in a real Grok Build or Claude Code session yet. Grok Build runs a
plugin's stop hook from the workspace root, so the hook is started as `bash "${CURSOR_PLUGIN_ROOT}/hooks/stop-gate.sh"`.
If it does not fire from a plugin install (`runs/gate-<slice>.log` in the work folder never updates when the
chat stops mid-slice), use install option C for now (tracked in issues #1 and #6). Either way `wf.sh commit`
refuses a slice that is not green.

**Windows:** the hook is a bash script. Grok Build must be able to run it with bash: install Git for Windows
(Git Bash) or use WSL, and make sure `bash` is on the PATH Grok Build sees. The skills and subagents work
without the hook, and `wf.sh` still enforces the locked tests and the gate at each commit.

**Before the first `/wf-build`,** make sure the existing test suite is green. In build phase the hook runs
the suite after every turn; a suite that is already red would burn the run budget.

## Quick start

### Feature
```
/wf-start        describe the feature; answer one question at a time; approve spec.md and questions.md
/wf-research     starts by itself once you approve questions.md; researcher sees only them -> research.md
/wf-brainstorm   pick one of 2-3 approaches; approve design.md (~200 lines)
/wf-plan         approve outline.md (vertical slices with req IDs and tests)
/wf-build        slice by slice on one branch: tests locked, implemented until the gate is green,
                 checked by one fresh verifier, committed by wf.sh; branch check -> build-report.md
                 (you are asked only when a slice stops with a brief)
/wf-pr           you do the final code read
```

### Bug
```
/wf-start        triage as bug; fill bug-report.md (observed, expected, steps, device/firmware, severity, IDs)
/wf-debug        reproduce, lock a failing regression test, root cause with evidence -> you approve fix approach
/wf-build        one slice: implement the fix until the gate is green; one verifier; commit
/wf-pr           final CI, PR description, your code read
```
If the root cause is a design flaw, `/wf-debug` sends you to `/wf-brainstorm` instead.

### Small change (about an hour, 1-3 files, no new behaviour worth designing)
```
/wf-start        triage as small; short spec.md
/wf-plan         one-slice outline -> approve
/wf-build        one slice: lock tests, implement until the gate is green, one verifier, commit
/wf-pr           final CI and your code read
```
A one-slice change uses exactly one subagent (the verifier) and no branch check.

### How `/wf-build` runs
One writer, one checker, one script. Your chat writes each slice (`BUILD_MODE=chat`, the default), so
nothing is handed over and re-read. `wf.sh` does everything that has a right answer, and one read-only
`verifier` that never saw the code being written is the independent check before each commit.

| Step | Who | What |
|---|---|---|
| `wf.sh slice-start <S>` | script | Clean tree check, base commit, prints the slice block and where the design constraints are |
| Write the failing tests, `wf.sh lock <S> <tests>` | chat, script | The script runs `TEST_CMD`, refuses tests that already pass, commits them and records the lock |
| Implement, `wf.sh gate <S>` until GREEN | chat, script | Build, tests, `LINT_CMD`, locked-test check, diff guard; logs the exact tree hash. The stop hook re-runs the gate when the chat stops and sends any failure back |
| `wf.sh evidence <S>` -> `verifier` | script, subagent | One fresh, read-only check against the acceptance criteria, the design and the lenses (safety, concurrency, error handling, compatibility, traceability). It skips style and lint: the gate proved those |
| `wf.sh verdict`, then `commit` | script | PASS: the commit goes through only if the gate is green on this exact tree and the PASS came after the last change. FIX: the chat fixes and the **same** verifier is resumed (max `MAX_VERIFY_ROUNDS`, 2). MINOR findings are parked with `wf.sh note`. STOP: a brief |

Slices run one at a time, in outline order, on one work item branch (`wf/<work-item>`); no worktrees and
no merges. With two or more slices, `wf.sh pr` writes the traceability matrix and one `verifier` with
`SCOPE=branch` looks for slices that clash. After about three slices the chat recommends a fresh chat
(`wf.sh state` picks up where it stopped).

**Why not parallel subagents inside a build?** Parallel agents multiply tokens (Grok Build: about
5x for 5 subagents; Anthropic measured about 15x for multi-agent runs), coding tasks parallelise poorly,
and parallel writers make conflicting choices. For parallel work, run **different work items** at once
with Grok Build's own worktree agents (one chat per work item, each on its own branch); inside one work
item, keep one writer. This shape also fits every host's nesting limit: the Grok Build engine allows
subagents only one level deep (a subagent cannot spawn another), and the kit never needs more.
`BUILD_MODE=subagent` moves the writing into one `slice-builder` subagent (gated
by `subagentStop`) if your chat gets too long.

### Moving between stages
Every `/wf-*` command ends by asking **"Continue with `/wf-<next>` now?"**. Say yes and it carries on in the
same chat; say no and run the next command later (or in a fresh chat). It never moves on without a yes.
The one exception is `/wf-start` on a feature or bug: approving `questions.md` is the yes, so it goes straight
on to `/wf-research` (or `/wf-debug`).
It also recommends where to run it: continue in the same chat through spec, research, brainstorm and plan,
then a **new chat** for `/wf-build` (and again after about three slices), and for `/wf-pr` if the chat is
long. Every
stage reads its inputs from `.workflow/`, so a new chat loses nothing and keeps the context small.

### When something goes wrong
Code problems are fixed in the loop; plan problems stop. When a slice cannot finish (the gate's red-run
cap, the verifier's fix-round cap, a STOP verdict, a locked test that looks wrong, a slice too large, or
any doubt about what you want), the chat runs `wf.sh brief <S> "<reason>"`. That keeps every change,
committed or not, on a `wf-backup/<work-item>/<S>-<n>` branch without touching your tree, sets
`PHASE=escalated` (the hook goes quiet) and writes the brief into `decisions.md`, shows it to you and stops.

A brief is written for someone coming back cold from other work. It always reads in this order:
1. **What we're doing**: one line with the work item, the slice and its goal, and the branch.
2. **What we've done**: each slice's state and commit, what is in place in this one, every attempt and why
   it did not work (or why it came to you without one).
3. **What we're stuck on**: the blocker in plain words, with the evidence quoted (the verifier's finding,
   the failing lines of the last gate run), not only a path.
4. **Why we're stuck**: why the agents cannot settle it, marked as opinion.
5. **What we need from you**: the decision as one statement and 3 options, one recommended.

`wf.sh` fills the context, progress, counts and evidence; the agent fills the rest, and `wf.sh unfilled
brief` refuses to let a `<...>` field through. The caps are low (3 red gate runs, 1 verifier fix round), so a
problem reaches you early rather than after many tries.

Reply with an option number, or in your own words. `/wf-escalate` carries it out: **resume** the slice (its work stays; a fresh
budget; your hint goes into the slice), **replan** (`/wf-plan`), **rethink** (`/wf-brainstorm`) or change
the spec. Any undo is a command you confirm first; nothing is thrown away. At your code read, `/wf-pr`
lists every plan change made since you approved the outline as a checklist to sign off.

### At the end: the closing summary
The very last thing `/wf-pr` does, after your approval and the retro audit, is `wf.sh summary`. It writes
`summary.md` in the work item from the template `.workflow/kit/templates/summary.md`: **what we did** (each
slice, its result and commit), **how we did it** (the approach, and every decision and escalation with how
it was answered), the **checks** (final gate, CI, traceability, manual checks), what the **retro** proposed
and what you said, and **what we need from you** (each action with its command or link, or "nothing").
Facts come from the files the workflow already keeps; change the template to change the format.

## Where artifacts live

```
.workflow/
  active.env                      # WORK_DIR, TRACK, PHASE, SLICE, DEV_BRANCH for the current work item
  config.env                      # your commands, limits and thresholds
  kit/                            # scaling.md, ci-procedure.md, templates/ (set up by /wf-start)
  ci-checks.md                    # the repo's CI checks, found on first use
  2026-11-20-alarm-limit-sync/    # one folder per work item: <YYYY-MM-DD>-<slug>
    spec.md | bug-report.md       # what, why, done (you + agent)
    questions.md                  # factual questions for the researcher
    research.md                   # facts with file:line refs, no opinions
    design.md                     # approved design (~200 lines)
    outline.md                    # slices, acceptance criteria (verify: test|manual), status
    decisions.md                  # dated decisions and briefs
    locked-tests.txt              # "<slice>|<test file>": must not change after the slice's lock commit
    slices/<S>.env                # wf.sh state per slice: base, lock, status, rounds, verdict, commit
    runs/gate-<S>.log             # last gate run, with the tree hash it proved
    notes.md                      # parked MINOR findings and checkable findings
    slice-<S>-report.md           # written by wf.sh commit
    traceability.md               # req/hazard ID -> slice -> tests -> commit (wf.sh pr)
    build-report.md               # counts from build-log.tsv (wf.sh report)
    pr-description.md             # PR body: short briefing + folded traceability (wf.sh pr-check)
    summary.md                    # closing summary: what was done, how, what you need to do (wf.sh summary)
```

`PHASE` is one of `start | research | brainstorm | plan | build | pr | escalated`. The stop hook only acts
when `PHASE=build`, which `/wf-build` sets when it starts (planning and debugging hand off with
`PHASE=plan`, so the hook never fires at the end of a planning or debugging turn).

## Limits

| Loop | Limit | On limit | Enforced by |
|---|---|---|---|
| Red gate runs per slice | 3 (`MAX_STOP_RUNS`) | `wf.sh gate` exits 4 (`CAP`): brief | `wf.sh` (`RED_RUNS` in `slices/<S>.env`); the hook goes quiet |
| Same failure in a row | 3 (`MAX_SAME_FAILURE`, 0 = off; matters only if you raise `MAX_STOP_RUNS`) | `CAP` before `MAX_STOP_RUNS`: brief | `wf.sh` |
| Verifier fix rounds | 1 per slice and 1 for the branch (`MAX_VERIFY_ROUNDS`) | `wf.sh verdict` exits 4: brief | `wf.sh` |
| Brainstorm, planning | none (you are in the loop) | more than 3 planning rounds: revisit the spec | you |

From the second red gate run on (a fix did not work; not for the diff guard), `wf.sh gate` also prints
`PREMISE`: before another fix, write down the one sentence that fix assumed, test it with a probe, and
record it with
`wf.sh note <S> premise "<premise> - <probe> - held|false"`. The brief shows it, and `/wf-retro` lists false
premises as rule candidates.

Never: keep going past a limit, or edit a locked test. The gate compares every locked test with the lock
commit of the slice that locked it, committed or not, and prints how to restore it (stash first).

## How it enforces things

- **The commit is the gate.** `wf.sh commit` refuses unless the verifier's PASS is recorded, the gate is
  green on the exact tree being committed (tree hash in the gate log), and nothing changed since the PASS.
  Each slice commit carries `Req-IDs:`, `Verified-by:` and `Gate: green on tree <hash>` trailers, and
  `wf.sh pr` warns about any slice commit without them. This does not depend on a hook firing.
- **Observable evidence.** An acceptance criterion is verified by a locked test, by a run of the real
  program (`verify: run \`<cmd>\``: a self-test flag, a CLI call, a headless UI script; every gate runs it
  and it must exit 0), or, only when neither can show it, by you at the code read (`verify: manual`).
  This follows Lauren Tan's "build the lever": done means the agent showed it working, not that it said so.
- **Locked tests.** `wf.sh lock` (from `/wf-build`, or `/wf-debug` for bugs) runs the new tests, refuses
  them if the suite passes, commits only them (`test(<slice>): lock failing tests`) and records them in
  `locked-tests.txt`. After that every gate fails on any change to them.
- **Stop hook (backstop).** In build phase, while a slice is implementing, the hook runs `wf.sh gate`
  when the writer stops: your chat's `stop` (`BUILD_MODE=chat`) or the slice-builder's `subagentStop`
  (`BUILD_MODE=subagent`); Claude Code's `Stop`. Green: silent. Red: it sends the failure back as a
  follow-up message. At the cap it tells the agent to brief, then goes quiet. The Grok Build engine
  (CLI/TUI) loads `.cursor/hooks.json` too and sends a different JSON shape; the hook detects it
  (`hookEventName`) and answers with `{"decision":"block"}`, which it honours. Some Grok Build versions do not fire
  `subagentStop` or do not deliver `followup_message` on Windows; the commit gate above still holds.
- **Diff guard.** After build, tests and lint pass, `wf.sh gate` runs `hooks/diff-guard.sh` on the lines
  the slice adds since its `BASE_SHA`. Adding an inline suppression (`NOLINT`, `noqa`, `type: ignore`,
  `#pragma warning disable`, `eslint-disable`, ...), a skipped or focused test (`pytest.mark.skip`,
  `GTEST_SKIP`, `DISABLED_`, `[Ignore]`, `it.only`, ...), a weakened CI step (`|| true`,
  `continue-on-error`, ...) or a loosened lint config fails the gate like a failing test: remove it and fix
  the cause. It costs no extra agent.
  Exceptions need you: record the decision in `decisions.md` and add `<path>|<text>|<decision>` to the work
  item's `allowed-suppressions.txt`. `wf.sh pr` runs the same guard over the whole branch. Turn it off with
  `DIFF_GUARD=false`; skip vendored code with `DIFF_GUARD_EXCLUDE`; add one project pattern with
  `DIFF_GUARD_EXTRA`.
- **Repeat findings become rules.** The verifier tags each finding a tool could have caught
  (`[checkable: <tool> - <rule>]`). `/wf-pr` counts them in `.workflow/findings-ledger.md`; once a pattern
  has come back `RULE_THRESHOLD` times (2), it suggests `/wf-rule`, which writes the lint rule with an
  error message that tells the next agent the fix, proves it on good and bad examples, and fixes the
  existing cases on its own branch. Each rule moves a class of mistake from the verifier and a fix round
  to the gate, which costs nothing.
- **Retro audit after each PR.** Every failure is recorded with a stable key in
  `.workflow/failure-history.tsv`: the gate does it on each red run (lint rule ids, compiler diagnostics,
  failing tests, diff-guard kinds), and `/wf-pr` adds each failing final-CI check and each thing you send
  back at the code read (`wf.sh record`). Nothing reads the chats: agents write what they noticed while it
  is in context (`wf.sh observe`), the slice writer its own redos and friction, `/wf-pr` the trends across
  the work item, and the audit weighs those as weaker evidence than measured failures. When you approve the PR, `/wf-pr` runs `/wf-retro`: it ranks the
  keys hit in `RETRO_MIN_ITEMS` (2) or more work items, or 3 times in one, reads the code behind the big ones, and proposes at
  most 3 fixes in this repo at the strongest layer (a `/wf-rule` rule, a fast check moved into
  `LINT_CMD`, a work item for a brittle test, a line in `.workflow/lessons.md`). You answer yes / no /
  later per item and can add what you have noticed yourself; nothing changes without a yes, and nothing
  is ever loosened. Turn the automatic run off with `RETRO_AFTER_PR=false`, or the whole audit with
  `SELF_AUDIT=false`. Full description: [docs/retro-audit.md](docs/retro-audit.md).
- **Rules that adapt, and proof they help.** A new rule is replayed against this repo's own history before
  it is kept (`retro.sh --replay`: it must flag the kept snapshots of the old failures, pass the merged
  code and pass look-alike decoys), then runs as a candidate on new code for a short trial. After the trial you choose: promote it to
  an error everywhere, keep it on trial, revise it (you say what it should catch, the agent rewrites it from
  your note and its false alarms, and it starts a fresh trial with its history kept) or drop it. Every retro then re-checks each rule in `.workflow/rules.tsv`: is it used, did its target mistakes
  stop, and does it trip agents so often it costs more than it saves. It proposes rewording, merging or a
  stronger layer to keep the set small and clear; removing a rule is a separate question that needs your
  explicit yes. It reports each decision's before/after per work item and tokens per work item
  (`wf.sh usage`), and every `GATE_AUDIT_EVERY` (10) work items the verifier checks the gate itself for
  holes. Lessons stay in the repo unless you set `LESSONS_EXPORT_DIR` to share proven ones.
- **A fresh verifier.** It starts with a clean context, is read-only, and gets an evidence packet from
  `wf.sh evidence`. Every finding needs a criterion or lens and a concrete failing input with `file:line`.
  For regulated work, consider giving it a different model family from the writer (set `model:` in
  `agents/verifier.md`): reviewers from the same family tend to miss the same things.

## Tuning

- **Limits:** change the numbers in `.workflow/config.env`. The hook enforces `MAX_STOP_RUNS` itself; Grok Build's
  `loop_limit` (20 in the plugin) is only a backstop, so keep `MAX_STOP_RUNS` below 20.
- **Slow suites:** point `TEST_CMD` at a fast subset (e.g. the module's tests) and let `/wf-pr` run the full
  suite. The hook has 1800 seconds (600 in a copy install) for the gate; if it is killed, the tools treat that
  as a pass, so keep the commands well under that or raise `timeout` in the hooks config. `wf.sh commit`
  still refuses without a green gate.
- **Models (cost):** every agent ships with `model: inherit`. Suggested: the `verifier` on a strong model
  from a different family than your chat if your plan allows it; the `researcher` on a mid-tier model.
  Grok Build takes `inherit` or a model ID your plan includes (for example `model: composer-2.5`); the kit
  cannot pick one for you because the IDs depend on your plan and admin settings. Check that it took
  effect: some Grok Build versions ignored `model:` on plugin agents.
- **Fast loop, full CI at the end:** during `/wf-build` only `BUILD_CMD`, `TEST_CMD` and `LINT_CMD` run,
  in the environment you already have (Python: call the venv's tools by absolute path). A green run is reused while the files are unchanged (`REUSE_GREEN_RUNS`, `# tree` line in the logs).
  The full CI runs once at the PR stage: locally (`FINAL_CI=local`) or on the remote (`FINAL_CI=remote`,
  and `PUSH_FOR_CI=true` lets the PR stage push the work item branch so it starts early).
- **CI checks:** set `CI_CMD` in `.workflow/config.env` if the repo has one local entry point (for example
  `CI_CMD="make ci"`). Otherwise the skills read the `Makefile`, `.github/workflows/` and other CI config,
  write what they find to `.workflow/ci-checks.md`, and put the fast ones in `LINT_CMD` and the rest in
  the final CI. The verifier also reads the pipeline: it flags changes that
  would fail a CI-only job, tests CI would not pick up, and weakened checks.
- **Research depth:** research scales by question count and code areas, up to `MAX_RESEARCHERS`
  (`.workflow/kit/scaling.md`). The tier of a slice (`TIER_*_LINES`) decides how closely the verifier
  reads; a tier L slice is a planning problem and is briefed for a split.
- **Self-correcting audit:** `SELF_AUDIT`, `RETRO_AFTER_PR`, `RETRO_MIN_ITEMS`, `RULE_TRIAL_ITEMS`,
  `GATE_AUDIT_EVERY`, `LESSONS_EXPORT_DIR`: see [docs/retro-audit.md](docs/retro-audit.md#settings).
- **Lenses:** edit `plugin/agents/verifier.md` to add or change lenses (e.g. cybersecurity, performance).
- **Templates:** edit `.workflow/kit/templates/` to match your SRS / hazard-analysis IDs and PR template.
- **Auto-invocation:** the skills allow model invocation with precise descriptions. To make a skill run
  only when typed, add `disable-model-invocation: true` to its frontmatter.

## Maintaining this repo

### Releasing
Installed copies only update when the version changes: Claude Code keeps its cached copy until the
version in `plugin.json` changes, and `/wf-start` refreshes a repo's `.workflow/kit/` when `kit/VERSION`
changes. `make release VERSION=1.2.0` sets the version in all four places; then commit, open a PR (GitHub Actions
runs the checks), merge and tag `v1.2.0`.

**Getting updates:** Grok Build team marketplaces re-index on push when Auto Refresh is on, and Grok Build picks
the update up on the next window focus. Claude Code users turn on auto-update for this marketplace in
`/plugin` → Marketplaces, or run `/plugin marketplace update gated-agent-workflow`. Local Grok Build plugins
and copy installs update with `/wf-update` (see [Updating](#updating)).

### Checks
The checks live in GitHub Actions ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) and run on every
pull request and push to `main`, or by hand from the Actions tab. Four jobs run in parallel: hooks and skills
(stop-hook, diff-guard, `wf.sh` and `audit.sh` self-tests, session-start output, skill and agent structure, no stale references), the copy installer (fresh install,
re-run, upgrade from the older `.cursor/` layout), `/wf-update` offline (local tag and `.zip`), and manifests
(release-notes extraction, valid JSON, matching versions, `claude plugin validate`). Each check is its own step, so a red step names
what broke.

### Releases
[`.github/workflows/release.yml`](.github/workflows/release.yml) runs when a `vX.Y.Z` tag is pushed and creates
the GitHub release for it. The notes are that version's section of [`CHANGELOG.md`](CHANGELOG.md) (from `main`,
else from the tag); without a section, GitHub generates them from the merged pull requests. A tag that already
has a release is skipped, never overwritten. Run it by hand from the Actions tab to create a release for every
existing tag that lacks one. So a release is: update `CHANGELOG.md` and the version strings, merge, then
`git tag vX.Y.Z <commit> && git push origin vX.Y.Z`.

### Automated reviews
[`.github/workflows/claude-code-review.yml`](.github/workflows/claude-code-review.yml) has Claude review
every non-draft pull request from a branch in this repo, using the official `code-review` plugin. It posts
inline comments on what it finds, or one summary comment when it finds nothing. It needs the
[Claude GitHub App](https://github.com/apps/claude) installed and one repository secret,
`CLAUDE_CODE_OAUTH_TOKEN` (from `claude setup-token`) or `ANTHROPIC_API_KEY`; without a secret the job
skips itself.

### Editing the docs
The docs site is plain HTML in [`docs/`](docs). The guide's source is [`docs/guide.md`](docs/guide.md); the slides'
sources are in [`docs/src/slides/`](docs/src/slides) (one HTML file per slide). After editing either, run
`python3 tools/build_docs.py` (needs `pandoc`) to regenerate `docs/guide/index.html` and `docs/slides/index.html`.
The cheat sheet ([`docs/cheatsheet.html`](docs/cheatsheet.html)) is edited directly; use its Print button to save a PDF.
The workflow diagram (`docs/media/image1.png`) is drawn from [`docs/src/media/flow.html`](docs/src/media/flow.html):
open it in a browser and screenshot the SVG at 1344x738.

## Credits

- Brainstorming, planning, build loop, TDD, debugging and review skills are adapted from
  [obra/superpowers](https://github.com/obra/superpowers) v7.0.2 (MIT, Copyright (c) 2025 Jesse Vincent).
  See `THIRD-PARTY-NOTICES.md` for the license and the file-by-file mapping.
- Research-plan-implement flow and short design/outline artifacts follow HumanLayer's RPI/CRISPY lessons.
- Hook, skill and subagent formats follow the Grok Build documentation (`hooks.json` v1, `stop` hook with
  `followup_message` and `loop_count`, skills in `.cursor/skills`, subagents in `.cursor/agents`).
