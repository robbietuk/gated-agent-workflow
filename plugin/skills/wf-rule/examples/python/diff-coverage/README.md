# Coverage floor on changed lines (Python, slow)

- **Adds:** `pytest --cov` + `diff-cover --fail-under`: the lines a branch adds or changes must be
  covered; old code is not held to the floor. File: [`ci-step.sh`](ci-step.sh).
- **Layer:** slow, `CI_CMD` (the whole test suite under coverage).
- **Retro keys it answers:** `ci:` / `review:` keys about untested code or missing tests.
- **Hazard it helps with:** a new branch of safety logic (an alarm path) that no test runs.

**Agent-facing message:** diff-cover lists the uncovered lines per file
(`src/monitor/alarms.py (75.0%): Missing lines 41-43`), which names the test to write.

**Proof:** the self-test builds a two-commit repo: a change with an untested branch fails
`--fail-under=100`, the same change with a test for it passes.

**Adopt:** add `pytest-cov` and `diff-cover`, then `bash ci-step.sh origin/<base> 90` in `CI_CMD`. Start the
floor where the last few PRs already are, and only raise it.
