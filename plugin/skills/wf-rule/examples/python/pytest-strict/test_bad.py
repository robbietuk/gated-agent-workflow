"""`pytest -c pytest.ini test_bad.py` fails twice: a warning, and an xfail test that passes."""

import warnings

import pytest


def test_warning_is_an_error() -> None:
    warnings.warn("use read_v2()", DeprecationWarning, stacklevel=1)


@pytest.mark.xfail(reason="bug 123")
def test_bug_was_fixed_long_ago() -> None:
    assert 1 + 1 == 2
