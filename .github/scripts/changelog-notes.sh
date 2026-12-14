#!/usr/bin/env bash
# Print the CHANGELOG.md section for one version, without its "## [X.Y.Z]" heading.
# Usage: changelog-notes.sh <version> [changelog]   (version with or without a leading v)
# Exit 1 when the changelog has no section for the version, or the section is empty.
set -euo pipefail
version="${1:?usage: changelog-notes.sh <version> [changelog]}"
version="${version#v}"
changelog="${2:-CHANGELOG.md}"
[ -f "$changelog" ] || exit 1

notes="$(awk -v ver="$version" '
  /^## \[/ {
    if (found) exit
    h = $0; sub(/^## \[/, "", h); sub(/\].*$/, "", h)
    if (h == ver) { found = 1; next }
  }
  found && /^\[[^]]+\]: / { exit }   # link definitions at the end of the file
  found { print }
' "$changelog")"

# Trim leading and trailing blank lines.
notes="$(printf '%s\n' "$notes" | sed -e '/./,$!d' | sed -e ':a' -e '/^\n*$/{$d;N;ba' -e '}')"
[ -n "$notes" ] || exit 1
printf '%s\n' "$notes"
