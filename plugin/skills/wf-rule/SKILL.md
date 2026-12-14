---
name: wf-rule
description: Turn review findings that keep coming back into deterministic checks (lint rules, banned APIs, import boundaries, compiler flags). Use when the user runs /wf-rule, when /wf-pr lists rule candidates, or when the user says an agent keeps making the same mistake. Reads .workflow/findings-ledger.md, writes one rule per pattern with an error message that tells the next agent the fix, proves it with good and bad examples, cleans up existing cases, and commits on its own branch for the user to review. Never loosens a check.
---

# wf-rule: make a repeated mistake impossible to repeat

A review finding costs a reviewer and a fix round every time it comes back. A lint rule costs one run of
this skill and then catches the mistake at every gate (`wf.sh gate`), for free, before the verifier sees it. The rule's
error message replaces the prose an agent would otherwise have to read and remember.

This skill is run by this chat, alone: no subagents. It is not a work-item stage: it leaves
`.workflow/active.env` alone and does not run during `PHASE=build` (finish or pause the build first, since a
new rule changes what the gate accepts).
**Chat titles:** name this chat `rules · /wf-rule` (rule: **Chat titles**).
**`SELF_AUDIT=false`** in `.workflow/config.env`: skip the replay, the candidate trial and the rule ledger
(`retro.sh --replay`, `--rule-add`, `--rule-promote`); prove the rule with its good and bad examples only.
`retro.sh` then prints `OFF` and exits 2: that is not a KEEP.

## 1. Pick the candidates
- Read `.workflow/findings-ledger.md`, `.workflow/config.env` (`LINT_CMD`, `RULE_THRESHOLD`, default 2) and
  `.workflow/ci-checks.md`.
- Candidates: rows with `Seen` >= `RULE_THRESHOLD` and an empty `Rule` cell, most seen first. The user may
  also name a mistake directly ("agents keep calling sleep in the UI thread"): treat it as a candidate.
- Show the list (pattern, seen, proposed tool) and ask which to do, at most 3 per run. No ledger or no
  candidates: say so and stop.
- **Called from `/wf-retro`:** the proposal the user accepted there is the candidate. Skip this step; do
  not ask again.

## 2. Choose where the rule lives
Prefer the strongest layer that can hold it, and a tool the repo already runs in `LINT_CMD` or CI
(`.workflow/tooling-audit.md`, written by `/wf-audit`, lists them). Add a new tool only if nothing in place
can express the rule, and ask first; if the repo lacks the basic tool for a language, suggest `/wf-audit`.

| Kind of mistake | First choice |
|---|---|
| Calling something that must not be called here (an API, a function, a module) | the linter's banned-API feature: ruff `TID251` (`[tool.ruff.lint.flake8-tidy-imports.banned-api]`), Roslyn `BannedSymbols.txt` (BannedApiAnalyzers), ESLint `no-restricted-imports` / `no-restricted-syntax`, clang-tidy or an ast-grep rule for C/C++ |
| A layer importing another it must not (UI into device code, renderer into main) | import-linter (Python), NetArchTest / ArchUnitNET test (.NET), dependency-cruiser (TS), CMake `PRIVATE` links plus an ast-grep `#include` rule (C/C++) |
| A code shape (empty catch, a lock held across a call, a missing check after a call) | an existing analyzer rule switched on (clang-tidy `bugprone-*`, ruff, a Roslyn `CA` rule at error severity), else an ast-grep or Semgrep rule |
| A value or state that should be impossible | a type (an enum, a newtype, a non-null type), a constructor check, or a test |
| Anything that needs judgement (naming, design fit) | not a rule: say so, and leave the row as it is |

ast-grep is the fallback for project-specific rules: a YAML file per rule in the repo's `rules/` folder
(`sgconfig.yml` at the root), with its own tests in `rule-tests/`, run by `ast-grep scan` and `ast-grep test`.

**Start from an example when one fits.** `examples/` in this skill's folder holds proven starter rules
(Python first, C++ too): Ruff families and bans, import boundaries, Pyrefly strict, pytest settings, no
sleeps or network in tests, the Qt GUI thread, property and parametrized tests, clang-tidy, warning flags,
banned C functions, sanitizers. Each has the config, the message, bad and good examples and the hazard
(`examples/README.md`). Copy and narrow it rather than writing from scratch. For a new pattern, follow
`examples/how-to-write-a-check.md` (ast-grep first; Semgrep; a Pylint plugin when the rule needs to know
what a call resolves to).

## 3. Write the rule
For each candidate, on a branch `wf/rule/<slug>` from `BASE_BRANCH` (called from `/wf-retro`: on its
`wf/retro/<date>` branch, one commit per rule):
1. **The rule**, as narrow as the pattern: scoped to the folders where it applies (device code, not
   tests), so it never fires on legitimate code.
2. **The message**, written for an agent that has never seen this ledger: what is wrong here, why (one
   clause), and what to do instead, naming the approved API or pattern. Example: "Do not catch and ignore
   exceptions in alarm code: a lost alarm is a hazard. Let it propagate, or log it with the alarm ID and
   re-raise. See design.md section 4." No message is "not allowed" alone.
3. **Proof it works:** at least one bad example the rule must flag and one good example it must pass, as
   the tool's own rule tests where it has them (ast-grep `rule-tests/`, Semgrep `# ruleid:` / `# ok:`
   annotations), otherwise as small fixture files under the linter's test folder and a command that
   shows the hit and the pass. Run both and keep the output.
   **Replay it against real history** (the good/bad examples prove the rule works on code you wrote for it;
   the replay proves it on the code agents actually wrote here). With the history key(s) the rule is meant
   to stop (from `/wf-retro`, or the ledger row's matching `review:` key):
   `bash <wf-retro>/scripts/retro.sh --replay --key <key>[,<key>] --with "<the rule's files>" --decoy "<a command
   that runs the rule on its good examples>" [--new-only] -- <a command that runs only this rule>` (e.g.
   `ruff check --select TID251 .`, `ast-grep scan --rule rules/<id>.yml`; decoy: `ast-grep test` for its
   `valid:` cases, or the rule on its good file). It runs the rule in a throwaway worktree at each kept
   snapshot of those failures (it must flag them, at least `--min-flagged`, default 2), at the head of the
   last work items (it must pass) and on the **decoys**: look-alike code it must leave alone. Decoys are the
   falsification probes; without them a rule that is too broad looks fine (arXiv 2611.14326: harmful updates
   3.6% with them, 10.6% without). Every rule needs at least one near miss among its good examples (a
   comment that mentions the call, a helper with a similar name, the same call in a folder it does not
   cover). Hits in today's code (HEAD) are existing cases: fix them in step 4, or, when there are many,
   adopt the rule on new or changed code only (warning first) with `--new-only` and a cleanup work item:
   block new cases first, clean up old ones after (Lauren Tan).
   **KEEP** / **KEEP (new code only)**: go on. **WEAK**: for each MISSED line, widen or sharpen the rule; for
   each HIT on merged code or ALARM on a decoy, narrow it, or explain why it is a real case; too few old
   failures: add it as a candidate and replay at promotion. **REFUSE**: it flags none of the failures it is for:
   fix it or drop it. "Nothing to replay" (no snapshots yet, a new repo, another clone): say so; the examples
   and decoys are the proof for now.
   Keep the replay output, the exact check command and the decoys for the rules log: `/wf-retro` replays
   the rule again with them later.
4. **Existing cases:** run the rule over the whole repo. Fix every existing hit in the same branch, as a
   separate commit, running `TEST_CMD` after. If there are more than about 20, or a fix would change
   behaviour, stop and ask: the user may want the cleanup as its own work item (`/wf-start`), with the rule
   first added as a warning.
5. **Wire it in:** make sure `LINT_CMD` (and the CI pipeline, which `ci-checks.md` names) runs the rule at
   error level, then run `LINT_CMD` and `TEST_CMD` on the branch: both green.
6. **Retire the prose:** if a line in a repo file (the project's rules, `AGENTS.md`, `design.md`; not the
   kit's skills) only told agents what this rule now enforces, propose deleting or shortening it (show the
   diff; change it only on a yes). Fewer prose rules means less for every agent to load. Lines in
   `.workflow/lessons.md`: never delete them here; note them for `/wf-retro`, which asks about each one on
   its own.

## 4. Record and hand over
- Commit: `chore(lint): <rule id> - <pattern in a few words>`, then the cleanup commits.
- Fill the ledger row's `Rule` cell: `<tool>:<rule id> (<branch or commit>)`.
- Add it to the adaptive rule ledger, so every `/wf-retro` checks that it is used, works and does not slow
  work down: `bash <wf-retro>/scripts/retro.sh --rule-add <id> <fires> <targets> "<what it enforces>"`, where
  `<fires>` is the key the gate records when the rule trips (e.g. `lint:TID251`) and `<targets>` the key(s)
  it was added to stop (e.g. `review:sleep-in-ui`), or `-`. **A new rule starts as a candidate** (a trial,
  as Bugbot does with learned rules): for `RULE_TRIAL_ITEMS` (3) work items it runs on new or changed code
  only, or as a warning where the tool has one. When the verifier or the user finds it flagging good code,
  record it: `wf.sh record review false-alarm-<id> "<what it flagged>"`. `/wf-retro` offers promotion once the
  trial is done with no false alarms (`retro.sh --rule-promote <id>`, a normal yes); then it becomes an
  error on all code.
- Add a dated line to `.workflow/rules-log.md` (create it if missing): pattern, rule, tool, examples
  proven, the replay command and decoys, replay result, existing hits fixed, prose retired.
- Show the user: each rule, its message, the bad/good example output, the hits fixed, and the
  `LINT_CMD` + `TEST_CMD` results. Leave merging and pushing to them. Medical-device repos: a new rule is a
  change to the verification toolchain; say so, so the user can log it the way their process asks.

## Never
- Loosen, disable or narrow an existing check, add a suppression, or raise a threshold to make room for a
  rule. The diff guard would refuse it anyway.
- Write a rule without a bad example it catches, a good example it passes and at least one near-miss
  decoy, or keep one the replay REFUSES.
- Remove an existing rule. Rules are reworded or merged by `/wf-retro` (a candidate may be narrowed for
  its recorded false alarms); removing one needs the
  user's explicit yes to that one rule (`retro.sh --rule-retire`).
- Ship a rule that flags code you did not fix, without the user agreeing.
- Edit locked tests, or run during `PHASE=build`.
- Merge, push or open a PR unless the user asks.
