# Property-based tests for parsers and limits (Python, fast)

- **Adds:** a Hypothesis test pattern: round-trip (`parse(format(x)) == x`), "never returns a non-finite
  limit", and parametrized garbage inputs. File: [`test_limits.py`](test_limits.py).
- **Layer:** fast, part of `TEST_CMD` (Hypothesis runs 100 examples by default; keep it).
- **Retro keys it answers:** `test:` / `review:` keys for parsers, validators and limits that keep
  failing on edge cases (negative, zero, empty, NaN, out of range).
- **Hazard it helps with:** a wrong alarm limit after a load, save or unit conversion.

**Agent-facing message:** Hypothesis prints the smallest failing input (`Falsifying example:
test_round_trip(value=-0.1)`). Pair it with a repo lesson: "[parsers/, validators/] Every parser gets a
round-trip property test and a parametrized invalid-input test."

**Proof:** `LIMITS_MODULE=limits_bad pytest test_limits.py` fails 3 tests (lost sign, NaN accepted,
overflow accepted); `LIMITS_MODULE=limits_good pytest test_limits.py` passes. The example-based test passes
for both, which is the point.

**Adopt:** add `hypothesis` to the dev dependencies; one property test per parser or validator a slice
touches. See also issue #38 (tests beyond the happy path).
