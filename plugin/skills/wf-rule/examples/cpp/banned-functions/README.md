# Banned C functions and raw new/delete (C++, fast)

- **Adds:** ast-grep rules [`cpp-banned-c-functions`](../../ast-grep/rules/cpp-banned-c-functions.yml)
  (`strcpy`, `strcat`, `sprintf`, `vsprintf`, `gets`, `rand`, `srand`) and
  [`cpp-no-raw-new-delete`](../../ast-grep/rules/cpp-no-raw-new-delete.yml) (outside allocator folders).
- **Layer:** fast, `ast-grep scan` in `LINT_CMD`.
- **Retro keys it answers:** `review:` keys about buffer overflows, unsafe strings, leaks, raw `new`;
  `ci:` sanitizer leaks traced to raw `new`.
- **Hazard it helps with:** silent memory corruption from an unbounded copy; leaks in long-running
  monitors; predictable or shared random sequences.

**Agent-facing message:** "`strcpy` is banned here: it does not check the size of its output … Use
`std::string` / `std::string_view`, `snprintf` with `sizeof(buf)`, `std::format` or `fmt::format`, and
`<random>` instead." and "No raw `new` / `delete` outside allocator code … Use `std::make_unique` …".

**Proof:** `ast-grep test` passes both rules' tests; `ast-grep scan` on this folder flags `bad.cpp` lines 12,
13, 16, 19 and 21, and passes `good.cpp`.

**Adopt:** copy the rules and tests; set `ignores` to your allocator and Qt-parent-owned folders. clang-tidy
alternative for bans: `bugprone-unsafe-functions` and `cert-msc50-cpp` (in the starter).
