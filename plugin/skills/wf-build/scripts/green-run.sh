#!/usr/bin/env bash
# green-run.sh - can a green test run be reused instead of running the suite again?
#
# Usage: bash green-run.sh <dir> <log> [<log> ...]
#   <dir>  the checkout or slice worktree the evidence is for
#   <log>  run logs to consider: the stop hook's last-run-<SLICE>.log, acceptance-run-<SLICE>.log,
#          merge-<SLICE>.log, ... Each must have a "# tree <hash>" line and end with "# exit 0".
# Prints "REUSE <log>" and exits 0 when a log is green and its tree hash equals <dir>'s working tree now
# (the content of tracked and untracked-not-ignored files, committed or not; .workflow/ left out).
# Prints "RUN" and exits 1 otherwise: run the checks.
# Also prints "TREE <hash>" first, so a caller writing a new log can record it.
# Set REUSE_GREEN_RUNS=false in .workflow/config.env to always run.
set -u
dir="${1:-}"; shift || true
[ -n "$dir" ] && [ -d "$dir" ] || { echo "usage: green-run.sh <dir> <log>..." >&2; exit 2; }

# Same hash as the stop hook's tree_hash (keep the two in step).
tree="$(cd "$dir" && {
  lst="$(mktemp)" || exit 0
  trap 'rm -f "$lst"' EXIT
  { git ls-files -z -c -- . ':(exclude).workflow'; git ls-files -z -o --exclude-standard -- . ':(exclude).workflow'; } 2>/dev/null \
    | sort -zu | while IFS= read -r -d '' f; do [ -f "$f" ] && printf '%s\n' "$f"; done > "$lst"
  [ -s "$lst" ] || exit 0
  paste "$lst" <(git hash-object --stdin-paths < "$lst" 2>/dev/null) | git hash-object --stdin 2>/dev/null
})"
[ -n "$tree" ] || { echo RUN; exit 1; }
echo "TREE $tree"

for log in "$@"; do
  [ -f "$log" ] || continue
  grep -q "^# tree ${tree}\b" "$log" || continue
  last="$(grep '^# exit ' "$log" | tail -n 1)"
  [ "$last" = "# exit 0" ] || continue
  echo "REUSE $log"
  exit 0
done
echo RUN
exit 1
