"""Property tests for the alarm-limit parser (python/property-tests).

`LIMITS_MODULE=limits_bad pytest -p no:randomly test_limits.py` fails: Hypothesis finds a negative limit.
`LIMITS_MODULE=limits_good pytest test_limits.py` passes. In a real repo, import the module directly.
"""

import importlib
import math
import os

import pytest
from hypothesis import example, given
from hypothesis import strategies as st

limits = importlib.import_module(os.environ.get("LIMITS_MODULE", "limits_good"))

# Limits as the device stores them: one decimal place, within a physical range.
stored_limits = st.integers(min_value=-5000, max_value=5000).map(lambda tenths: tenths / 10)


def test_example_based_test_misses_the_bug() -> None:
    assert limits.parse_limit("90.0") == 90.0  # passes for both modules


@given(stored_limits)
def test_round_trip(value: float) -> None:
    assert limits.parse_limit(limits.format_limit(value)) == value


@given(st.text())
@example("nan")
@example("inf")
def test_never_returns_a_non_finite_limit(text: str) -> None:
    try:
        value = limits.parse_limit(text)
    except ValueError:
        return
    assert math.isfinite(value)


@pytest.mark.parametrize("text", ["", "abc", "1e400"])
def test_rejects_garbage(text: str) -> None:
    with pytest.raises(ValueError, match="."):
        limits.parse_limit(text)
