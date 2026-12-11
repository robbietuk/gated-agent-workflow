#!/usr/bin/env bash
# test-audit.sh - self-test for audit.sh. Builds throwaway repos (C++/Qt + Python, C#, an empty repo)
# and checks the inventory: languages, statuses, where checks run, vendored code, suppressions.
#
# Usage: bash plugin/skills/wf-audit/scripts/test-audit.sh     (needs bash and git)
set -u

A="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/audit.sh"
[ -f "$A" ] || { echo "cannot find $A"; exit 2; }
TMP_BASE="$(mktemp -d 2>/dev/null || mktemp -d -t audittest)"
trap 'rm -rf "$TMP_BASE"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "PASS  $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; }
has()    { if printf '%s\n' "$OUT" | grep -qE -- "$2"; then ok "$1"; else bad "$1 (no line matching: $2)"; fi; }
hasnot() { if printf '%s\n' "$OUT" | grep -qE -- "$2"; then bad "$1 (unexpected: $2)"; else ok "$1"; fi; }
newrepo() { mkdir -p "$1" && git -C "$1" init -q && git -C "$1" config user.email t@example.invalid && git -C "$1" config user.name t; }
commit()  { git -C "$1" add -A && git -C "$1" commit -qm fixture; }

# ---- 1. mixed C++ / Qt + Python repo, Ruff + Pyrefly in the gate, clang-format in CI -------------------
R="$TMP_BASE/mixed repo"   # a space in the path on purpose
newrepo "$R"
mkdir -p "$R/src" "$R/app" "$R/third_party/lib" "$R/.github/workflows" "$R/.workflow" "$R/ui"
printf 'int main() { return 0; } // NOLINT\n' > "$R/src/main.cpp"
printf '#pragma once\n' > "$R/src/main.h"
printf 'import QtQuick\nItem {}\n' > "$R/ui/Main.qml"
printf 'x = 1  # noqa: E501\ny = 2  # type: ignore\n' > "$R/app/core.py"
printf 'z = 3\n' > "$R/app/ui.py"
for i in 1 2 3; do printf 'int v%s;\n' "$i" > "$R/third_party/lib/v$i.c"; done
cat > "$R/CMakeLists.txt" <<'X'
cmake_minimum_required(VERSION 3.20)
project(demo CXX)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
find_package(Qt6 REQUIRED COMPONENTS Quick)
add_compile_options(-Wall -Wextra)
X
printf -- '---\nChecks: bugprone-*\n' > "$R/.clang-tidy"
printf 'BasedOnStyle: LLVM\n' > "$R/.clang-format"
cat > "$R/pyproject.toml" <<'X'
[tool.ruff]
line-length = 100
[tool.pyrefly]
project-includes = ["app"]
X
cat > "$R/.github/workflows/ci.yml" <<'X'
on: [pull_request]
jobs:
  fmt:
    runs-on: ubuntu-latest
    steps:
      - run: clang-format --dry-run -Werror src/*.cpp
X
printf 'LINT_CMD="ruff check . && ruff format --check . && pyrefly check"   # fast\nTEST_CMD="pytest -q"\n' > "$R/.workflow/config.env"
printf '# Agents\nDo not use sleep in the UI thread.\n' > "$R/AGENTS.md"
commit "$R"
OUT="$(bash "$A" "$R" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "mixed: exit 0" || bad "mixed: exit $rc"
has    "mixed: finds Python"                 '^python +2 files'
has    "mixed: finds C/C++ (vendored left out)" '^cpp +2 files'
has    "mixed: finds QML"                    '^qml +1 files'
has    "mixed: counts vendored files"        'vendored-skipped=3'
has    "mixed: reads LINT_CMD"               'LINT_CMD=ruff check \. && ruff format --check \. && pyrefly check'
has    "mixed: ruff lint enforced by the gate"  '^python \| lint \| ruff \| enforced \| gate \|.*pyproject\.toml'
has    "mixed: ruff format enforced by the gate" '^python \| format \| ruff format \| enforced \| gate'
has    "mixed: pyrefly enforced by the gate" '^python \| types \| pyrefly \| enforced \| gate \|.*pyproject\.toml'
hasnot "mixed: mypy not listed (alt, absent)" '^python \| types \| mypy'
has    "mixed: banned-api missing without config even though ruff runs" '^python \| bans \| ruff banned-api \(TID251\) \| missing'
has    "mixed: import-linter missing"        '^python \| boundaries \| import-linter \| missing'
has    "mixed: clang-format enforced by CI"  '^cpp \| format \| clang-format \| enforced \| ci \|'
has    "mixed: clang-tidy configured, not run" '^cpp \| lint \| clang-tidy \| not-enforced \| - \|.*\.clang-tidy'
has    "mixed: warnings found in CMake"      '^cpp \| compiler \| warnings \(-Wall -Wextra / /W4\) \| enforced'
has    "mixed: -Werror missing"              '^cpp \| compiler \| warnings as errors \(-Werror / /WX\) \| missing'
has    "mixed: compile_commands exported"    '^cpp \| compiler \| compile_commands\.json exported \| enforced'
has    "mixed: Qt detected, clazy listed"    '^cpp \| lint \| clazy \(Qt\)'
has    "mixed: qmllint missing"              '^qml \| lint \| qmllint \| missing'
has    "mixed: area summary types enforced"  '^python types +enforced \(pyrefly\)'
has    "mixed: area summary -Werror rolls into compiler" '^cpp compiler +enforced'
has    "mixed: sanitizers reported as info"  '^cpp runtime +absent \(info\)'
has    "mixed: counts noqa"                  '^# noqa +1$'
has    "mixed: counts NOLINT"                '^NOLINT +1$'
has    "mixed: lists AGENTS.md"              '^ +2  AGENTS\.md$'
hasnot "mixed: no C# rows"                   '^csharp \|'

# ---- 2. C# repo with repo-wide props, pre-commit run in CI ----------------------------------------------
C="$TMP_BASE/dotnet"
newrepo "$C"
mkdir -p "$C/src/App" "$C/.github/workflows"
printf 'class A {}\n' > "$C/src/App/A.cs"
printf '<Project Sdk="Microsoft.NET.Sdk"></Project>\n' > "$C/src/App/App.csproj"
cat > "$C/Directory.Build.props" <<'X'
<Project><PropertyGroup>
  <Nullable>enable</Nullable>
  <TreatWarningsAsErrors>true</TreatWarningsAsErrors>
  <AnalysisLevel>latest-recommended</AnalysisLevel>
</PropertyGroup></Project>
X
printf 'T:System.Threading.Thread.Sleep(System.Int32);Use the timer service instead\n' > "$C/BannedSymbols.txt"
printf 'repos:\n  - repo: local\n    hooks:\n      - id: fmt\n        entry: dotnet format --verify-no-changes\n' > "$C/.pre-commit-config.yaml"
printf 'on: [push]\njobs:\n  l:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: pre-commit/action@v3.0.1\n' > "$C/.github/workflows/lint.yml"
commit "$C"
OUT="$(bash "$A" "$C" 2>&1)"
has    "dotnet: finds C#"                    '^csharp +2 files'
has    "dotnet: pre-commit runs in CI"       'run-in-ci=yes'
has    "dotnet: dotnet format enforced via pre-commit in CI" '^csharp \| format \| dotnet format \| enforced \| pre-commit'
has    "dotnet: nullable enforced"           '^csharp \| compiler \| nullable reference types \| enforced \|.*Directory\.Build\.props'
has    "dotnet: warnings as errors enforced" '^csharp \| compiler \| warnings as errors \| enforced'
has    "dotnet: analyzers enforced"          '^csharp \| lint \| \.NET analyzers'.*'\| enforced'
has    "dotnet: code style in build missing" '^csharp \| lint \| code style enforced in build \| missing'
has    "dotnet: banned symbols found"        '^csharp \| bans \| BannedApiAnalyzers \(BannedSymbols\.txt\) \| not-enforced'
has    "dotnet: arch tests missing"          '^csharp \| boundaries \| NetArchTest / ArchUnitNET \| missing'
hasnot "dotnet: no Python rows"              '^python \|'

# ---- 3. edge cases ---------------------------------------------------------------------------------------
E="$TMP_BASE/empty"
newrepo "$E"
OUT="$(bash "$A" "$E" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "empty repo: exit 0" || bad "empty repo: exit $rc"
has    "empty repo: no suppressions"         '^none found$'
OUT="$(bash "$A" "$TMP_BASE" 2>&1)"; rc=$?
[ "$rc" = 2 ] && ok "not a git repo: exit 2" || bad "not a git repo: exit $rc"
OUT="$(cd "$R/src" && bash "$A" 2>&1)"
has    "runs from a subfolder"               '^python +2 files'
[ -z "$(git -C "$R" status --porcelain)" ] && ok "read-only: repo unchanged" || bad "read-only: audit changed the repo"

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
