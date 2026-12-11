# Agentic workflow for Cursor

**[Open the docs site: guide, slides and cheat sheet](https://robbietuk.github.io/gated-agent-workflow/)**

Skills, subagents, a stop hook and templates that turn a manual research -> plan -> implement -> review
routine in [Cursor](https://cursor.com) into a gated, mostly agentic workflow for software features and bug
fixes. Built for regulated (medical-device) software, where traceability and human sign-off matter.

![Feature track: you approve at each gate; the agent builds between them](docs/media/image1.png)

- **Docs site:** [robbietuk.github.io/gated-agent-workflow](https://robbietuk.github.io/gated-agent-workflow/) - the guide, slides and cheat sheet as web pages (sources in [`docs/`](docs)).
- **Guide:** [docs/guide/index.html](docs/guide/index.html) (Markdown source: [docs/guide.md](docs/guide.md)) - tracks, walkthroughs, gates, limits, setup, FAQ.
- **Slides:** [docs/slides/index.html](docs/slides/index.html) - 17 slides with speaker notes; arrow keys to move.
- **Cheat sheet:** [docs/cheatsheet.html](docs/cheatsheet.html) - one printable page with every command.
- **Kit:** one plugin in [`plugin/`](plugin) for both Cursor and Claude Code: install it from this repo as a marketplace, as a local plugin, or copy it into a repo with [`tools/install-into-repo.sh`](tools/install-into-repo.sh). See [Install](#install).

> Status: the formats follow Cursor's documentation (Cursor 2.4+), and the stop hook has a self-test
> (`bash plugin/hooks/test-stop-gate.sh`), but the kit has not yet been exercised end to end inside Cursor.
> Try it on a small change first and open an issue with what you find.

---

### Releasing
Installed copies only update when the version changes: Claude Code keeps its cached copy until the
version in `plugin.json` changes, and `/wf-start` refreshes a repo's `.workflow/kit/` when `kit/VERSION`
changes. `make release VERSION=1.2.0` sets the version in all four places; then commit, open a PR (GitHub Actions
runs the checks), merge and tag `v1.2.0`.

**Getting updates:** Cursor team marketplaces re-index on push when Auto Refresh is on, and Cursor picks
the update up on the next window focus. Claude Code users turn on auto-update for this marketplace in
`/plugin` → Marketplaces, or run `/plugin marketplace update gated-agent-workflow`. Local Cursor plugins
and copy installs update with `/wf-update` (see [Updating](#updating)).

### Checks
The checks live in GitHub Actions ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) and run on every
pull request and push to `main`, or by hand from the Actions tab. Four jobs run in parallel: hooks and skills
(stop-hook self-test, session-start output, skill and agent structure), the copy installer (fresh install,
re-run, upgrade from the older `.cursor/` layout), `/wf-update` offline (local tag and `.zip`), and manifests
(valid JSON, matching versions, `claude plugin validate`). Each check is its own step, so a red step names
what broke.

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

---

## About the kit

A drop-in set of Cursor skills, subagents, a stop hook and templates that turns a manual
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
  /wf-build   your chat schedules the slices in waves (independent slices in parallel), gives each
             slice its own branch + worktree and launches ONE slice-orchestrator per slice, which runs:
                 slice-builder: lock failing tests -> implement (subagentStop hook: build+test, max 5)
                 -> slice-reviewer (spec, then quality; max 3 rounds)
                 -> acceptance-verifier: APPROVE -> commit on the slice branch | FIX | ESCALATE
             your chat merges approved slice branches in outline order (merged tests must pass)
             on ESCALATE: escalation-triage decides RESUME (targeted fix, same branch) | REPLAN (minor plan
                          edit, goals kept) -> build carries on, or STOP -> one escalation brief to you
                         |
             then a pr-orchestrator: pr-description.md -> lens-reviewers (1 to 12) -> finding-verifier
                         -> fix IMPORTANT (max 2 rounds; NITs parked for you) -> build-report.md
                         |
  /wf-pr            your code read  <-----------------------------------------------> [you approve]
                         |
  /wf-escalate  <--- triage said STOP / you say no:
                     revert (you confirm) -> decisions.md -> back to /wf-brainstorm or /wf-plan

  Bug track:   /wf-start -> /wf-debug (reproduce, lock regression test, root cause) [you approve] -> /wf-build -> /wf-pr
  Small change: /wf-start -> /wf-plan (one slice) [you approve] -> /wf-build -> /wf-pr
```

## What is in the kit

The kit is one plugin in [`plugin/`](plugin) that works in both Cursor and Claude Code:

| Path in `plugin/` | What it is |
|---|---|
| `.cursor-plugin/plugin.json` | Plugin manifest (name, version, author) |
| `skills/wf-start` ... `wf-pr` | Eight workflow skills, invoked as `/wf-start`, `/wf-research`, `/wf-brainstorm`, `/wf-plan`, `/wf-build`, `/wf-debug`, `/wf-pr`, `/wf-escalate` |
| `skills/wf-rule` | `/wf-rule`: turns review findings that keep coming back into lint rules, banned APIs or import boundaries, with a fix-it message, proven by good and bad examples |
| `skills/wf-update` | `/wf-update`: checks for a newer version of the kit and installs it in place (local plugins and copy installs) |
| `agents/` | Subagents. Writing: `slice-orchestrator` and `pr-orchestrator` (tier 1 of `/wf-build`) and `slice-builder`. Read-only (in Claude Code they cannot write or edit files, but can run Bash, so read-only there rests on their instructions): `researcher`, `slice-reviewer`, `acceptance-verifier`, `escalation-triage`, `lens-reviewer`, `finding-verifier` |
| `.claude-plugin/plugin.json` | The same plugin's manifest for Claude Code |
| `hooks/stop-gate.sh` | Stop hook (Cursor and Claude Code): in build phase, guards locked tests and runs build + tests after every slice-builder run (Cursor `subagentStop`, nested mode) or every agent turn (inline mode) |
| `hooks/cursor-hooks.json`, `hooks/hooks.json` | Hook registration for Cursor and for Claude Code (`hooks.json` also adds the guardrails at session start) |
| `hooks/session-start.sh` | Claude Code only: adds the rule file's guardrails to each session |
| `hooks/diff-guard.sh` | Run by the stop hook and `/wf-pr`: fails when a change adds a suppression, a skipped or focused test, a weakened CI step or a loosened lint config |
| `hooks/test-stop-gate.sh`, `hooks/test-diff-guard.sh` | Self-tests for the hook and the diff guard (temp git repo, all scenarios, JSON validation) |
| `rules/agentic-workflow.mdc` | Always-on guardrails (repo setup, locked tests, limits, hand-offs, escalate, no merge/push) |
| `skills/wf-start/kit/` | Per-repo files that `/wf-start` sets up in `.workflow/` on first use: `config.env`, `scaling.md`, `ci-procedure.md`, `templates/` |

The repo root also has `.cursor-plugin/marketplace.json` and `.claude-plugin/marketplace.json`, which let Cursor
and Claude Code add this repository as a marketplace containing the plugin.

In each repo that uses it, the workflow keeps:

| Path | What it is |
|---|---|
| `.workflow/config.env` | Your build/test/CI commands, the iteration limits and the size thresholds |
| `.workflow/kit/scaling.md` | How many researchers and reviewers to run, scaled to the size and risk of the work |
| `.workflow/kit/ci-procedure.md` | How the skills find and run the repo's own CI checks (`make ci`, `.github/workflows/`, ...) |
| `.workflow/kit/templates/` | `spec.md`, `bug-report.md`, `design.md`, `outline.md`, `decisions.md`, `pr-description.md` |
| `.workflow/ci-checks.md` | The repo's CI checks, found on first use |
| `.workflow/findings-ledger.md` | Review findings a tool could have caught, counted across work items; `/wf-rule` turns repeats into rules |
| `<work item>/allowed-suppressions.txt` | Suppressions you agreed to (`<path>\|<text>\|<decision>`), which the diff guard lets through |

## Requirements

- **Cursor 2.4 or later.** Skills, custom subagents and the improved `stop` hook arrived in 2.4
  (January 2026). On an older version the `/wf-*` skills and subagents will not appear.
- Hooks run only in a **trusted workspace**, and an enterprise admin can restrict hooks, skills or
  subagents. If `/wf` shows nothing or the hook never fires, check those settings first.
- `bash` and `git` on the PATH Cursor uses (the stop hook is a bash script).
- Installing as a plugin needs a Cursor version with plugins (2.5 or later). On Enterprise, an admin may
  need to allow team marketplaces or local plugins.

## Install

Pick one of four ways (A-C for Cursor, D for Claude Code). All give you the same skills.

### A. Team marketplace (recommended for a team)
1. In the Cursor dashboard, go to **Plugins & MCPs**, click **Add Marketplace**, choose **Import from Repo** and
   paste `https://github.com/robbietuk/gated-agent-workflow` (or your fork, or an internal mirror).
2. In Cursor, open **Customize**, find **gated-agent-workflow** and click **Install** (project or user scope).

### B. Local plugin (just you, no admin needed unless your organisation blocks local plugins)
1. Clone this repo, then copy its `plugin/` folder to `~/.cursor/plugins/local/gated-agent-workflow`:
   `mkdir -p ~/.cursor/plugins/local && cp -R plugin ~/.cursor/plugins/local/gated-agent-workflow`
   (Copy, do not symlink: Cursor does not load a symlink that points outside that folder. After a
   `git pull`, copy it again.) To try an unmerged branch, check it out before copying.
2. Restart Cursor or run **Developer: Reload Window**.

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
is the same script as in Cursor. You can use the kit in both tools, but install it
only once per tool: in Cursor, the plugin or a copy install, not both (two copies run two stop hooks).
The guardrails are added to every Claude Code session, including repos that do not use the workflow
(about 1,300 tokens).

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
   .workflow/*/last-run.log
   .workflow/*/acceptance-run.log
   .workflow/*/.stop-runs*
   .workflow/*/.builder-escalated
   ```
3. Check the hook on your machine: `bash plugin/hooks/test-stop-gate.sh` from this repo (or
   `bash .cursor/hooks/test-stop-gate.sh` after a copy install). All lines should say PASS.

**After a plugin update,** `/wf-start` notices the new version and offers to refresh `.workflow/kit/`. It
never overwrites `.workflow/config.env`; it lists any new settings and offers to add them.

### Updating
From 1.4.0 the kit updates itself. Type `/wf-update` in Cursor: it compares the installed version with the
latest release, lists the files that would change, and on your yes backs up the installed copy and installs
the new one. It works for a local plugin (`~/.cursor/plugins/local/gated-agent-workflow`) and for a copy
install (`.cursor/` in a repo); marketplace and Claude Code installs are updated by their own tools, and it
says so.

- **How it downloads:** first with `git` (so your git proxy and credentials apply, and an internal mirror
  works: say "update from <url>" or set `WF_UPDATE_SOURCE`), then with a plain HTTPS download from GitHub.
- **No network to GitHub at all?** Download the release as a .zip in a browser (GitHub: **Code → Download
  ZIP**, or a release's source .zip), then run `/wf-update` and give it the path; it uses `--from <path>`.
- **Backups** go to `~/.cache/gated-agent-workflow/backups/<old version>-<time>/`, outside Cursor's plugin
  folder so Cursor never loads them. To roll back, copy one back, or run `/wf-update` and ask for a version
  (`--version 1.4.0 --force`).
- It never touches `.workflow/config.env` or work folders. After a local-plugin update, reload Cursor and
  run `/wf-start` in each repo to refresh `.workflow/kit/`.
- Coming from 1.3.0 or older: copy the 1.4.0 `plugin/` folder by hand one last time (as in install B or C);
  from then on `/wf-update` does it.
- The script behind it runs on its own too: `bash ~/.cursor/plugins/local/gated-agent-workflow/skills/wf-update/scripts/wf-update.sh check`.

**Not yet verified live:** neither install has run in a real Cursor or Claude Code session yet. Cursor runs a
plugin's stop hook from the workspace root, so the hook is started as `bash "${CURSOR_PLUGIN_ROOT}/hooks/stop-gate.sh"`.
If it does not fire from a plugin install (`last-run.log` in the work folder never updates during
`/wf-build`), use install option C for now (tracked in issues #1 and #6).

**Windows:** the hook is a bash script. Cursor must be able to run it with bash: install Git for Windows
(Git Bash) or use WSL, and make sure `bash` is on the PATH Cursor sees. The skills and subagents work
without the hook, but then nothing enforces the implement-loop limit or locked tests automatically.

**Before the first `/wf-build`,** make sure the existing test suite is green. In build phase the hook runs
the suite after every turn; a suite that is already red would burn the run budget.

## Quick start

### Feature
```
/wf-start        describe the feature; answer one question at a time; approve spec.md and questions.md
/wf-research     agent researches the code (researcher sees only questions.md) -> research.md
/wf-brainstorm   pick one of 2-3 approaches; approve design.md (~200 lines)
/wf-plan         approve outline.md (vertical slices with req IDs and tests)
/wf-build        one orchestrator subagent per slice (independent slices in parallel), each on its own
                 branch: tests locked, implemented, reviewed, approved by the acceptance verifier,
                 committed, merged in outline order; then the branch review -> build-report.md
                 (you are asked only if something escalates)
/wf-pr           you do the final code read
```

### Bug
```
/wf-start        triage as bug; fill bug-report.md (observed, expected, steps, device/firmware, severity, IDs)
/wf-debug        reproduce, lock a failing regression test, root cause with evidence -> you approve fix approach
/wf-build        one slice: implement the fix until the locked test passes; review; acceptance check; commit
/wf-pr           PR description + branch review; your code read
```
If the root cause is a design flaw, `/wf-debug` sends you to `/wf-brainstorm` instead.

### Small change (about an hour, 1-3 files, no new behaviour worth designing)
```
/wf-start        triage as small; short spec.md
/wf-plan         one-slice outline -> approve
/wf-build        quick lane: lock tests, implement (hook: tests + lint), ONE review that is also the
                 acceptance check and branch review, commit, merge, final CI
/wf-pr           your code read
```
The quick lane (`QUICK_LANE=auto`) runs 2 subagents (a builder and one `slice-reviewer MODE=quick`)
instead of the full lane's 6 or more, with no orchestrators and no worktree. It keeps the locked failing
tests, the stop hook, one independent check and your code read. It applies to a small-track or one-slice
work item with no hazard IDs and no high risk flag, and switches to the full lane if the diff is bigger
than tier S.

### How `/wf-build` runs
With `BUILD_MODE=nested` (the kit's default; Cursor IDE or CLI 2.5+) the build has three tiers, so your chat
stays clean and you only hear back when there is something to decide:

| Tier | Who | Does |
|---|---|---|
| 0 | Your chat (the scheduler) | Picks waves of independent slices, makes a branch and worktree per slice, launches one orchestrator per slice, merges approved slices in outline order, sends escalations to triage, shows `build-report.md`, runs `/wf-escalate` with you when triage stops |
| 1 | `slice-orchestrator` (one per slice of a wave of two or more, in parallel), then `pr-orchestrator` | One slice's loop in its worktree: launches workers, checks their evidence (reusing a green run of the same files), commits the approved slice on its branch. A wave of one is run by your chat directly. The PR orchestrator runs the branch review |
| 1 | `escalation-triage` (only on an escalation, read-only) | Decides RESUME (targeted fix), REPLAN (minor plan edit) or STOP, and writes the escalation brief for you |
| 2 | `slice-builder`, `slice-reviewer`, `acceptance-verifier`, `lens-reviewer`, `finding-verifier` | One job each, fresh context, cannot launch further subagents |

Fix rounds **resume** the builder (and the reviewer that raised the findings) by its agent ID instead of
starting a new one, so the fix does not re-read the slice from scratch.

Cursor allows subagents two levels below the main agent in the IDE and CLI, which is exactly this; that is
why the chat itself is the scheduler (a scheduler subagent above the slice orchestrators would need a
third level). Cursor cloud agents allow one level, so they use `BUILD_MODE=inline`: your chat runs one
slice at a time, each on its own branch, and launches the same builders, reviewers and acceptance verifier.

#### Parallel slices
`/wf-plan` writes a `Waves:` line into the outline (for example `S1 | S2, S3 | S4`) and you approve it with
the outline. Slices in one wave do not depend on each other, share no file in `Files likely touched` and
touch no file in `PARALLEL_SHARED_FILES`; high-risk and hazard-ID slices run alone unless
`PARALLEL_HIGH_RISK=true`. For each wave the chat:
1. creates `wf/<work-item>/<slice>` from the development branch for every slice, each in its own git
   worktree under `.wf-worktrees/` (git-ignored), and writes `.workflow/<item>/slices/<slice>.env`;
2. launches one `slice-orchestrator` per slice in a single message; each builds, reviews and verifies its
   slice in its worktree and commits it on its branch (reviewers share `MAX_CONCURRENT_AGENTS`);
3. merges each approved branch into the development branch in outline order with `git merge --no-ff
   --no-commit`, runs build + tests on the merged tree, and commits the merge only if they pass
   (`Integration-log:` trailer). A conflict or a red merged run escalates (`merge conflict`,
   `integration failure`); triage normally resumes the slice so its builder merges the development branch
   into the slice branch and resolves the clash there, keeping the work already done.
A slice that has to wait is a wave of one and takes the same path, so every slice appears in history as
one merge. `PARALLEL_SLICES=off` (for tests that cannot run twice at once) keeps one slice per wave.
`MAX_PARALLEL_SLICES` (2) caps a wave; `WORKTREE_SETUP_CMD` prepares a fresh worktree (e.g. configure and
build) before its builder starts.

**Not yet verified live in Cursor:** that two slice orchestrators launched together can each launch their
own subagents, that `subagentStop` fires for each builder with its `[slice-builder <slice>]` tag, and how
Cursor's limit of about 4 concurrent subagents applies across them. Parallel slices are on by default; the
safety net is that while a wave runs the hook fails closed (tells the builder to escalate) if it cannot
tie a builder to its slice and worktree, so a Cursor that does not pass the tag stops the build rather
than letting it through ungated. Watch the first parallel build with `AUTO_APPROVE=false`; if builders
escalate with "hook cannot identify slice", set `PARALLEL_SLICES=off` and report it. Claude Code subagents cannot launch subagents, so
there the chat builds each slice itself and the Stop hook gates its turns. `AUTO_APPROVE=true` (default)
lets the acceptance verifier approve slices; `low-risk` sends slices with a high risk flag or hazard IDs
to you at a show-me; `false` brings back a show-me for every slice. The hook caps failing build/test runs
per slice (`MAX_STOP_RUNS`), across every builder launched for that slice. Every slice
gets a fixed-format `slice-<id>-report.md`, and each run ends with a short `build-report.md`.

If the hook does not fire for a builder, its slice orchestrator still re-runs the tests itself after every
builder; if an orchestrator will not launch subagents, it escalates and you can switch to
`BUILD_MODE=inline`.

### Moving between stages
Every `/wf-*` command ends by asking **"Continue with `/wf-<next>` now?"**. Say yes and it carries on in the
same chat; say no and run the next command later (or in a fresh chat). It never moves on without a yes.
It also recommends where to run it: continue in the same chat through spec, research, brainstorm and plan,
and in nested mode through `/wf-build` and the code read too. In inline mode it recommends a **new chat**
for `/wf-build` and for `/wf-pr` (and for later slices once a chat gets long). Every
stage reads its inputs from `.workflow/`, so a new chat loses nothing and keeps the context small.

### When something goes wrong
Inside `/wf-build`, a slice or the PR stage that cannot finish (a limit hit, a plan issue, an acceptance
ESCALATE, merged slices failing together) first goes to a fresh, read-only `escalation-triage` subagent.
It reads the evidence and makes the call:
- **RESUME**: the plan is fine; the slice carries on from its own branch, keeping its work, with a fix
  round scoped to the smallest change that resolves the problem.
- **REPLAN**: a minor plan edit fixes it (reword a contradictory acceptance criterion, change the slice's
  tests-to-write, run it alone or later, split it in two, set its `Approach:`, add a follow-up slice for PR
  findings). Every goal, req ID, hazard mitigation and design constraint stays as you approved it. The
  slice then resumes on its branch. Only when triage finds the implementation itself poorly designed does
  the replan restart it from scratch (old branch kept as `wf-backup/...`), with an `Approach:` note saying
  what to do differently. The Was/Now text goes in `decisions.md` and the build report's "Resolved without
  you", so you can check it at your code read.
- **STOP**: anything bigger, missing information about what you want (triage only rewords a criterion
  when the spec or design settles it; two reasonable readings come to you as options), anything on hazards, a lock override that would touch a hazard test or drop
  coverage (or any locked-test conflict with `LOCK_OVERRIDES=false`), a problem that came back after a
  resume or replan, or `MAX_TRIAGE_ROUNDS` (2) used up. Your chat then shows one **escalation brief**: the question
  you must answer, what stopped, what happened, why the agents cannot fix it, and numbered options with
  one recommended. Reply with a number; nothing runs until you do.
`AUTO_TRIAGE=low-risk` limits triage to resuming high-risk or hazard slices; `off` sends every
escalation straight to you. Some triggers always come to you (a dirty tree, no subagents, a worktree or
hook setup failure, your own "no" at a show-me or code read). For a test locked by an earlier slice,
triage can resume the slice with guidance to override it the recorded way (#21's lock overrides) or to restore it and fix
the code, but never amends a merged slice.

**Nothing is thrown away**: a resume builds on the slice's branch, a restart keeps the old branch as
`wf-backup/...`, and restores stash the edit first. At your code read, `/wf-pr` lists every plan change,
resume and lock override an agent made without you as a checklist to sign off.

`/wf-escalate` (also usable at any time) then stops work, proposes how to undo the slice (you confirm any
git command), logs your decision in `decisions.md`, and routes to the option you picked: resume the slice,
`/wf-brainstorm` (rethink) or `/wf-plan` (replan).

## Where artifacts live

```
.workflow/
  active.env                      # WORK_DIR, TRACK, PHASE, SLICE, LOCK_SHA for the current work item
  config.env                      # your commands, limits and thresholds
  kit/                            # scaling.md, ci-procedure.md, templates/ (set up by /wf-start)
  ci-checks.md                    # the repo's CI checks, found on first use
  2026-11-20-alarm-limit-sync/    # one folder per work item: <YYYY-MM-DD>-<slug>
    spec.md | bug-report.md       # what, why, done (you + agent)
    questions.md                  # factual questions for the researcher
    research.md                   # facts with file:line refs, no opinions
    design.md                     # approved design (~200 lines)
    outline.md                    # slices, acceptance criteria, status, review-round counters
    decisions.md                  # dated decisions and escalations
    locked-tests.txt              # test files that must not change after their lock commit
    last-run.log                  # last stop-hook build+test output
    pr-description.md             # PR body
```

`PHASE` is one of `start | research | brainstorm | plan | build | pr | escalated`. The stop hook only acts
when `PHASE=build`, which `/wf-build` sets when it starts (planning and debugging hand off with
`PHASE=plan`, so the hook never fires at the end of a planning or debugging turn).

## Limits

| Loop | Limit | On limit | Enforced by |
|---|---|---|---|
| Implement (stop hook build+test runs) | 5 runs (`MAX_STOP_RUNS`) | escalate "stop-hook cap" (triage first) | hook (`loop_count`) |
| Slice review / acceptance -> fix | 3 rounds (`MAX_REVIEW_ROUNDS`) | escalate (triage first) | slice orchestrator (counter in `slices/<slice>.env`, synced to outline.md) |
| Slices per `/wf-build` run | 6 (`MAX_SLICES_PER_RUN`) | pauses at a wave boundary; `/wf-build` again resumes | your chat |
| Slices per wave | 2 (`MAX_PARALLEL_SLICES`) | the rest wait for a later wave | your chat |
| PR fix -> re-run | 2 rounds (`MAX_PR_FIX_ROUNDS`) | escalate (triage first) | wf-pr skill |
| Same failure in a row (stop hook) | 3 runs (`MAX_SAME_FAILURE`, 0 = off) | escalate "same failure" (triage first), before `MAX_STOP_RUNS` | hook (`.stop-runs-<slice>.same`) |
| Escalation triage (RESUME or REPLAN) | 2 per slice, 2 for the PR stage (`MAX_TRIAGE_ROUNDS`) | STOP: the escalation brief comes to you | your chat (`Triage <n>:` notes in outline.md) |
| Brainstorm, planning | none (you are in the loop) | more than 3 planning rounds: revisit the spec | you |

Never: keep going past a limit, or edit/loosen a locked test without a recorded override. The hook detects
locked-test edits (committed or not) against `LOCK_SHA` and tells the agent to restore them.

## How it enforces things

- **Locked tests.** `/wf-build` (or `/wf-debug` for bugs) writes the slice's tests first, runs them, confirms
  they fail for the right reason, commits `test(<slice>): lock failing tests`, records `LOCK_SHA` in
  `active.env` and the files in `locked-tests.txt`. After that the hook rejects any change to those files.
- **Lock overrides (on a hard conflict, with a note).** Agents should leave earlier slices' locked tests
  alone and fix production code. When a later slice's acceptance criteria and an earlier slice's locked
  test truly cannot both hold, the builder may override that test: the smallest change, never a delete or
  skip, recorded as `<path>|<owning slice>|<why>` in `slices/<slice>.overrides` and in the slice report.
  The hook lets only recorded overrides through; a slice's own locked tests never change. The slice
  reviewer and acceptance verifier check each override, the override is committed on its own
  (`test(<slice>): override locked tests of ...`), the scheduler logs it in `lock-overrides.txt` and
  `decisions.md`, and the final branch review assesses every override across the merged branch (owning
  slice still covered, whole suite green; an unjustified one is a BLOCKER). Set `LOCK_OVERRIDES=false` in
  `.workflow/config.env` for no exceptions.
- **Stop hook.** After each slice-builder run (nested mode, Cursor's `subagentStop`) or each agent turn (inline mode) in build phase: locked-test check, then `BUILD_CMD` and `TEST_CMD`.
  Pass: silent. Fail: auto-submits "Build/tests failing (run N of 5). Fix the code, not the tests." with the
  last 40 lines of output. On the 5th failing run: "stop changing code; run /wf-escalate". Cursor's own
  `loop_limit: 20` is only a backstop above that. `loop_count` counts the hook's own follow-ups in an agent run;
  if you step in with a message, counting may start over, so treat the cap as "how long the agent may churn
  on its own" and keep an eye on the slice counters in `outline.md`.
- **Diff guard.** After build, tests and lint pass, the stop hook runs `hooks/diff-guard.sh` on the lines
  the slice adds since its `BASE_SHA`. Adding an inline suppression (`NOLINT`, `noqa`, `type: ignore`,
  `#pragma warning disable`, `eslint-disable`, ...), a skipped or focused test (`pytest.mark.skip`,
  `GTEST_SKIP`, `DISABLED_`, `[Ignore]`, `it.only`, ...), a weakened CI step (`|| true`,
  `continue-on-error`, ...) or a loosened lint config fails the run like a failing test, and the builder
  is told to remove it and fix the cause. It costs no extra agent: the same builder gets the message.
  Exceptions need you: record the decision in `decisions.md` and add `<path>|<text>|<decision>` to the work
  item's `allowed-suppressions.txt`. `/wf-pr` runs the same guard over the whole branch. Turn it off with
  `DIFF_GUARD=false`; skip vendored code with `DIFF_GUARD_EXCLUDE`; add one project pattern with
  `DIFF_GUARD_EXTRA`.
- **Repeat findings become rules.** Reviewers tag each finding a tool could have caught
  (`[checkable: <tool> - <rule>]`). `/wf-pr` counts them in `.workflow/findings-ledger.md`; once a pattern
  has come back `RULE_THRESHOLD` times (2), it suggests `/wf-rule`, which writes the lint rule with an
  error message that tells the next agent the fix, proves it on good and bad examples, and fixes the
  existing cases on its own branch. Each rule moves a class of mistake from a reviewer and a fix round to
  the stop hook, which costs nothing.
- **Fresh reviewers.** Subagents start with a clean context and are read-only; the skills pass them
  everything they need explicitly.
- **Agent approval, recorded.** A slice is committed only on the acceptance verifier's APPROVE (or yours with
  `AUTO_APPROVE=false`). The verdict goes in the slice report, the slice block of `outline.md` and an
  `Verified-by: acceptance-verifier` trailer on the commit (a human approval adds `Approved-by:`). For
  regulated work, consider `AUTO_APPROVE=low-risk` and a different model for the verifier (set `model:`
  in `agents/acceptance-verifier.md`).

## Tuning

- **Limits:** change the numbers in `.workflow/config.env`. The hook enforces `MAX_STOP_RUNS` itself; Cursor's
  `loop_limit` (20 in the plugin) is only a backstop, so keep `MAX_STOP_RUNS` below 20.
- **Slow suites:** point `TEST_CMD` at a fast subset (e.g. the module's tests) and let `/wf-pr` run the full
  suite. The hook has 600 seconds for build plus tests; if it is killed, both tools treat that as a pass, so keep
  the commands well under that or raise `timeout` in the hooks config.
- **Models (cost):** every agent ships with `model: inherit`, so it runs on your chat's model. The
  cheapest change is to give the agents that only coordinate or check evidence a cheaper model in their
  frontmatter, and keep the strong one for building and the branch review:
  | Agent | Suggested |
  |---|---|
  | `slice-orchestrator`, `pr-orchestrator` (coordinate only) | a fast, cheap model |
  | `acceptance-verifier`, `finding-verifier`, `researcher` | a mid-tier model |
  | `slice-builder`, `slice-reviewer`, `lens-reviewer`, `escalation-triage` | your strong model (or `inherit`) |

  Cursor takes `inherit` or a model ID your plan includes (for example `model: composer-2.5`); the kit
  cannot pick one for you because the IDs depend on your plan and admin settings. Check that it took
  effect: some Cursor versions ignored `model:` on plugin agents.
- **Fast loop, full CI at the end:** during `/wf-build` only `BUILD_CMD`, `TEST_CMD` and `LINT_CMD` run,
  in the environment you already have (Python: call the venv's tools by absolute path so worktrees reuse
  it). A green run is reused while the files are unchanged (`REUSE_GREEN_RUNS`, `# tree` line in the logs).
  The full CI runs once at the PR stage: locally (`FINAL_CI=local`) or on the remote (`FINAL_CI=remote`,
  and `PUSH_FOR_CI=true` lets the PR stage push the development branch so it starts early).
- **CI checks:** set `CI_CMD` in `.workflow/config.env` if the repo has one local entry point (for example
  `CI_CMD="make ci"`). Otherwise the skills read the `Makefile`, `.github/workflows/` and other CI config,
  write what they find to `.workflow/ci-checks.md`, and put the fast ones in `LINT_CMD` and the rest in
  the final CI. Reviewers also read the pipeline: they flag changes that
  would fail a CI-only job, tests CI would not pick up, and weakened checks.
- **NITs:** `NIT_POLICY=park` (default) lists branch-review NITs for your code read instead of spending a
  builder and a re-review on each; `fix` restores the old behaviour.
- **Review and research depth:** the number of subagents scales with the work. A diff is sized into tiers
  XS / S / M / L by changed lines and files (`TIER_XS_LINES`, `TIER_S_LINES`, `TIER_M_LINES` in
  `.workflow/config.env`), high risk moves it up a tier, and `.workflow/kit/scaling.md` maps each tier to
  a plan: one light reviewer for a few lines, up to `MAX_REVIEW_AGENTS` reviewers split by lens and file
  group for a large branch. Research scales by question count and code areas, up to `MAX_RESEARCHERS`.
- **Lenses:** edit `plugin/agents/lens-reviewer.md` and `plugin/skills/wf-pr/references/branch-review.md` to add or
  change lenses (e.g. cybersecurity, performance).
- **Templates:** edit `.workflow/kit/templates/` to match your SRS / hazard-analysis IDs and PR template.
- **Auto-invocation:** the skills allow model invocation with precise descriptions. To make a skill run
  only when typed, add `disable-model-invocation: true` to its frontmatter.

## Credits

- Brainstorming, planning, build loop, TDD, debugging and review skills are adapted from
  [obra/superpowers](https://github.com/obra/superpowers) v7.0.2 (MIT, Copyright (c) 2025 Jesse Vincent).
  See `THIRD-PARTY-NOTICES.md` for the license and the file-by-file mapping.
- Research-plan-implement flow and short design/outline artifacts follow HumanLayer's RPI/CRISPY lessons.
- Hook, skill and subagent formats follow the Cursor documentation (`hooks.json` v1, `stop` hook with
  `followup_message` and `loop_count`, skills in `.cursor/skills`, subagents in `.cursor/agents`).
