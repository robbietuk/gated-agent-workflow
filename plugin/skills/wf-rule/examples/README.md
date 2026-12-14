# Example rules: a starter set for static analysis and tests

Ready-to-copy checks for the mistakes agents (and people) keep making, so `/wf-audit`, `/wf-rule` and
`/wf-retro` can offer a proven rule instead of starting from nothing. **Nothing here is switched on.** A
repo adopts an example only when the user says yes, and `/wf-retro` then keeps or tightens it; retiring one needs your explicit yes to that rule as
that repo's own failure history shows.

To write a check of your own, read [how-to-write-a-check.md](how-to-write-a-check.md) (ast-grep, Semgrep
and a Pylint plugin, with a worked example).

Each example folder has a README with the same fields: what it **adds**, its **layer** (fast in
`LINT_CMD`/`TEST_CMD`, or slow in `CI_CMD`), the **retro keys it answers**, the **hazard it helps with**
(for a medical-device change log), the **agent-facing message**, the **proof** (a bad example it
flags and a good one it passes) and how to **adopt** it.

| Example | Layer | What it adds |
|---|---|---|
| **Python** | | |
| [ruff-bug-rules](python/ruff-bug-rules/) | fast | Ruff `B`, `BLE`, `S`, `PT`, `SIM`, `RET`, `PERF`, `T20` beyond the defaults |
| [banned-apis](python/banned-apis/) | fast | Ruff `TID251` bans, each with its own fix-it message |
| [import-boundaries](python/import-boundaries/) | fast | import-linter: UI must not import device code |
| [pyrefly-strict-new-code](python/pyrefly-strict-new-code/) | fast | Pyrefly strict (annotations, no `Any`) on new packages only |
| [pytest-strict](python/pytest-strict/) | fast | strict markers and config, warnings as errors, strict xfail, random order |
| [no-network-in-unit-tests](python/no-network-in-unit-tests/) | fast | pytest-socket: unit tests cannot open sockets |
| [no-sleep-in-tests](python/no-sleep-in-tests/) | fast | ast-grep: no sleeps in tests; wait for the condition |
| [qt-gui-thread](python/qt-gui-thread/) | fast | ast-grep: nothing blocking in UI code |
| [property-tests](python/property-tests/) | fast | Hypothesis round-trip and invariant tests for parsers and limits |
| [numeric-tests-parametrized](python/numeric-tests-parametrized/) | fast | numeric and bool tests must try edge cases (ast-grep, Semgrep, Pylint plugin) |
| [diff-coverage](python/diff-coverage/) | slow | coverage floor on changed lines |
| **C++** | | |
| [clang-tidy-starter](cpp/clang-tidy-starter/) | fast (changed lines) | `bugprone-*`, `cert-*`/core-guidelines subset, warnings as errors |
| [warning-flags](cpp/warning-flags/) | fast (the build) | `-Wall -Wextra -Wconversion -Wshadow` + warnings as errors; MSVC `/W4 /WX` |
| [banned-functions](cpp/banned-functions/) | fast | ast-grep: no `strcpy`/`sprintf`/`rand`, no raw `new`/`delete` |
| [sanitizers](cpp/sanitizers/) | slow | ASan + UBSan test preset |

All ast-grep rules live in one project, [`ast-grep/`](ast-grep/) (`rules/` + `rule-tests/`), so
`ast-grep test -c ast-grep/sgconfig.yml` proves them together.

## Files
- `index.tsv`: one line per example with a pattern over `/wf-retro` keys. `retro.sh` prints the examples
  that fit each repeat offender under `## EXAMPLES`. Add a line when you add an example.
- `test-examples.sh`: proves every example (bad flagged, good passes) on a copy in a temp folder. Tools
  that are missing are skipped; `EXAMPLES_STRICT=1` fails instead (CI). Run it after changing an example.

## Adopting one
1. Read its README and copy the config or rule into the repo, scoped to the folders where it applies.
2. Prove it on this repo's own code: its bad example is flagged, its good example passes, and so does at
   least one **near miss** (look-alike code it must leave alone, like a comment that names the call or a
   method with the same name). The ast-grep rule tests list theirs under "near misses"; add your own.
   With history, `/wf-rule` also replays it (`retro.sh --replay --decoy ...`) and adds it as a candidate.
3. Run it over the whole repo. A few hits with safe fixes: fix them in a separate commit. More: run it on
   changed files only for now, or as a warning, and open a cleanup work item. Never add suppressions.
4. Add it to `LINT_CMD` (fast) or `CI_CMD` (slow) and run `LINT_CMD` and `TEST_CMD`.
5. Medical-device repos: adding a check is a verification-toolchain change; log it with the hazard the
   README names.
