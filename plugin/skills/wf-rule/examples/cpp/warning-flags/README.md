# Strict compiler warnings as errors (C++, fast)

- **Adds:** a CMake function `project_warnings(<target>)`: `-Wall -Wextra -Wpedantic -Wconversion
  -Wsign-conversion -Wshadow` and more on GCC/Clang, `/W4` on MSVC, with `COMPILE_WARNING_AS_ERROR`.
  File: [`warnings.cmake`](warnings.cmake).
- **Layer:** fast, it is the build (`BUILD_CMD`).
- **Retro keys it answers:** `build:-W…` keys (`build:-Wconversion`, `build:-Wshadow`); `ci:` failures
  where CI uses stricter flags than the local build; `review:` keys about conversions and shadowing.
- **Hazard it helps with:** unchecked conversions (a 300 mmHg limit stored in a `uint8_t` becomes 44),
  signed/unsigned loops.

**Agent-facing message:** the compiler's, naming the flag (`conversion from 'int' to 'uint8_t' may change
value [-Werror=conversion]`).

**Proof:** `g++ -std=c++17 -Wall -Wextra -Wpedantic -Wconversion -Wsign-conversion -Wshadow -Werror
-fsyntax-only bad.cpp` fails 4 times; `good.cpp` builds clean with GCC and Clang.

**Adopt:** call it on your own targets only, never third-party ones, one target at a time once it builds
clean. MSVC: `/W4 /WX` (`COMPILE_WARNING_AS_ERROR` adds `/WX`).
