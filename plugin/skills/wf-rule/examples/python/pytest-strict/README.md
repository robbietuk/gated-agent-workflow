# Strict pytest settings (Python, fast)

- **Adds:** `--strict-markers`, `--strict-config`, warnings as errors, strict xfail, and pytest-randomly
  for order dependence. File: [`pytest.ini`](pytest.ini).
- **Layer:** fast, part of `TEST_CMD` (no extra run).
- **Retro keys it answers:** `test:` / `ci:` failures that mention a `DeprecationWarning`, `XPASS`, an
  unknown marker, or a test that fails only in some orders.
- **Hazard it helps with:** tests that silently stop running (misspelt marker), library changes that
  arrive as a crash instead of a warning, a fixed bug whose test stays marked xfail.

**Agent-facing message:** pytest's own (`'slwo' not found in markers configuration option`,
`[XPASS(strict)] bug 123`). pytest-randomly prints the seed to reproduce an order failure.

**Proof:** `pytest -c pytest.ini test_bad.py` fails twice (warning, strict xpass);
`pytest -c pytest.ini test_bad_marker.py` fails at collection; `pytest -c pytest.ini test_good.py` passes.

**Adopt:** move the keys into `[tool.pytest.ini_options]`. A third-party warning you cannot fix goes in
`filterwarnings` by name, one line each with the reason; never `-p no:warnings`.
