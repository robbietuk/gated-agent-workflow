#!/usr/bin/env bash
# diff-guard.sh - deterministic check that a slice does not get green by switching a check off.
#
# Scans the lines a change ADDS (committed, staged, unstaged and untracked files, against a base commit)
# for four things an agent reaches for when it is stuck, and that the workflow forbids without the user's
# agreement (ci-procedure.md section 2):
#   suppression   an inline lint/type/analyzer suppression: NOLINT, noqa, type: ignore, eslint-disable,
#                 #pragma warning disable, SuppressMessage, cppcheck-suppress, nosemgrep, ...
#   skipped-test  a test switched off or focused: pytest.mark.skip/xfail, GTEST_SKIP, DISABLED_ prefix,
#                 [Ignore], Skip = "...", it.skip / it.only, xit(, @Disabled, ...
#   weakened-ci   in CI pipeline files (workflows, Makefile, tox.ini, pre-commit, ...): || true, continue-on-error: true, allow_failure: true,
#                 set +e, --exit-zero, a changed coverage threshold, deselected tests, ...
#   loosened-lint in linter and analyzer config files: any new ignore / disable / exclude entry, severity
#                 none, a check removed from .clang-tidy; in shared project files (pyproject.toml,
#                 CMakeLists.txt, *.csproj, tsconfig.json, ...) only warning and lint keys: -Wno-...,
#                 NoWarn, TreatWarningsAsErrors false, ruff ignore =, mypy ignore_errors, strict false.
# Documentation files (*.md, *.rst, *.txt, *.adoc), the .workflow/ folder and this script are never scanned,
# with one exception: a rule retired, merged away or deleted in .workflow/rules.tsv, or a line deleted from
# .workflow/lessons.md, is
# reported as project-rule, so every rule removal is seen at the code read.
#
# Usage:  diff-guard.sh <repo-dir> <base-commit> [allow-file]
#   allow-file lines: <path>|<text the added line contains>|<decision>   ('#' starts a comment)
#     An added line in <path> that contains <text> is allowed. <decision> must name the decisions.md
#     entry that records the user agreeing (lines without one are ignored). Only the user, or the chat
#     on the user's explicit say-so, writes this file; builders never do.
#   DIFF_GUARD_EXCLUDE (environment): space-separated globs of paths never scanned (vendored code, say).
#   DIFF_GUARD_EXTRA (environment): one extra extended regex, reported as "project-rule" on any file.
# Output: one finding per line, "<category> <path>:<line>: <added text>", at most 40, then a count line.
# Exit:   0 nothing found, 1 findings, 2 cannot run (bad arguments, not a repo, unknown base commit).
# Dependencies: bash, git, grep, sed, awk.

set -u

REPO="${1:-}"
BASE="${2:-}"
ALLOW="${3:-}"
{ [ -n "$REPO" ] && [ -n "$BASE" ]; } || { echo "usage: diff-guard.sh <repo-dir> <base-commit> [allow-file]" >&2; exit 2; }
cd "$REPO" 2>/dev/null || { echo "diff-guard: cannot enter $REPO" >&2; exit 2; }
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "diff-guard: $REPO is not a git work tree" >&2; exit 2; }
git rev-parse -q --verify "${BASE}^{commit}" >/dev/null 2>&1 || { echo "diff-guard: $BASE is not a commit here" >&2; exit 2; }

# ---- patterns (extended regex) ---------------------------------------------------------------------
RE_SUPPRESS='NOLINT|noqa|type: *ignore|pyright: *ignore|pyrefly: *ignore|mypy: *ignore|pylint: *disable|# *nosec|eslint-disable|@ts-ignore|@ts-nocheck|@ts-expect-error|biome-ignore|#pragma +warning +disable|pragma +warning *\( *disable|(GCC|clang) diagnostic ignored|SuppressMessage|cppcheck-suppress|coverity\[|nosemgrep|ast-grep-ignore|@SuppressWarnings|#\[allow\(|rubocop: *disable|istanbul +ignore|c8 +ignore|pragma: *no cover|NOSONAR|ReSharper disable'
RE_SKIP='pytest\.mark\.(skip|skipif|xfail)|pytest\.(skip|xfail|importorskip)\(|unittest\.(skip|expectedFailure)|\.skipTest\(|GTEST_SKIP|[(, ]DISABLED_[A-Za-z0-9_]|\[ *Ignore|Skip *= *"|Assert\.Inconclusive|(^|[^A-Za-z0-9_.$])(it|test|describe|context|suite)\.(skip|only|todo)\(|(^|[^A-Za-z0-9_.$])(xit|xtest|xdescribe|fit|fdescribe)\(|@Disabled|@Ignore([^A-Za-z]|$)|t\.Skip(Now|f)?\(|SKIP_TEST|doctest::skip|\* *boost::unit_test::disabled'
RE_CI='\|\| *(true|:|exit +0)([^A-Za-z0-9_]|$)|continue-on-error: *true|allow_failure: *true|(^|[;&| ])set +\+e|--exit-zero|exit_zero|--no-verify|fail[-_]under|--cov-fail-under|--deselect|(^|[ "])-k +["'"'"']?not |--ignore(-glob)?[= ]|^[[:space:]]*if: *false|when: *never'
RE_LINTCFG='(^|[^A-Za-z0-9_-])(ignore|extend-ignore|per-file-ignores|ignore_errors|ignore_missing_imports|disable|disabled|disable_error_code|exclude|extend-exclude|force-exclude|skip)([^A-Za-z0-9_-]|$)|severity *= *(none|silent|suggestion)|-Wno-|NoWarn|TreatWarningsAsErrors> *false|WarningsAsErrors *: *["'"'"']? *$|WarningLevel> *[0-3] *<|/wd[0-9]|strict *= *false|"strict" *: *false'
RE_BUILDCFG='-Wno-|NoWarn|TreatWarningsAsErrors> *false|WarningLevel> *[0-3] *<|/wd[0-9]|(^|[^A-Za-z_-])(extend-)?ignore *=|per-file-ignores|disable_error_code|ignore_errors *= *[Tt]rue|ignore_missing_imports *= *[Tt]rue|"strict" *: *false|strict *= *false|"skipLibCheck" *: *true|--exit-zero|fail[-_]under|"eslintConfig"'
RE_CLANG_TIDY_OFF='[,'"'"'"[:space:]]-[A-Za-z*][A-Za-z0-9*.-]*'

is_doc()     { case "$1" in *.md|*.MD|*.rst|*.txt|*.adoc|*.markdown) return 0 ;; esac; return 1; }
is_ci()      { case "$1" in .github/workflows/*|*/.github/workflows/*|.gitlab-ci.yml|*.gitlab-ci.yml|Jenkinsfile|*/Jenkinsfile|azure-pipelines.yml|*/azure-pipelines.yml|.circleci/*|bitbucket-pipelines.yml|.pre-commit-config.yaml|Makefile|*/Makefile|GNUmakefile|*.mk|tox.ini|noxfile.py) return 0 ;; esac; return 1; }
is_lintcfg() { # files that only configure linters, analyzers or coverage: any new ignore/disable counts
  case "$1" in
    .clang-tidy|*/.clang-tidy|ruff.toml|.ruff.toml|*/ruff.toml|.flake8|.pylintrc|pylintrc|mypy.ini|.mypy.ini|pyrefly.toml|pyrightconfig.json|.editorconfig|*/.editorconfig|.globalconfig|*.ruleset|.eslintrc|.eslintrc.*|eslint.config.*|biome.json|biome.jsonc|sgconfig.yml|.semgrep.yml|.semgrep.yaml|.semgrepignore|.cppcheck|cppcheck.cfg|*.suppress|.coveragerc|codecov.yml|.codecov.yml|sonar-project.properties) return 0 ;;
  esac
  return 1
}
is_buildcfg() { # shared project files: only warning and lint keys count, so ordinary edits pass
  case "$1" in
    pyproject.toml|*/pyproject.toml|setup.cfg|*/setup.cfg|tox.ini|CMakeLists.txt|*/CMakeLists.txt|*.cmake|Directory.Build.props|Directory.Build.targets|*.csproj|*.vbproj|*.vcxproj|*.props|tsconfig*.json|*/tsconfig*.json|package.json|*/package.json) return 0 ;;
  esac
  return 1
}
excluded() {
  case "$1" in .workflow/*|.wf-worktrees/*|diff-guard.sh|*/diff-guard.sh|test-diff-guard.sh|*/test-diff-guard.sh) return 0 ;; esac  # the guard names every pattern
  [ -n "$ALLOW" ] && [ "$1" = "$ALLOW" ] && return 0
  local g
  for g in ${DIFF_GUARD_EXCLUDE:-}; do
    # shellcheck disable=SC2254
    case "$1" in $g) return 0 ;; esac
  done
  return 1
}

# ---- allow-list ------------------------------------------------------------------------------------
ALLOW_PATHS=()
ALLOW_TEXTS=()
if [ -n "$ALLOW" ] && [ -f "$ALLOW" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    line="$(printf '%s' "$line" | sed -e 's/\r$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    case "$line" in ''|'#'*) continue ;; esac
    p="${line%%|*}"; rest="${line#*|}"; [ "$rest" != "$line" ] || continue
    t="${rest%%|*}"; why="${rest#*|}"; [ "$why" != "$rest" ] || continue
    why="$(printf '%s' "$why" | sed 's/^[[:space:]]*//')"
    { [ -n "$p" ] && [ -n "$t" ] && [ -n "$why" ]; } || continue
    ALLOW_PATHS+=("$(printf '%s' "$p" | sed 's/[[:space:]]*$//')")
    ALLOW_TEXTS+=("$t")
  done < "$ALLOW"
fi
allowed() { # $1 path, $2 text
  local i
  for i in "${!ALLOW_PATHS[@]}"; do
    [ "${ALLOW_PATHS[$i]}" = "$1" ] || continue
    case "$2" in *"${ALLOW_TEXTS[$i]}"*) return 0 ;; esac
  done
  return 1
}

# ---- added lines: "<path>\t<line>\t<text>" -----------------------------------------------------------
ADDED="$(
  git diff -U0 --no-color --no-ext-diff --no-renames "$BASE" -- . 2>/dev/null | awk '
    /^\+\+\+ / { f = substr($0, 5); sub(/^b\//, "", f); if (f == "/dev/null") f = ""; next }
    /^--- /    { next }
    /^@@ /     { s = $0; sub(/^@@ -[0-9,]+ \+/, "", s); sub(/[ ,].*$/, "", s); n = s + 0; next }
    /^\+/      { if (f != "") printf "%s\t%d\t%s\n", f, n, substr($0, 2); n++; next }
  '
  git ls-files --others --exclude-standard -z 2>/dev/null | while IFS= read -r -d '' u; do
    [ -f "$u" ] || continue
    grep -Iq . "$u" 2>/dev/null || continue           # skip binary and empty files
    awk -v f="$u" '{ printf "%s\t%d\t%s\n", f, NR, $0 }' "$u"
  done
)"

FOUND=0
OUT=""
add_finding() { # $1 category, $2 path, $3 line, $4 text
  FOUND=$((FOUND + 1))
  if [ "$FOUND" -le 40 ]; then
    local t
    t="$(printf '%s' "$4" | sed -e 's/^[[:space:]]*//' | cut -c1-160)"
    OUT="${OUT}$1 $2:$3: ${t}
"
  fi
}

while IFS="$(printf '\t')" read -r path lno text; do
  [ -n "$path" ] || continue
  excluded "$path" && continue
  is_doc "$path" && continue
  cat=""
  if printf '%s\n' "$text" | grep -Eq -- "$RE_SUPPRESS"; then cat=suppression
  elif printf '%s\n' "$text" | grep -Eq -- "$RE_SKIP"; then cat=skipped-test
  elif is_ci "$path" && printf '%s\n' "$text" | grep -Eq -- "$RE_CI"; then cat=weakened-ci
  elif is_lintcfg "$path" && printf '%s\n' "$text" | grep -Eiq -- "$RE_LINTCFG"; then cat=loosened-lint
  elif is_buildcfg "$path" && printf '%s\n' "$text" | grep -Eq -- "$RE_BUILDCFG"; then cat=loosened-lint
  elif case "$path" in .clang-tidy|*/.clang-tidy) true ;; *) false ;; esac \
       && printf '%s\n' "$text" | grep -Eq -- "$RE_CLANG_TIDY_OFF"; then cat=loosened-lint
  elif [ -n "${DIFF_GUARD_EXTRA:-}" ] && printf '%s\n' "$text" | grep -Eq -- "$DIFF_GUARD_EXTRA"; then cat=project-rule
  fi
  [ -n "$cat" ] || continue
  allowed "$path" "$text" && continue
  add_finding "$cat" "$path" "$lno" "$text"
done <<EOF_ADDED
$ADDED
EOF_ADDED

# Removing a rule must be seen by a person: a rule retired, merged away or deleted in the /wf-retro rule ledger, or a line
# deleted from the repo lessons, is a project-rule finding (shown at the /wf-pr code read), even though
# .workflow/ is otherwise never scanned. The allow-file can let one through, with the user's decision.
while IFS="$(printf '\t')" read -r path lno text; do
  [ -n "$path" ] || continue
  allowed "$path" "$text" && continue
  add_finding project-rule "$path" "$lno" "$text"
done <<EOF_REMOVED
$(git diff -U0 --no-color --no-ext-diff --no-renames "$BASE" -- .workflow/rules.tsv 2>/dev/null | awk -F'\t' '
    # A rule leaves the ledger by retirement, a merge into another rule, or a deleted row: all three are seen.
    /^@@ / { h = 1; s = $0; sub(/^@@ -[0-9,]+ \+/, "", s); sub(/[ ,].*$/, "", s); n = s + 0; next }
    !h { next }
    /^-/ { t = substr($0, 2); if (NF >= 5 && $2 != "id") gone[$2] = t; next }
    /^\+/ { t = substr($0, 2); split(t, c, "\t"); now[c[2]] = 1
            if (c[5] ~ /^(retired|merged):/) { gsub(/\t/, " | ", t); printf ".workflow/rules.tsv\t%d\trule %s: %s\n", n, (c[5] ~ /^merged/ ? "merged away" : "retired"), t }
            n++ }
    END { for (id in gone) if (!(id in now)) { t = gone[id]; gsub(/\t/, " | ", t); printf ".workflow/rules.tsv\t0\trule deleted: %s\n", t } }')
$(git diff -U0 --no-color --no-ext-diff --no-renames "$BASE" -- .workflow/lessons.md 2>/dev/null | awk '
    /^@@ / { h = 1; s = $0; sub(/^@@ -/, "", s); sub(/[ ,].*$/, "", s); n = s + 0; next }
    !h { next }
    /^-/ { t = substr($0, 2); if (t ~ /[^[:space:]]/ && t !~ /^#/) printf ".workflow/lessons.md\t%d\tlesson deleted: %s\n", n, t; n++ }')
EOF_REMOVED

[ "$FOUND" -eq 0 ] && exit 0
printf '%s' "$OUT"
[ "$FOUND" -gt 40 ] && echo "... and $((FOUND - 40)) more"
echo "diff-guard: ${FOUND} added line(s) switch a check off (base ${BASE})"
exit 1
