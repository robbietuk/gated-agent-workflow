#!/usr/bin/env bash
# audit.sh - inventory of a repository's deterministic checks, for /wf-audit.
#
# Read-only. Lists the languages in the repo (tracked files) and, for each, which formatters, linters,
# type checkers, compiler settings, analyzers and boundary/ban checks are configured, where they run
# (the workflow gate, CI, pre-commit, local runners) and whether their binary is on PATH or in a venv.
# It also counts inline suppressions and lists prose rule files. The agent reads this instead of
# searching the repo, then writes the recommendations (see ../SKILL.md and ../references/checklist.md).
#
# Usage: bash audit.sh [<repo dir>]          (default: the repo containing the current directory)
# Exit:  0 inventory printed; 2 cannot run (not a git repo).
# Dependencies: bash (3.2+), git, grep, sed, awk, sort, wc, xargs. No jq, no python. Never runs the tools.
set -u

die() { echo "audit: $*" >&2; exit 2; }
ROOT="$(git -C "${1:-.}" rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository: ${1:-.}"
cd "$ROOT" || die "cannot enter $ROOT"

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t wfaudit)" || die "mktemp failed"
trap 'rm -rf "$TMP"' EXIT

# Third-party code is not ours to lint: left out of every count and search.
VENDOR_RE='(^|/)(third_party|third-party|3rdparty|3rd_party|vendor|vendored|external|extern|node_modules|deps)/'
git ls-files > "$TMP/all" 2>/dev/null || die "git ls-files failed"
grep -Ev "$VENDOR_RE" "$TMP/all" > "$TMP/files" || true
VENDORED="$(grep -cE "$VENDOR_RE" "$TMP/all" || true)"

files_matching() { grep -E "$1" "$TMP/files" || true; }   # $1 path ERE
count_matching() { grep -cE "$1" "$TMP/files" || true; }

# ---- where checks can run -----------------------------------------------------------------------------
kv_get() { # $1 file, $2 key: last KEY=value, quotes stripped, never executed (same as wf.sh)
  [ -f "$1" ] || return 0
  sed -n "s/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}$2=//p" "$1" | tail -n 1 \
    | sed -e 's/^"\([^"]*\)".*$/\1/' -e "s/^'\([^']*\)'.*\$/\1/" -e 's/[[:space:]]#.*$//' \
          -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
}
CFG=.workflow/config.env
BUILD_CMD="$(kv_get "$CFG" BUILD_CMD)"; TEST_CMD="$(kv_get "$CFG" TEST_CMD)"
LINT_CMD="$(kv_get "$CFG" LINT_CMD)";   CI_CMD="$(kv_get "$CFG" CI_CMD)"
printf '%s\n%s\n%s\n' "$BUILD_CMD" "$TEST_CMD" "$LINT_CMD" > "$TMP/gate.txt"

CI_RE='^\.github/workflows/.*\.ya?ml$|(^|/)\.gitlab-ci\.yml$|(^|/)azure-pipelines[^/]*\.ya?ml$|(^|/)Jenkinsfile$|^\.circleci/|(^|/)bitbucket-pipelines\.yml$|^\.buildkite/'
PRECOMMIT_RE='(^|/)\.pre-commit-config\.ya?ml$'
LOCAL_RE='(^|/)(Makefile|GNUmakefile|[^/]*\.mk|justfile|Justfile|tox\.ini|noxfile\.py|package\.json|Taskfile\.ya?ml|CMakePresets\.json)$|^(scripts|tools|ci|build-tools)/[^/]*\.(sh|bash|ps1|py|bat|cmd)$'
files_matching "$CI_RE"        > "$TMP/ci.lst"
files_matching "$PRECOMMIT_RE" > "$TMP/pc.lst"
files_matching "$LOCAL_RE"     > "$TMP/local.lst"
cat_list() { while IFS= read -r f; do [ -f "$f" ] && cat "$f"; echo; done < "$1"; }
{ cat_list "$TMP/ci.lst"; printf '%s\n' "$CI_CMD"; } > "$TMP/ci.txt"
cat_list "$TMP/pc.lst"    > "$TMP/pc.txt"
cat_list "$TMP/local.lst" > "$TMP/local.txt"
PC_IN_CI=no
grep -qE 'pre-commit[[:space:]]+run|pre-commit/action|pre-commit\.ci|prek[[:space:]]+run' "$TMP/ci.txt" && PC_IN_CI=yes
[ -s "$TMP/pc.lst" ] && [ -f .pre-commit-config.yaml ] && grep -q '^ci:' .pre-commit-config.yaml && PC_IN_CI=yes

# ---- languages ----------------------------------------------------------------------------------------
# key @@ label @@ path ERE
cat > "$TMP/langs" <<'EOF'
python@@Python@@\.pyi?$
cpp@@C / C++@@\.(c|cc|cpp|cxx|c\+\+|h|hh|hpp|hxx|ipp|inl|ino)$
csharp@@C# / .NET@@\.(cs|csproj|sln|slnx)$
js-ts@@TypeScript / JavaScript@@\.(ts|tsx|mts|cts|js|jsx|mjs|cjs)$
qml@@QML@@\.qml$
shell@@Shell@@\.(sh|bash)$
ci-yaml@@CI pipelines@@^\.github/workflows/.*\.ya?ml$|(^|/)\.gitlab-ci\.yml$|(^|/)azure-pipelines[^/]*\.ya?ml$
rust@@Rust@@\.rs$
go@@Go@@\.go$
EOF
PRESENT=" any "
echo "# wf-audit inventory"
echo "REPO $(basename "$ROOT")  commit $(git rev-parse --short HEAD 2>/dev/null || echo none)  $(date '+%Y-%m-%d')"
echo "FILES tracked=$(wc -l < "$TMP/all" | tr -d ' ') vendored-skipped=${VENDORED:-0}"
echo
echo "## LANGUAGES (tracked files, vendored folders left out)"
while IFS= read -r line; do
  key="${line%%@@*}"; rest="${line#*@@}"; label="${rest%%@@*}"; re="${rest#*@@}"
  n="$(count_matching "$re")"
  if [ "${n:-0}" -gt 0 ]; then PRESENT="$PRESENT$key "; printf '%-8s %6s files  %s\n' "$key" "$n" "$label"; fi
done < "$TMP/langs"
other="$(grep -oE '\.(java|kt|kts|swift|m|mm|rb|php|scala|dart|lua|vb|fs|fsx|r|R|jl|ex|exs|zig|sql)$' "$TMP/files" \
  | sort | uniq -c | sort -rn | awk '{printf "%s%s=%s", (NR>1?" ":""), substr($2,2), $1}')"
[ -n "$other" ] && echo "other    not in the checklist: $other"
case "$PRESENT" in *" qml "*) PRESENT="$PRESENT qt " ;; esac
grep -qE '\.pro$' "$TMP/files" && PRESENT="$PRESENT qt "
if files_matching '(^|/)CMakeLists\.txt$|\.cmake$' | head -n 50 | tr '\n' '\0' | xargs -0 grep -qE 'find_package\(Qt|Qt[56]::' 2>/dev/null; then
  PRESENT="$PRESENT qt "
fi

echo
echo "## WHERE CHECKS RUN"
echo "gate     LINT_CMD=${LINT_CMD:-<unset>}"
echo "         BUILD_CMD=${BUILD_CMD:-<unset>}  TEST_CMD=${TEST_CMD:-<unset>}  CI_CMD=${CI_CMD:-<unset>}"
echo "ci       $(tr '\n' ' ' < "$TMP/ci.lst")$( [ -s "$TMP/ci.lst" ] || echo '<none found>')"
echo "pre-commit $(tr '\n' ' ' < "$TMP/pc.lst")$( [ -s "$TMP/pc.lst" ] || echo '<none>')  run-in-ci=$PC_IN_CI"
echo "local    $(tr '\n' ' ' < "$TMP/local.lst" | cut -c1-300)$( [ -s "$TMP/local.lst" ] || echo '<none>')"

# ---- checks -------------------------------------------------------------------------------------------
# lang @@ area @@ tool @@ role @@ bin @@ evidence @@ run ERE
#   role: primary (always listed for a present language) | alt (listed only when found) |
#         rule (a setting of a tool that runs: needs its evidence AND a run to count as enforced) |
#         build (a build setting: found = enforced by the build) | info (reported, never "missing")
#   evidence: alternatives separated by ";;", each F:<path ERE> or G:<content ERE>~<path ERE>; "-" = none needed
cat > "$TMP/checks" <<'EOF'
python@@format@@ruff format@@primary@@ruff@@G:\[tool\.ruff~(^|/)pyproject\.toml$;;F:(^|/)\.?ruff\.toml$@@ruff format|ruff-format
python@@format@@black@@alt@@black@@G:\[tool\.black~(^|/)pyproject\.toml$@@(^|[^a-z])black([^a-z]|$)
python@@lint@@ruff@@primary@@ruff@@G:\[tool\.ruff~(^|/)pyproject\.toml$;;F:(^|/)\.?ruff\.toml$@@ruff check|ruff-check|id:[[:space:]]*ruff[[:space:]]*$|ruff[[:space:]]+\.
python@@lint@@flake8@@alt@@flake8@@F:(^|/)\.flake8$;;G:^\[flake8~(^|/)(setup\.cfg|tox\.ini)$@@flake8
python@@lint@@pylint@@alt@@pylint@@F:(^|/)\.?pylintrc$;;G:\[tool\.pylint~(^|/)pyproject\.toml$@@pylint
python@@types@@pyrefly@@primary@@pyrefly@@F:(^|/)pyrefly\.toml$;;G:\[tool\.pyrefly~(^|/)pyproject\.toml$@@pyrefly
python@@types@@mypy@@alt@@mypy@@F:(^|/)\.?mypy\.ini$;;G:\[tool\.mypy|^\[mypy~(^|/)(pyproject\.toml|setup\.cfg)$@@mypy
python@@types@@pyright@@alt@@pyright@@F:(^|/)pyrightconfig\.json$;;G:\[tool\.(based)?pyright~(^|/)pyproject\.toml$@@pyright
python@@types@@ty@@alt@@ty@@F:(^|/)ty\.toml$;;G:\[tool\.ty\]~(^|/)pyproject\.toml$@@(^|[^a-z])ty check
python@@boundaries@@import-linter@@primary@@lint-imports@@F:(^|/)\.importlinter$;;G:\[tool\.importlinter|^\[importlinter~(^|/)(pyproject\.toml|setup\.cfg)$@@lint-imports|import-linter
python@@bans@@ruff banned-api (TID251)@@rule@@ruff@@G:banned-api~(^|/)(pyproject\.toml|\.?ruff\.toml)$@@ruff check|ruff-check|id:[[:space:]]*ruff[[:space:]]*$|ruff[[:space:]]+\.
cpp@@format@@clang-format@@primary@@clang-format@@F:(^|/)[._]clang-format$@@clang-format
cpp@@lint@@clang-tidy@@primary@@clang-tidy@@F:(^|/)\.clang-tidy$@@clang-tidy
cpp@@lint@@cppcheck@@alt@@cppcheck@@F:(^|/)cppcheck[^/]*\.(xml|cfg|txt)$;;F:(^|/)\.cppcheck@@cppcheck
cpp@@lint@@clazy (Qt)@@primary@@clazy-standalone@@-@@clazy
cpp@@lint@@ast-grep/Semgrep C++ rules@@alt@@-@@G:language:[[:space:]]*(cpp|c)[[:space:]]*$~\.ya?ml$@@-
cpp@@compiler@@warnings (-Wall -Wextra / /W4)@@build@@-@@G:-Wall|-Wextra|/W4|/Wall~(^|/)(CMakeLists\.txt|[^/]*\.cmake|[^/]*\.pr[oi]|Makefile|[^/]*\.mk|meson\.build|CMakePresets\.json)$;;G:<WarningLevel>Level4|EnableAllWarnings~\.vcxproj$@@-
cpp@@compiler@@warnings as errors (-Werror / /WX)@@build@@-@@G:-Werror|/WX|COMPILE_WARNING_AS_ERROR|werror[[:space:]]*=[[:space:]]*true~(^|/)(CMakeLists\.txt|[^/]*\.cmake|[^/]*\.pr[oi]|Makefile|[^/]*\.mk|meson\.build|CMakePresets\.json)$;;G:<TreatWarningAsError>true~\.vcxproj$@@-
cpp@@compiler@@compile_commands.json exported@@build@@-@@G:CMAKE_EXPORT_COMPILE_COMMANDS~(^|/)(CMakeLists\.txt|[^/]*\.cmake|CMakePresets\.json)$@@-
cpp@@boundaries@@include-what-you-use@@alt@@include-what-you-use@@G:INCLUDE_WHAT_YOU_USE~(^|/)(CMakeLists\.txt|[^/]*\.cmake)$;;F:\.imp$@@include-what-you-use|iwyu
cpp@@runtime@@sanitizers (ASan/UBSan/TSan)@@info@@-@@G:-fsanitize|ENABLE_SANITIZER|/fsanitize~(^|/)(CMakeLists\.txt|[^/]*\.cmake|CMakePresets\.json|Makefile|[^/]*\.mk|meson\.build)$@@-fsanitize|sanitizer
csharp@@format@@dotnet format@@primary@@dotnet@@-@@dotnet[[:space:]]+format|csharpier
csharp@@lint@@.NET analyzers (AnalysisLevel / AnalysisMode)@@build@@-@@G:<AnalysisLevel>|<AnalysisMode>|<EnableNETAnalyzers>true|\.Analyzers"~\.(csproj|props|targets)$@@-
csharp@@lint@@code style enforced in build@@build@@-@@G:<EnforceCodeStyleInBuild>true~\.(csproj|props|targets)$@@-
csharp@@lint@@.editorconfig severities@@build@@-@@G:dotnet_diagnostic\.|dotnet_analyzer_diagnostic~(^|/)\.editorconfig$;;F:\.globalconfig$@@-
csharp@@compiler@@nullable reference types@@build@@-@@G:<Nullable>enable~\.(csproj|props|targets)$@@-
csharp@@compiler@@warnings as errors@@build@@-@@G:<TreatWarningsAsErrors>true|<WarningsAsErrors>~\.(csproj|props|targets)$@@-
csharp@@bans@@BannedApiAnalyzers (BannedSymbols.txt)@@primary@@-@@F:(^|/)BannedSymbols[^/]*\.txt$@@-
csharp@@boundaries@@NetArchTest / ArchUnitNET@@primary@@-@@G:NetArchTest|ArchUnitNET~\.(csproj|props|targets)$@@-
js-ts@@format@@prettier@@primary@@prettier@@F:(^|/)\.prettierrc[^/]*$;;F:(^|/)prettier\.config\.[^/]*$;;G:"prettier"[[:space:]]*:~(^|/)package\.json$@@prettier
js-ts@@format@@biome@@alt@@biome@@F:(^|/)biome\.jsonc?$@@biome
js-ts@@lint@@eslint@@primary@@eslint@@F:(^|/)eslint\.config\.[^/]*$;;F:(^|/)\.eslintrc[^/]*$@@eslint
js-ts@@types@@tsc strict@@rule@@tsc@@G:"strict"[[:space:]]*:[[:space:]]*true~(^|/)tsconfig[^/]*\.json$@@tsc|type-?check
js-ts@@boundaries@@dependency-cruiser@@primary@@depcruise@@F:(^|/)\.dependency-cruiser\.[^/]*$@@depcruise|dependency-cruiser
js-ts@@bans@@eslint no-restricted-imports / -syntax@@rule@@eslint@@G:no-restricted-(imports|syntax)~(^|/)(eslint\.config\.[^/]*|\.eslintrc[^/]*)$@@eslint
qml@@lint@@qmllint@@primary@@qmllint@@F:(^|/)\.qmllint\.ini$@@qmllint
qml@@format@@qmlformat@@alt@@qmlformat@@-@@qmlformat
shell@@lint@@shellcheck@@primary@@shellcheck@@F:(^|/)\.shellcheckrc$@@shellcheck
shell@@format@@shfmt@@primary@@shfmt@@-@@shfmt
ci-yaml@@lint@@actionlint@@primary@@actionlint@@F:(^|/)\.github/actionlint\.ya?ml$@@actionlint
ci-yaml@@lint@@yamllint@@alt@@yamllint@@F:(^|/)\.yamllint(\.ya?ml)?$@@yamllint
rust@@format@@rustfmt@@primary@@cargo@@F:(^|/)\.?rustfmt\.toml$@@cargo fmt|rustfmt
rust@@lint@@clippy@@primary@@cargo@@F:(^|/)\.?clippy\.toml$@@clippy
go@@format@@gofmt@@primary@@gofmt@@-@@gofmt|go fmt|goimports
go@@lint@@go vet / staticcheck / golangci-lint@@primary@@go@@F:(^|/)\.golangci\.[^/]*$;;F:(^|/)staticcheck\.conf$@@go vet|staticcheck|golangci-lint
any@@runner@@pre-commit@@primary@@pre-commit@@F:(^|/)\.pre-commit-config\.ya?ml$@@pre-commit|prek
any@@rules@@ast-grep (project rules with tests)@@primary@@ast-grep@@F:(^|/)sgconfig\.ya?ml$@@ast-grep|sg scan|sg test
any@@rules@@semgrep@@alt@@semgrep@@F:(^|/)\.semgrep\.ya?ml$;;F:(^|/)\.semgrep/@@semgrep
any@@format@@.editorconfig@@info@@-@@F:(^|/)\.editorconfig$@@-
any@@secrets@@gitleaks@@alt@@gitleaks@@F:(^|/)\.?gitleaks\.toml$@@gitleaks
EOF

evidence_of() { # $1 evidence spec -> first file that matches, or empty
  local spec="$1" alt pre re pathre f
  [ "$spec" = "-" ] && return 0
  while [ -n "$spec" ]; do
    alt="${spec%%;;*}"; [ "$alt" = "$spec" ] && spec="" || spec="${spec#*;;}"
    pre="${alt%%:*}"; re="${alt#*:}"
    case "$pre" in
      F) f="$(files_matching "$re" | head -n 1)"; [ -n "$f" ] && { echo "$f"; return 0; } ;;
      G) pathre="${re##*~}"; re="${re%~*}"
         f="$(files_matching "$pathre" | head -n 200 | tr '\n' '\0' | xargs -0 grep -lE -- "$re" 2>/dev/null | head -n 1)"
         [ -n "$f" ] && { echo "$f"; return 0; } ;;
    esac
  done
}
runs_in() { # $1 run ERE, $2 text file
  [ "$1" = "-" ] && return 1
  grep -qE -- "$1" "$2" 2>/dev/null
}
runnable() { # $1 binary -> where it was found, or "no"
  local b="$1" d
  [ "$b" = "-" ] && { echo "-"; return; }
  if command -v "$b" >/dev/null 2>&1; then echo "PATH"; return; fi
  for d in .venv/bin venv/bin env/bin .venv/Scripts venv/Scripts node_modules/.bin; do
    if [ -x "$d/$b" ] || [ -x "$d/$b.exe" ] || [ -f "$d/$b.cmd" ]; then echo "$d"; return; fi
  done
  echo "no"
}

echo
echo "## CHECKS"
echo "# status: enforced = runs in the gate or CI (build settings: present in the build files);"
echo "#         not-enforced = configured or run only locally / in pre-commit; missing = not found."
echo "# lang | area | tool | status | runs in (gate,ci,pre-commit,local) | binary | evidence"
: > "$TMP/rows"
while IFS= read -r line; do
  [ -n "$line" ] || continue
  lang="${line%%@@*}"; r="${line#*@@}"
  area="${r%%@@*}"; r="${r#*@@}"; tool="${r%%@@*}"; r="${r#*@@}"; role="${r%%@@*}"; r="${r#*@@}"
  bin="${r%%@@*}"; r="${r#*@@}"; ev="${r%%@@*}"; runre="${r#*@@}"
  case "$PRESENT" in *" $lang "*) ;; *) continue ;; esac
  case "$tool" in *clazy*) case "$PRESENT" in *" qt "*) ;; *) continue ;; esac ;; esac
  found="$(evidence_of "$ev")"
  where=""
  runs_in "$runre" "$TMP/gate.txt"  && where="${where}gate,"
  runs_in "$runre" "$TMP/ci.txt"    && where="${where}ci,"
  runs_in "$runre" "$TMP/pc.txt"    && where="${where}pre-commit,"
  runs_in "$runre" "$TMP/local.txt" && where="${where}local,"
  where="${where%,}"
  case "$role" in
    build|info) if [ -n "$found" ]; then status=enforced; [ "$role" = info ] && status=present; else status=missing; [ "$role" = info ] && status=absent; fi ;;
    rule) if [ -z "$found" ]; then status=missing
          else case ",$where," in *,gate,*|*,ci,*) status=enforced ;; *) status=not-enforced ;; esac
            [ "$status" = not-enforced ] && case ",$where," in *,pre-commit,*) [ "$PC_IN_CI" = yes ] && status=enforced ;; esac
          fi ;;
    *) case ",$where," in
         *,gate,*|*,ci,*) status=enforced ;;
         *,pre-commit,*) if [ "$PC_IN_CI" = yes ]; then status=enforced; else status=not-enforced; fi ;;
         *) if [ -n "$found$where" ]; then status=not-enforced; else status=missing; fi ;;
       esac ;;
  esac
  [ "$role" = alt ] && [ "$status" = missing ] && continue
  bloc="$(runnable "$bin")"
  printf '%s | %s | %s | %s | %s | %s | %s\n' "$lang" "$area" "$tool" "$status" "${where:--}" "$bloc" "${found:--}" | tee -a "$TMP/rows"
done < "$TMP/checks"

echo
echo "## AREAS (best status per language and area)"
awk -F' \\| ' '
  { k = $1 " " $2; s = $4
    if (s == "present" || s == "absent") info[k] = 1
    rank = (s == "enforced" || s == "present") ? 3 : (s == "not-enforced") ? 2 : 1
    if (!(k in best) || rank > best[k]) { best[k] = rank; tool[k] = $3; order[++n] = k }
    else if (rank == best[k] && rank > 1) tool[k] = tool[k] ", " $3 }
  END { for (i = 1; i <= n; i++) { k = order[i]; if (seen[k]++) continue
          st = best[k] == 3 ? "enforced" : best[k] == 2 ? "not-enforced" : "MISSING"
          if (info[k]) st = (best[k] == 3 ? "present" : "absent") " (info)"
          printf "%-22s %s (%s)\n", k, st, tool[k] } }' "$TMP/rows"

echo
echo "## SUPPRESSIONS (inline, tracked files, vendored left out)"
sup() { # $1 label, $2 ERE
  local n
  n="$(git grep -h -c -E -- "$2" -- . ":(exclude).workflow" 2>/dev/null | awk '{s += $1} END {print s + 0}')"
  [ "${n:-0}" -gt 0 ] && printf '%-28s %s\n' "$1" "$n"
  return 0
}
{
  sup '# noqa'                    '#[[:space:]]*noqa'
  sup 'type: ignore'              'type:[[:space:]]*ignore'
  sup 'pyright/pyrefly/mypy ignore' '(pyright|pyrefly|mypy):[[:space:]]*ignore'
  sup 'pylint: disable'           'pylint:[[:space:]]*disable'
  sup 'NOLINT'                    'NOLINT'
  sup 'cppcheck-suppress'         'cppcheck-suppress'
  sup 'diagnostic ignored'        '(GCC|clang) diagnostic ignored'
  sup '#pragma warning disable'   '#pragma[[:space:]]+warning[[:space:]]*\(?[[:space:]]*disable'
  sup 'SuppressMessage'           'SuppressMessage'
  sup 'eslint-disable'            'eslint-disable'
  sup '@ts-ignore/nocheck/expect' '@ts-(ignore|nocheck|expect-error)'
  sup 'shellcheck disable'        'shellcheck[[:space:]]+disable'
  sup 'nosemgrep'                 'nosemgrep'
} > "$TMP/sup"
if [ -s "$TMP/sup" ]; then cat "$TMP/sup"; else echo "none found"; fi

echo
echo "## PROSE RULES (candidates to turn into checks; line counts)"
files_matching '(^|/)(AGENTS|CLAUDE|GEMINI)\.md$|^\.cursor/rules/|^\.cursorrules$|^\.github/copilot-instructions\.md$|^\.windsurfrules$' > "$TMP/prose"
if [ -s "$TMP/prose" ]; then
  while IFS= read -r f; do [ -f "$f" ] && printf '%6s  %s\n' "$(wc -l < "$f" | tr -d ' ')" "$f"; done < "$TMP/prose"
else
  echo "none found"
fi
exit 0
