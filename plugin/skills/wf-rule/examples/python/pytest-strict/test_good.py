"""`pytest -c pytest.ini test_good.py` passes."""

import pytest


@pytest.mark.slow
def test_known_marker() -> None:
    assert True


def test_no_warnings() -> None:
    assert sorted([3, 1, 2]) == [1, 2, 3]


@pytest.mark.xfail(reason="bug 123: rounding at the limit", strict=True)
def test_open_bug() -> None:
    assert round(2.675, 2) == 2.68
