# Tests of numeric and bool inputs try the edge cases (Python, fast)

The worked example in [how-to-write-a-check.md](../../how-to-write-a-check.md): one check written three
ways, from simplest to smartest. Pick **one** per repo. Background: issue #38 (tests beyond the happy path).

- **Adds:** a check that flags a test calling code with a single hand-picked number (or bool) when it is not
  parametrized or a property test:
  - ast-grep rule [`py-numeric-test-not-parametrized`](../../ast-grep/rules/py-numeric-test-not-parametrized.yml)
    (syntax only: any number literal in a call in a `test_*` function);
  - Semgrep rule [`semgrep/numeric-test-not-parametrized.yml`](semgrep/numeric-test-not-parametrized.yml)
    (the same, in Semgrep's pattern syntax, with Semgrep's own `ruleid:`/`ok:` test file);
  - Pylint plugin [`pylint_plugin/numeric_param_tests.py`](pylint_plugin/numeric_param_tests.py)
    (follows the call to the function under test and reads its type hints, so it also catches
    `set_alarm_enabled(True)` and skips number arguments that are not typed `int`/`float`/`bool`).
- **Layer:** fast, `LINT_CMD`. Start each as a **warning**; make it an error once the existing tests are clean.
- **Retro keys it answers:** `review:happy-path-only`, `review:missing-edge-case` and similar code-read
  findings; bugs that escaped because only one value was tested.
- **Hazard it helps with:** a limit check that is right at 90 and wrong at 0, 300, 300.1 or NaN, which is
  where alarms live.

**Agent-facing message:** "check_limit() takes value: float, but this test tries one literal value (90).
Parametrize it over the edge cases (zero, negative, the limit, just over and under it, NaN/inf for floats,
both values for bool) with @pytest.mark.parametrize, or use a Hypothesis @given property test."

**Proof:** on `tests/test_bad.py` ast-grep and Semgrep flag `check_limit(90)`, and the Pylint plugin
flags `check_limit(90)` and `set_alarm_enabled(True)`. None of them flags `tests/test_good.py`. ast-grep
and Semgrep also pass their own rule tests. `pytest tests` passes, so the good tests are real tests.

**Adopt:** copy the one you pick. ast-grep: the rule and its test into `rules/` and `rule-tests/`.
Semgrep: the `.yml` into your Semgrep config folder (`semgrep --test` the `.py` next to it). Pylint: the
plugin into a `tools/` package on `PYTHONPATH` and `load-plugins` in `pylintrc`. Run with
`--disable=all --enable=numeric-test-not-parametrized` if you otherwise use Ruff.
