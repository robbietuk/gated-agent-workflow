# Repo setup for /wf-start

Read from `/wf-start` step 0 when `.workflow/config.env` is missing or `.workflow/kit/VERSION` differs from
the skill's `kit/VERSION`. Do the case that matches, then go back to
`/wf-start` step 1.

The workflow keeps its per-repo files in `.workflow/`. The `wf-start` skill ships them in its own `kit/` folder
(`../kit/` from this file): `kit/config.env`, `kit/scaling.md`, `kit/ci-procedure.md`, `kit/templates/` and
`kit/VERSION`.

- **No `.workflow/config.env` but a `.cursor/workflow.env`:** the repo used the older copy-in kit. Copy
  `.cursor/workflow.env` to `.workflow/config.env` (keeping every value), add any settings from
  `kit/config.env` it lacks, set up `.workflow/kit/` as below, and tell the user the old files
  (`.cursor/workflow.env`, `.cursor/workflow-scaling.md`, `.cursor/ci-checks.md`, `.workflow/templates/`,
  `.cursor/skills/wf-*`, `.cursor/agents/` for this kit, `.cursor/hooks/stop-gate.sh` and the stop entry in
  `.cursor/hooks.json`) must be removed when the plugin is installed, so the old hook and skills do not run
  alongside it. If you are the old copy of this skill (read from `.cursor/skills/`), say so and ask the user
  to remove the old files first.
- **No `.workflow/config.env`:** this repo has not used the workflow yet. Copy `kit/config.env` to
  `.workflow/config.env`, and `kit/scaling.md`, `kit/ci-procedure.md`, `kit/templates/` and `kit/VERSION` into
  `.workflow/kit/`. Ask the user for `BUILD_CMD`, `TEST_CMD`, `LINT_CMD` (fast static analysis run at
  every gate: propose one from the repo, e.g. `ruff check . && ruff format --check . && pyrefly
  check` for Python, using the repo's virtual environment by absolute path; run the `wf-audit` skill's
  `scripts/audit.sh` to see which checks the repo already has, and offer `/wf-audit` afterwards for a full
  report on what is missing) and, if the repo has one, the
  slow full-CI entry point `CI_CMD` such as `make ci` (run once at the PR stage only). Ask whether the full
  CI should run locally at the end or on the remote after a push (`FINAL_CI`, `PUSH_FOR_CI`). Write them
  into `.workflow/config.env`. Suggest committing `.workflow/config.env`, `.workflow/kit/` and the
  repo-wide history `/wf-retro` learns from (`.workflow/failure-history.tsv`, `retro-decisions.tsv`,
  `lessons.md`, and `.workflow/.gitattributes`, which union-merges the `.tsv` files so branches never
  conflict on them) so the team shares them, and ignoring `.workflow/active.env`, `.workflow/*/slices/`,
  `.workflow/*/runs/` and `.workflow/*/build-log.tsv` (local state written by `wf.sh`).
- **`.workflow/kit/VERSION` missing or different from `kit/VERSION`:** the plugin was updated. Offer to refresh
  `.workflow/kit/` from `kit/`. Never overwrite `.workflow/config.env`; instead list any settings in
  `kit/config.env` that are missing from it and offer to add them with their defaults.
- If you cannot find this skill's `kit/` folder, tell the user and point them to the kit's README
  (installing by copy puts the same files in `.workflow/kit/` directly).
