# How to write your own deterministic check

A prose rule ("always test the edge cases") is read by an agent, maybe, and forgotten later. A check is
run on every gate and answers the same way every time. When a mistake keeps coming back, try to make
it a check before you write it down as a rule or a lesson. This guide shows how, with one worked example
written three ways.

## What a check is

A **linter** reads the code without running it, matches it against patterns, and fails with a message.
It is deterministic: the same code always gives the same answer, in milliseconds, with no model in the
loop. You already run some (Ruff, clang-tidy). This guide is about writing **your own** pattern when no
built-in rule fits.

## 1. Can a built-in rule do it?

Check first, in this order. Each one is less work than a custom rule:

| Mistake | Try first |
|---|---|
| Calling an API that must not be called here | Ruff `TID251` banned-api with a message ([banned-apis](python/banned-apis/)); clang-tidy `bugprone-unsafe-functions` |
| A layer importing another | import-linter ([import-boundaries](python/import-boundaries/)) |
| A known bug shape (bare except, use after move, narrowing) | a Ruff, Pyrefly or clang-tidy rule you have not switched on yet ([ruff-bug-rules](python/ruff-bug-rules/), [clang-tidy-starter](cpp/clang-tidy-starter/)) |
| A value that should be impossible | a type (enum, `NewType`, a dataclass that checks itself) |

Only if none of these can express it, write a custom rule.

## 2. Pick the tool for a custom rule

| Tool | Write it in | Sees | Use when |
|---|---|---|---|
| **ast-grep** | YAML: code patterns plus `has` / `inside` / `not` | the syntax tree of one file | Most custom rules. Fast, many languages (Python, C++, C#, TS, …), rule tests built in. The kit's default. |
| **Semgrep** | YAML: code patterns with `...` and metavariables | the syntax tree, some data flow (taint) | The repo already uses Semgrep, or you need taint tracking ("user input reaches `eval`"). |
| **Pylint plugin** (or a clang-tidy check, a Roslyn analyzer) | Python (C++, C#) | the syntax tree **plus inference**: what a call resolves to, its type hints | The rule needs to know something about the *called* code, not only the text in front of it. |

**Keep it quiet.** A check that fires on the wrong code teaches agents to ignore it. List the
look-alikes it must not flag (here: `time.sleep(2)`, `range(3)`, `len(x) > 0`, `pytest.approx(97.5)` in a
test) in the rule's `valid:` cases before you widen it.

Rule of thumb: start with ast-grep. Move to a plugin only when the pattern needs to look across files
or at types, and say so in the rule's header.

## 3. Write it in five steps

1. **Write the bad example first**: the smallest code that shows the mistake, and a good example that
   does the same job the right way. If you cannot write the good example, it is not a rule yet.
2. **Write the pattern** to match the bad example only. Scope it with `files` / `paths` (tests only, UI
   folders only), so it never fires where the code is legitimate.
3. **Write the message for an agent that has never seen your repo:** what is wrong, why (one clause),
   and what to do instead, naming the API or the pattern. "Not allowed" alone is not a message.
4. **Prove it:** the tool's own rule tests (ast-grep `rule-tests/`, Semgrep `# ruleid:` / `# ok:`
   comments) or bad and good fixture files, run both ways.
5. **Wire it in as a warning, then an error:** add it to `LINT_CMD`, run it over the whole repo, fix or
   count the existing hits (more than about 20: a cleanup work item), then raise it to error. `/wf-rule`
   does steps 1 to 5 for you, replays the rule on this repo's history, adds it as a candidate on trial and
   commits on its own branch.

## 4. Worked example: "a test of a numeric input that is not parametrized"

**The mistake** (issue #38): tests try one hand-picked value, `assert check_limit(90)`, and never 0,
the limit, just over it, a negative or NaN. Full files: [python/numeric-tests-parametrized](python/numeric-tests-parametrized/).

**Bad and good:**
```python
def test_limit():                       # bad: one value, happy path only
    assert check_limit(90) is True

@pytest.mark.parametrize(("value", "expected"),
    [(0, True), (-0.1, False), (300, True), (300.1, False), (math.nan, False)])
def test_limit(value, expected):        # good: the edge cases, one test
    assert check_limit(value) is expected
```

### 4a. ast-grep (syntax: "a number literal in a call, in a test that is not parametrized")
```yaml
id: py-numeric-test-not-parametrized
language: python
severity: warning                       # a heuristic: warning first, error once clean
message: >-
  This test checks a numeric input with one hand-picked value ... Turn it into
  @pytest.mark.parametrize over the edge cases ... or a Hypothesis @given property test.
files: ["**/test_*.py", "**/*_test.py"]
rule:
  kind: function_definition
  has: { field: name, regex: ^test_ }
  all:
    - has:                              # the body calls something with a number literal
        stopBy: end
        kind: argument_list
        has: { any: [{ kind: integer }, { kind: float }, { kind: unary_operator, has: { any: [{ kind: integer }, { kind: float }] } }] }
        not:                            # ... that is not a helper: sleep, range, len, waitUntil, approx, ...
          inside: { kind: call, has: { field: function, regex: '(^|\.)(sleep|waitUntil|range|len|approx|...)$' } }
    - not:                              # and the test is not already data-driven
        inside: { kind: decorated_definition, has: { kind: decorator, regex: (parametrize|given|example) } }
```
`ast-grep run --lang python --pattern 'check_limit(90)' --debug-query=ast tests/test_bad.py` prints the syntax tree of a snippet, with the node kinds
(`function_definition`, `argument_list`, `integer`) to build a rule from. Test it with a
`rule-tests/<id>-test.yml` holding `valid:` and `invalid:` snippets, then `ast-grep test`.

### 4b. Semgrep (the same, in pattern syntax)
```yaml
rules:
  - id: numeric-test-not-parametrized
    languages: [python]
    severity: WARNING
    message: $TEST checks a numeric input with one hand-picked value ($N) ...
    paths: { include: ["test_*.py", "*_test.py"] }
    patterns:
      - pattern-inside: |
          def $TEST(...):
            ...
      - metavariable-regex: { metavariable: $TEST, regex: ^test_ }
      - pattern-not-inside: |
          @pytest.mark.parametrize(...)
          def $TEST(...):
            ...
      - pattern-not-inside: |
          @given(...)
          def $TEST(...):
            ...
      - pattern: $F(..., $N, ...)
      - metavariable-regex: { metavariable: $N, regex: ^-?\d+(\.\d+)?$ }
      - metavariable-regex: { metavariable: $F, regex: '^(?!(.*\.)?(sleep|waitUntil|range|len|approx|...)$)' }
```
Test: a `.py` file next to the rule with `# ruleid: numeric-test-not-parametrized` above each line that
must match and `# ok: ...` above each that must not, then `semgrep --test --metrics=off <folder>`.
Semgrep scans only files git tracks; `--metrics=off` keeps it offline.

### 4c. Pylint plugin (inference: "the called function takes an `int`/`float`/`bool`")
ast-grep and Semgrep see `check_limit(90)` but not what `check_limit` takes, so they miss
`set_alarm_enabled(True)` and flag `window.resize(800, 600)` in a test that is about something else. A
Pylint checker can follow the call:
```python
class NumericParamTestChecker(BaseChecker):
    name = "numeric-param-tests"
    msgs = {"W9901": ("%s() takes %s, but this test tries one literal value (%s). Parametrize it ...",
                      "numeric-test-not-parametrized", "Tests of numeric or boolean inputs ...")}

    def visit_functiondef(self, node):
        if not node.name.startswith("test_") or _is_data_driven(node):
            return
        for call in node.nodes_of_class(nodes.Call):
            callee = next(call.func.infer())          # astroid: what does this call resolve to?
            ...                                        # read callee's annotations; a literal passed to
                                                       # an int/float/bool parameter -> add_message
```
Full file: [numeric_param_tests.py](python/numeric-tests-parametrized/pylint_plugin/numeric_param_tests.py).
Run only this check next to Ruff:
`pylint --load-plugins=pylint_plugin.numeric_param_tests --disable=all --enable=numeric-test-not-parametrized tests/`.
Test it like any code: bad and good fixture files, and assert on the output (the kit's
`test-examples.sh` does that).

**Which to keep?** If the warnings from 4a are mostly right, keep ast-grep: one YAML file, no code. If
they are noisy, the plugin's precision is worth the Python.

## 5. More ideas that fit this shape

| Repeat finding | Check | Tool |
|---|---|---|
| A test with no `assert` (or only `assert True`) | `function_definition` named `test_*` that does not `has` an `assert_statement` or `pytest.raises` | ast-grep |
| `except` that only logs, in alarm code | `except_clause` in `alarms/**` without a `raise_statement` | ast-grep |
| A float compared with `==` in a test | `comparison_operator` with a `float` child, outside `pytest.approx` | ast-grep / Semgrep |
| A bool parameter that should be an enum (`def start(fast: bool)` in a public API) | annotation `bool` on a parameter of a function not starting with `_` | Pylint plugin, or ast-grep on the annotation |
| A setting read from config with no range check | `config.get(...)` whose result reaches a device call without a comparison | Semgrep taint mode |
| C++: a `switch` on an alarm enum with a `default:` (hides new values) | `switch_statement` over a known enum with a `default` case | ast-grep (`-Wswitch-enum` in the compiler is better if it fits) |

## 6. Where this plugs into the workflow

- `/wf-rule` turns a repeated finding into one of these checks, proven by the bad and good examples.
- `/wf-retro` lists the matching shipped examples next to each repeat offender, and prefers a check over
  a line in `.workflow/lessons.md`: a lesson is only for what no check can express.
- `/wf-audit` makes sure the tool (ast-grep, Semgrep, Pylint) is installed and in `LINT_CMD`.
