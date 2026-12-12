# Pyrefly strict on new code (Python, fast)

- **Adds:** default Pyrefly checks everywhere, and strict checks (annotations required, no implicit or
  explicit `Any`) on the packages listed as strict. File: [`pyrefly.toml`](pyrefly.toml).
- **Layer:** fast, `pyrefly check` in `LINT_CMD`.
- **Retro keys it answers:** `types:` keys (`types:bad-argument-type`, `types:bad-return`, …): when the
  same type error keeps reaching the gate, the code around it is usually untyped. `review:` keys about
  missing hints or `Any`.
- **Hazard it helps with:** unit and type mix-ups (a string where a number of mmHg was expected) that only
  show at runtime.

**Agent-facing message:** Pyrefly's own, with the error kind in brackets
(`ERROR 'scale' is missing a return annotation [unannotated-return]`). `# type: ignore` stays blocked by the
kit's diff guard, and `unused-ignore = "error"` removes stale ones.

**Proof:** `pyrefly check new/bad.py` reports 4 errors; `pyrefly check new/good.py legacy/old.py` reports 0
(legacy code is not held to the strict settings).

**Adopt:** add one `[[sub-config]]` per new or cleaned package; never remove one. mypy or pyright users:
the same idea is `strict = true` per module (`[[tool.mypy.overrides]]`) or `strict = ["src/new"]`.
