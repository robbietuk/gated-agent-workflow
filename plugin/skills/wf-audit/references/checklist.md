# Deterministic checks, by language

What `/wf-audit` compares a repo against. One table per language: each row is an **area**, the tool to
prefer, why it helps an agent, and how to run it fast (the gate, `LINT_CMD`, every stop) or slow (once at
the PR stage, `CI_CMD`). `scripts/audit.sh` reports the same areas; add a language here and a row in its
`checks` list together.

**Prefer what the repo already runs.** A row names one default tool; an equivalent the repo already uses
(mypy or pyright instead of Pyrefly, Black instead of Ruff format, Biome instead of Prettier + ESLint) counts
as covered. Recommend a switch only when the current tool cannot do what an area needs, and say why.

**Order of value to an agent** (use it to rank recommendations, then by how much code the language has):
1. **Types and compiler errors**: they catch wrong code, not style, and the message points at the line.
2. **Bans and boundaries with a message**: each one replaces a prose rule, and its error tells the next agent
   the fix (`/wf-rule` writes them; this audit makes sure the tool to hold them exists).
3. **Lint with bug-finding rules** (clang-tidy `bugprone-*`, Ruff `B`, Roslyn `CA`): catches the shapes
   reviewers keep pointing out.
4. **Warnings as errors**: a warning an agent can ignore is a warning it will ignore.
5. **Format**: no bugs found, but it removes a whole class of noisy diffs and review comments. Cheap.

**Ready-to-copy configs.** `wf-rule/examples/` (next to this skill) holds proven starter configs and
rules for Python and C++, each with bad and good examples and the hazard it helps with: offer the one
that fits a recommendation (`wf-rule/examples/README.md` lists them). Nothing there is on by default.

**Fast vs slow.** The gate runs on every writer stop, so `LINT_CMD` must take seconds: format check, lint,
type check, on the changed files where the tool is slow on a whole repo. Whole-repo analysis, full
clang-tidy, Semgrep taint rules, sanitizer builds and coverage thresholds go in `CI_CMD` / the remote CI.

## Python

| Area | Default | Why it helps an agent | Fast (`LINT_CMD`) | Starter config |
|---|---|---|---|---|
| format | Ruff format | No style diffs or comments | `ruff format --check .` | `[tool.ruff]` in `pyproject.toml` |
| lint | Ruff | Bug rules (`B`, `F`, `E`, `UP`, `SIM`), one tool, milliseconds | `ruff check .` | `[tool.ruff.lint] select = ["E", "F", "B", "UP", "SIM", "TID"]` |
| types | Pyrefly | Wrong calls, `None` handling, bad returns | `pyrefly check` | `[tool.pyrefly]` with `project-includes` |
| boundaries | import-linter | Layers agents keep crossing (UI -> device) | `lint-imports` | `[tool.importlinter]` with one `layers` contract |
| bans | Ruff `TID251` banned-api | Each ban carries its own message | (runs with `ruff check`) | `[tool.ruff.lint.flake8-tidy-imports.banned-api]` `"time.sleep".msg = "..."` |

Call tools from the repo's virtual environment by absolute path (`/abs/repo/.venv/bin/ruff`; on Windows
`.venv/Scripts/ruff.exe`), so the gate never reinstalls anything.

## C and C++

| Area | Default | Why it helps an agent | Fast (`LINT_CMD`) | Slow (`CI_CMD`) |
|---|---|---|---|---|
| format | clang-format (`.clang-format`) | No style diffs | `git clang-format --diff <base>` (changed lines) | `clang-format --dry-run -Werror` on all files |
| lint | clang-tidy (`.clang-tidy`, `bugprone-*`, `cert-*`, `cppcoreguidelines-*` as fits) | Use-after-move, narrowing, unchecked returns | `git diff -U0 <base> \| clang-tidy-diff -p1 -path build` | `run-clang-tidy -p build` |
| lint (Qt) | clazy | Qt misuse: detached containers, wrong connects | changed files with `clazy-standalone -p build` | all files |
| lint (extra) | cppcheck (MISRA add-on where the project uses MISRA) | Second opinion, no compile database needed | changed files | whole repo, `--error-exitcode=1` |
| compiler | `-Wall -Wextra` (GCC/Clang), `/W4` (MSVC) | Free, already in the build | (the build) | |
| compiler | warnings as errors on project targets: `-Werror`, `/WX` or CMake `COMPILE_WARNING_AS_ERROR` | A warning the agent cannot leave behind | (the build) | |
| compiler | `CMAKE_EXPORT_COMPILE_COMMANDS=ON` | clang-tidy, clazy and IWYU need `compile_commands.json` | | |
| boundaries | `PRIVATE` links in CMake; include-what-you-use; an ast-grep rule on `#include` paths | Layers stay layers | ast-grep on changed files | IWYU on all files |
| bans | clang-tidy or an ast-grep rule with a `message` | Banned calls (`malloc` in device code, `sleep` on the UI thread) | `ast-grep scan` | |
| runtime (info) | ASan / UBSan / TSan test build | Deterministic runtime checks; report only, not recommended by this skill | | the sanitizer test preset |

Warnings as errors on an existing codebase: turn it on for the project's own targets, never third-party ones,
and only once the build is clean. Until then report the warning count and recommend a cleanup work item.

## C# / .NET

| Area | Default | Why it helps an agent | Where |
|---|---|---|---|
| format | `dotnet format --verify-no-changes` | No style diffs | `LINT_CMD` (`--include` changed files when slow) |
| lint | .NET analyzers: `<AnalysisLevel>latest-recommended</AnalysisLevel>`, severities in `.editorconfig` (`dotnet_diagnostic.CAxxxx.severity = error`) | Disposal, async, culture, security rules | `Directory.Build.props` |
| lint | `<EnforceCodeStyleInBuild>true</EnforceCodeStyleInBuild>` | Style rules fail the build, not just the IDE | `Directory.Build.props` |
| compiler | `<Nullable>enable</Nullable>` | Null bugs become compile errors | `Directory.Build.props` |
| compiler | `<TreatWarningsAsErrors>true</TreatWarningsAsErrors>` | No ignorable warnings | `Directory.Build.props` |
| bans | Microsoft.CodeAnalysis.BannedApiAnalyzers + `BannedSymbols.txt` (`T:Type.Member;Use X instead`) | One line per ban, with its message | the project or `Directory.Build.props` |
| boundaries | NetArchTest or ArchUnitNET as unit tests | Layer rules run with `TEST_CMD` | a test project |

Put repo-wide settings in `Directory.Build.props` so every project gets them.

## TypeScript / JavaScript

| Area | Default | Why it helps an agent | Fast (`LINT_CMD`) |
|---|---|---|---|
| format | Prettier (or Biome) | No style diffs | `prettier --check .` |
| lint | ESLint (flat config) | Bug rules, framework rules | `eslint .` or changed files |
| types | `tsc --noEmit` with `"strict": true` | Types are the strongest check JS has | `tsc --noEmit` (`-p` per package) |
| boundaries | dependency-cruiser | Import rules between layers or processes | `depcruise src` |
| bans | ESLint `no-restricted-imports` / `no-restricted-syntax`, each with a `message` | Bans that explain themselves | (runs with ESLint) |

## Other languages and files

| Language | Area | Default | Notes |
|---|---|---|---|
| QML | lint | `qmllint` | Ships with Qt; needs the import paths of the build |
| Shell | lint, format | ShellCheck, shfmt | Hook and CI scripts are code too |
| CI pipelines | lint | actionlint (GitHub Actions), yamllint | The diff guard already refuses weakened CI steps |
| Rust | lint, format | `cargo clippy -- -D warnings`, `cargo fmt --check` | |
| Go | lint, format | `gofmt -l`, `go vet`, staticcheck or golangci-lint | |
| Any | rules | ast-grep (`sgconfig.yml`, YAML rules with a `message`, tests in `rule-tests/`) | Where project-specific rules go when no linter can hold them; `/wf-rule` writes them |
| Any | runner | pre-commit | One place that lists the fast checks; run it in CI too (`pre-commit run --all-files`) |
| Any | secrets | gitleaks | Cheap; worth it in any repo with config files |

A language the script lists under "other" has no table here: use the same areas (format, lint, types or
compiler, boundaries, bans), pick the language's standard tools, and say the choice was not from this list.
