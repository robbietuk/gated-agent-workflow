# clang-tidy starter (C++, fast on changed lines)

- **Adds:** `bugprone-*`, a `cert-*` subset, a `cppcoreguidelines-*` subset, `modernize-use-nullptr`,
  `modernize-use-override`, `performance-*`, with `WarningsAsErrors: '*'`. File: [`.clang-tidy`](.clang-tidy).
- **Layer:** fast on changed lines (`git diff -U0 <base> | clang-tidy-diff -p1 -path build`) in
  `LINT_CMD`; slow on everything (`run-clang-tidy -p build`) in `CI_CMD`.
- **Retro keys it answers:** `lint:` / `ci:` keys with a clang-tidy check name; `review:` keys about
  use-after-move, narrowing, null pointers, uninitialised members.
- **Hazard it helps with:** a reading truncated by a narrowing conversion; an alarm object used after it
  was moved away.

**Agent-facing message:** clang-tidy's own, with the check name
(`error: 'alarm' used after it was moved [bugprone-use-after-move]`).

**Proof:** `clang-tidy bad.cpp -- -std=c++17` fails with narrowing, use-after-move and use-nullptr;
`clang-tidy good.cpp -- -std=c++17` passes.

**Adopt:** needs `compile_commands.json` (`CMAKE_EXPORT_COMPILE_COMMANDS=ON`). Qt code: add clazy. Never
`NOLINT`: the diff guard blocks it; disable a check in `.clang-tidy` with a reason instead, and say so.
