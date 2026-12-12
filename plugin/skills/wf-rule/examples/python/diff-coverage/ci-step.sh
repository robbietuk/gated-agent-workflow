#!/usr/bin/env bash
# Example: a coverage floor on changed lines only (python/diff-coverage). Slow layer: put it in CI_CMD,
# not LINT_CMD. Needs pytest-cov and diff-cover in the dev dependencies.
# Usage: bash ci-step.sh [<base branch>] [<floor %>]
set -euo pipefail
BASE="${1:-origin/main}"; FLOOR="${2:-90}"
python -m pytest --cov --cov-branch --cov-report=xml:coverage.xml -q
# Fails when the lines this branch added or changed are less than FLOOR % covered, and lists the
# uncovered lines, so the agent knows which test to write. Old code is not held to the floor.
diff-cover coverage.xml --compare-branch="$BASE" --fail-under="$FLOOR"
