# Ruff bug-finding rules (Python, fast)

- **Adds:** Ruff rule families beyond the defaults: `B` bugbear, `BLE` blind except, `S` bandit subset,
  `PT` pytest style, `SIM`, `RET`, `PERF`, `T20` print, `UP`, `TID`. File: [`ruff.toml`](ruff.toml).
- **Layer:** fast, in `LINT_CMD` (`ruff check .`, milliseconds).
- **Retro keys it answers:** `lint:B…`, `lint:BLE001`, `lint:S…`, `lint:PT…`, `lint:T201`; `review:` keys
  about swallowed exceptions, mutable defaults, `eval`, `shell=True`, stray `print`.
- **Hazard it helps with:** a swallowed exception that loses an alarm or a failed read (`BLE001`, `S110`);
  state shared between calls through a mutable default (`B006`); code run from data (`S307`, `S301`).

**Agent-facing message:** Ruff's own (`BLE001 Do not catch blind exception: Exception`), which names the
rule; `ruff rule <code>` explains it. Where a rule needs a repo-specific fix, use a TID251 ban with its own
message instead ([banned-apis](../banned-apis/)).

**Proof:** `ruff check --config ruff.toml bad.py` fails with B006, S110, BLE001, S307, T201;
`ruff check --config ruff.toml good.py` passes.

**Adopt:** copy the `select` list into `[tool.ruff.lint]`, one family per commit, starting with what the
code already passes. Existing violations: fix them or run that family on changed files only and open a
cleanup work item (`/wf-audit` step 6). Never add `noqa`: per-file ignores in config, with a reason.
