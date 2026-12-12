"""The same tests over their edge cases: no rule in this example flags them."""

import math

import pytest
from hypothesis import given
from hypothesis import strategies as st

from limits import check_limit, label, set_alarm_enabled


@pytest.mark.parametrize(
    ("value", "expected"),
    [(0, True), (-0.1, False), (90, True), (300, True), (300.1, False), (1e9, False), (math.nan, False)],
)
def test_limit(value: float, expected: bool) -> None:
    assert check_limit(value) is expected


@pytest.mark.parametrize(("enabled", "text"), [(True, "on"), (False, "off")])
def test_alarm(enabled: bool, text: str) -> None:
    assert set_alarm_enabled(enabled) == text


@given(st.floats(allow_nan=True, allow_infinity=True))
def test_limit_never_raises(value: float) -> None:
    assert check_limit(value) in (True, False)


def test_label() -> None:
    assert label("spo2") == "SPO2"


# Near misses (decoys): numbers that are not inputs under test (sizes, ranges, tolerances, waits).
def test_labels_for_many_names() -> None:
    names = [f"ch{i}" for i in range(3)]
    assert len([label(n) for n in names]) == 3
