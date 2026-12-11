# Running the repository's own CI checks

The repository's CI pipeline already says what "passing" means here: formatters, linters, static analysis,
warnings-as-errors builds, unit and integration tests, coverage thresholds, sanitizers. The workflow runs
those same checks locally before work is shown or handed over, and reviewers read the pipeline as part of
review. Read by `/wf-build`, `/wf-pr`, `slice-reviewer` and `lens-reviewer`.

## 1. Find the checks (once per repository, refreshed when CI changes)

If `CI_CMD` is set in `.workflow/config.env` (for example `make ci`), that is the local entry point: read
what it runs, then go to step 2. Otherwise look, in this order, and stop at the first that defines the
pipeline (later ones may still add checks):

| Where | What to read |
|---|---|
| `Makefile` / `GNUmakefile` / `*.mk` | targets named `ci`, `check`, `lint`, `test`, `verify`, `static`, `format`, and what they call |
| `.github/workflows/*.yml` | every job that runs on `pull_request` or `push`: its `run:` steps and the actions it uses (for example clang-format, clang-tidy, cppcheck, pytest, coverage upload with a threshold) |
| `.gitlab-ci.yml`, `Jenkinsfile`, `azure-pipelines.yml`, `.circleci/config.yml`, `bitbucket-pipelines.yml` | stages and their scripts |
| `.pre-commit-config.yaml` | hooks (formatters and linters) |
| `CMakePresets.json`, `tox.ini`, `noxfile.py`, `package.json` scripts, `pyproject.toml` | test presets, sessions and scripts the CI calls |

Write what you find to `.workflow/ci-checks.md` (repository-wide, shared by every work item):

```
# CI checks
Source: <files read>   CI files last changed: <git log -1 --format=%h -- <those files>>
| Check | Local command | Runs locally? | Time | Notes |
|---|---|---|---|---|
| Format | make format-check | yes | ~5 s | clang-format, fails on diff |
| Static analysis | make tidy | yes | ~3 min | clang-tidy, warnings are errors |
| Unit tests | ctest --preset unit | yes | ~1 min | same as TEST_CMD |
| HIL tests | (CI only) | no: needs hardware runner | | job hil-tests |
```

Mark a check **CI only** when it needs secrets, special runners, hardware or services you cannot reach,
and say why. Never invent a command: if a step only makes sense inside the CI runner, it is CI only.
Refresh the file when the CI files' last commit differs from the one recorded.

## 2. When to run what

During the build only the fast loop runs; the full CI runs once, at the end. Slow CI (Qt or other native
builds, packaging, fresh environments, installers) inside every slice and fix round costs minutes per run
and buys nothing the tests and static analysis do not already show.

| Stage | Run |
|---|---|
| `/wf-build`, every builder stop and every check (stop hook, orchestrator, verifier, merges) | `BUILD_CMD` (if any), `TEST_CMD` and `LINT_CMD`, in the existing environment. Reuse a green run of the same tree (`REUSE_GREEN_RUNS`). Never `CI_CMD`. |
| `/wf-pr`, before the branch review ("Final CI") | `FINAL_CI=local`: `CI_CMD` if set, otherwise every check marked "runs locally", on the whole branch, once. `FINAL_CI=remote`: skip the slow local checks; with `PUSH_FOR_CI=true` push the development branch so the remote pipeline runs (never force, never the base branch); otherwise tell the user it runs when they push. Either way the code read lists the remote result as still to prove. |

**`LINT_CMD`** is the static-analysis part of the fast loop: formatters in check mode, linters and type
checkers that finish in seconds (Python: `ruff check .`, `ruff format --check .`, `pyrefly check`). When
setting up a repo, take them from `ci-checks.md`: every check marked "runs locally" that takes under about
30 seconds belongs in `LINT_CMD`; the slow ones stay for the final CI. Reviewers do not report what
`TEST_CMD` and `LINT_CMD` already check (formatting, lint rules, types): those are green by construction.

**Environments.** Set up the virtual environment (or build folder) once and point the commands at it by
absolute path, so a slice worktree reuses it rather than reinstalling. Never create a fresh environment
inside the build loop; that belongs to the CI.

## 3. What to report

Show the checks run, their results and the time taken in the slice report and in the PR description's "Test
evidence". List the CI-only checks there too, so the user knows what the real pipeline still has to prove.

## 4. What reviewers look for in the pipeline

- Would the change fail a CI check the local run could not cover (a stricter compiler flag, another
  platform or toolchain in the matrix, a coverage threshold, a CI-only job)?
- Do new tests, test directories or modules actually get picked up by the CI configuration?
- Does the change touch the CI configuration itself? Then review it as code: weakened checks, removed
  jobs, new `continue-on-error`, `|| true`, skipped tests or lowered thresholds are findings.
- Are new dependencies, tools or generated files handled by the pipeline (caching, install steps, lockfiles)?
