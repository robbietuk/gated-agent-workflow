#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # checks are eval-ed strings
# Self-test for changelog-notes.sh: release notes come from the right CHANGELOG section.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
notes="$here/changelog-notes.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

cat > "$tmp/CHANGELOG.md" <<'MD'
# Changelog

## [Unreleased]

Nothing yet.

## [1.10.0] - 2026-12-14

### Added

- Ten.

## [1.1.0] - 2026-12-13

- One.

## [1.0.0] - 2026-12-12

## [0.9.0] - 2026-12-11

- Last.

[1.10.0]: https://example.com/compare/v1.1.0...v1.10.0
[0.9.0]: https://example.com/releases/tag/v0.9.0
MD

out="$(bash "$notes" v1.10.0 "$tmp/CHANGELOG.md")"
check "v-prefixed tag finds its section" '[ "$(printf "%s" "$out" | head -1)" = "### Added" ]'
check "section stops at the next heading" '! printf "%s" "$out" | grep -q "One"'
check "trailing blank lines trimmed" '[ "$(printf "%s\n" "$out" | tail -1)" = "- Ten." ]'
out="$(bash "$notes" 1.1.0 "$tmp/CHANGELOG.md")"
check "bare version; 1.1.0 does not match 1.10.0" '[ "$out" = "- One." ]'
out="$(bash "$notes" 0.9.0 "$tmp/CHANGELOG.md")"
check "last section stops before the link definitions" '[ "$out" = "- Last." ]'
check "empty section exits 1" '! bash "$notes" 1.0.0 "$tmp/CHANGELOG.md" >/dev/null'
check "missing version exits 1" '! bash "$notes" 9.9.9 "$tmp/CHANGELOG.md" >/dev/null'
check "missing file exits 1" '! bash "$notes" 1.1.0 "$tmp/nope.md" >/dev/null'
check "this repo's CHANGELOG has 3.2.1" 'bash "$notes" v3.2.1 "$here/../../CHANGELOG.md" | grep -q .'
exit "$fail"
