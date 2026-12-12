# Sanitizer test build (C++, slow)

- **Adds:** a CMake preset `asan` that builds and runs the tests with AddressSanitizer +
  UndefinedBehaviorSanitizer, stopping on the first error. File: [`CMakePresets.json`](CMakePresets.json).
- **Layer:** slow, `CI_CMD` (`cmake --preset asan && cmake --build --preset asan && ctest --preset asan`).
- **Retro keys it answers:** `ci:` / `test:` keys with a sanitizer report, a segfault or a leak.
- **Hazard it helps with:** out-of-bounds reads and integer overflow that give a plausible wrong number
  instead of a crash.

**Agent-facing message:** the sanitizer report (`AddressSanitizer: heap-buffer-overflow`), with the stack and the
source line.

**Proof:** `bad_test.cpp` passes a normal build but fails under `-fsanitize=address,undefined`
(off-by-one read); `good_test.cpp` is clean.

**Adopt:** add the preset; GoogleTest suites run unchanged under it. MSVC: `/fsanitize=address` (no UBSan).
TSan needs its own preset. New `DISABLED_` tests stay blocked by the kit's diff guard.
