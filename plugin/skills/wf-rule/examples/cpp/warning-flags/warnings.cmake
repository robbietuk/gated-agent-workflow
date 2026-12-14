# Example: strict compiler warnings for the project's own targets (cpp/warning-flags).
# include(cmake/warnings.cmake), then project_warnings(<target>) for each target you own.
# Never on third-party targets. Turn it on per target once that target builds clean.
function(project_warnings target)
  if(MSVC)
    target_compile_options(${target} PRIVATE /W4 /permissive- /w14242 /w14254 /w14263 /w14265 /w14287 /w14296)
  else()
    target_compile_options(${target} PRIVATE
      -Wall -Wextra -Wpedantic
      -Wconversion -Wsign-conversion   # lost precision and sign: a 300 mmHg limit stored in a uint8_t
      -Wshadow                         # a local hides a member or outer variable
      -Wnon-virtual-dtor -Wold-style-cast -Woverloaded-virtual
      -Wnull-dereference -Wdouble-promotion -Wformat=2 -Wimplicit-fallthrough)
  endif()
  # Warnings as errors (CMake >= 3.24); a local build can pass --compile-no-warning-as-error to explore.
  set_target_properties(${target} PROPERTIES COMPILE_WARNING_AS_ERROR ON)
  # Tools like clang-tidy need the compile database.
  set(CMAKE_EXPORT_COMPILE_COMMANDS ON PARENT_SCOPE)
endfunction()
