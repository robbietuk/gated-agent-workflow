---
name: wf-audit
description: Audit the repository this runs in for deterministic checks that help agents - formatters, linters, type checkers, compiler warning settings, analyzers, import boundaries and banned-API lists - for every language present (C, C++, C#, Python, TypeScript, QML, shell, CI YAML, ...). Use when the user runs /wf-audit, sets up the workflow in a new repo, adds a language, or asks which static analysis a repo is missing. Reports what is enforced, configured but not enforced, or missing, recommends tools and config ranked by value to agents, proposes a fast LINT_CMD and a slow CI_CMD, and writes .workflow/tooling-audit.md. Read-only unless the user approves changes, which go on their own branch. Never loosens a check.
---

# wf-audit: which checks does this repo give its agents?

An agent is only as reliable as the feedback it gets. Types, compilers, linters and tests answer in
seconds, the same way every time, with a message that points at the line. An LLM reviewer answers in
minutes, differently each time, and each catch costs a fix round. So every mistake a tool can catch should
be caught by a tool (Lauren Tan's "inverse pyramid": design, then static analysis, then runtime checks, then
prose rules, then human review). The gate (`wf.sh gate`) and `/wf-rule` rely on that, but only work as well
as the tools the repo already has. This skill finds out what those are and what is missing.

This skill is run by this chat, alone: no subagents. It is not a work-item stage: it leaves
`.workflow/active.env` alone and does not run during `PHASE=build` (finish or pause the build first, since
new checks change what the gate accepts).
**Chat titles:** name this chat `tooling · /wf-audit` (rule: **Chat titles**).

## 1. Inventory (scripted)
Run `bash <this skill's folder>/scripts/audit.sh` from the repo (in a copy install:
`.cursor/skills/wf-audit/scripts/audit.sh`). It is read-only and never runs the tools. It prints:
- **LANGUAGES**: tracked files per language, vendored folders (`third_party/`, `vendor/`, ...) left out.
- **WHERE CHECKS RUN**: `LINT_CMD` / `BUILD_CMD` / `TEST_CMD` / `CI_CMD` from `.workflow/config.env`, the CI
  files, pre-commit (and whether CI runs it) and local runners (Makefile, `package.json`, `tox.ini`, ...).
- **CHECKS**: one row per tool: `enforced` (runs in the gate or CI; for build settings, present in the build
  files), `not-enforced` (configured, or run only locally or in pre-commit), `missing`; where it runs;
  whether its binary is on `PATH` or in a venv; the file that proves it.
- **AREAS**: the best status per language and area (format, lint, types, compiler, boundaries, bans).
- **SUPPRESSIONS** and **PROSE RULES**: counts of inline suppressions, and rule files (`AGENTS.md`,
  `.cursor/rules/`, ...) with their length.

Trust the script for what exists; do not search the repo again for the same things. Then read:
`references/checklist.md` (the areas and tools to compare against), `.workflow/config.env`,
`.workflow/ci-checks.md` and `.workflow/findings-ledger.md` if they exist, and the last
`.workflow/tooling-audit.md` if there is one (to report what changed since).

## 2. Check that what exists actually runs
The script only proves a tool is configured. For each `enforced` or `not-enforced` tool, and for the
current `LINT_CMD`, run it once in this repo the way the gate would (the repo's venv by absolute path, the
build folder's `compile_commands.json`), timed, on a few files if the whole repo is slow. Record per tool:
runs / fails to start (and why) / time. "Configured but cannot run here" is a finding: an agent will hit it
too. Do not install anything to make a tool run; that is a recommendation.

## 3. Judge the gaps
For each language with real code (skip a language with a handful of files unless the user cares), go
through the areas in `references/checklist.md`:
- An equivalent tool already in use covers the area (mypy instead of Pyrefly, Black instead of Ruff format).
  Do not recommend replacing a working tool.
- `not-enforced` usually beats `missing` as a recommendation: the config exists, it only needs wiring into
  `LINT_CMD` or CI.
- A high suppression count next to a tool means its findings are being silenced: say so, with the count.
- Prose rules that a tool could enforce (a ban, a layer rule) are hand-offs to `/wf-rule`, as are ledger rows
  with `Seen >= RULE_THRESHOLD` whose tool now exists. Name them; do not write the rules here.

Rank the recommendations by value to agents (the order at the top of the checklist), then by how much of
the code they cover, then by effort. At most about 10; the rest go in a "later" list.

## 4. Propose LINT_CMD and CI_CMD
- **`LINT_CMD`** (runs at every gate, so seconds): format check, lint and type check for each language with
  code, chained with `&&`, tools by absolute path. Use changed-line or changed-file forms for tools that are
  slow on a whole repo (`clang-tidy-diff`, `git clang-format`), comparing against `BASE_BRANCH`.
- **`CI_CMD`** (once at the PR stage): the repo's existing CI entry point if there is one; otherwise the
  whole-repo forms (full clang-tidy, all files, sanitizer preset).
- Run the proposed `LINT_CMD` once now and give its time and result. A proposal that fails today because of
  existing violations is still the right one, but say how many violations and propose the cleanup (step 6).

## 5. Write the report
Write `.workflow/tooling-audit.md` (overwrite; it is the current picture, and git keeps the old ones):

```
# Tooling audit
Date: <YYYY-MM-DD>  Commit: <short sha>  Languages: <lang (files), ...>
Previous audit: <date, or none>  Changed since: <one line, or n/a>

## Current checks
| Language | Area | Tool | Status | Runs in | Runs here? | Evidence |
|---|---|---|---|---|---|---|

## Recommendations
| # | Language | Area | Change | Why it helps agents | Effort | Existing violations |
|---|---|---|---|---|---|---|

## Proposed commands
LINT_CMD="..."   (<time>, <result today>)
CI_CMD="..."

## Hand-offs to /wf-rule
- <prose rule or ledger pattern> -> <tool and rule idea>

## Later
- <lower-value items>

Suppressions: <counts>.  Out of scope: runtime checks (sanitizers present: yes/no), prose cleanup.
```

Then show the user a short summary: the languages, what is already strong, the top recommendations with
their numbers, and the proposed `LINT_CMD`. Ask which numbers to apply, if any, and whether to write the
proposed commands into `.workflow/config.env`. Stop here unless they say yes.

## 6. Apply (only what the user picked)
On a branch `wf/audit/<YYYY-MM-DD>` from the current development branch:
1. One commit per recommendation: the config file or setting (start from the matching example in
   `wf-rule/examples/` where there is one, else the checklist's starter config,
   as strict as the code passes today, plus the rules that matter), the dev dependency, the CI step.
   `chore(lint): <tool> for <language> - <what it checks>`.
2. Run the new check over the whole repo. Existing violations:
   - A few (about 20 or fewer) with obvious fixes that change no behaviour: fix them in a separate commit
     and run `TEST_CMD` after.
   - More, or fixes that might change behaviour: do not fix and do not silence. Make the check run on
     changed files only in `LINT_CMD` for now, record the count in the report, and propose the cleanup as its
     own work item (`/wf-start`).
3. Write the approved `LINT_CMD` / `CI_CMD` into `.workflow/config.env` (only on a yes), then run `LINT_CMD`
   and `TEST_CMD`: both green, or red only on the backlog you reported.
4. Update the report's statuses and show the user the commits, the times and the results. Leave merging
   and pushing to them. Medical-device repos: a new check is a change to the verification toolchain; say so,
   so the user can log it the way their process asks.

## Never
- Remove, loosen or narrow an existing check, raise a threshold, or add a suppression, per-file ignore or
  baseline file to make a new tool pass. The diff guard would refuse it anyway.
- Replace a working tool with the checklist's default just because it is the default.
- Install tools or change files before the user picks what to apply.
- Write lint rules for specific mistakes (that is `/wf-rule`) or rewrite prose rule files.
- Run during `PHASE=build`, edit locked tests, merge, push or open a PR unless the user asks.
