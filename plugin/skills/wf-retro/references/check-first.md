# Check first, words last

`/wf-retro` step 3. For each repeat offender, try these in order and stop at the first that works:

1. **A setting in a tool the repo already runs** (`LINT_CMD`, CI): switch on a rule, add a banned API
   (ruff `TID251`, Roslyn `BannedSymbols.txt`, ESLint `no-restricted-imports`), narrow a scope.
   Cheapest: no new tool, no new file to maintain.
2. **A small custom structural rule**: ast-grep (one YAML file per rule in `rules/`, tests in
   `rule-tests/`), or Semgrep if the repo already uses it. It matches code shape, not text, so it does
   not fire on comments or strings the way a grep would.
3. **A type or a test**: make the bad state impossible (an enum, a newtype) or add a test helper.
4. **Words, last**: a line in `.workflow/lessons.md` (read by `/wf-plan`), or something the verifier looks
   for. Only for what needs judgement; the proposal says why steps 1 to 3 could not do it. Often the
   answer is both: a check for the part a tool can see, a lesson for the rest (e.g. tests that only cover
   the happy path: a rule flags a limit test with no `parametrize`; a lesson asks `/wf-plan` to name the
   edge cases).

How to write the check, with worked examples (banned calls, swallowed errors, sleeps in tests,
non-parametrized numeric tests, C++ banned functions): `../../wf-rule/examples/how-to-write-a-check.md`.
`/wf-rule` then proves it on a bad and a good example, replays it against this repo's history
(`retro.sh --replay`) and adds it to the rule ledger (`retro.sh --rule-add`).
