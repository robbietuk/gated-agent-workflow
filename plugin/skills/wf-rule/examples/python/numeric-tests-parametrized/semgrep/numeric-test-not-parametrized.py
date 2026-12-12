# Semgrep's own rule test: each `ruleid:` line must be flagged, each `ok:` line must not.
import time

import pytest
from hypothesis import given
from hypothesis import strategies as st


def test_limit():
    # ruleid: numeric-test-not-parametrized
    assert check_limit(90) is True


@pytest.mark.slow
def test_negative():
    # ruleid: numeric-test-not-parametrized
    assert clamp(-5) == 0


@pytest.mark.slow
@pytest.mark.parametrize("value", [0, -1, 300, 301])
def test_limit_edges(value):
    # ok: numeric-test-not-parametrized
    assert check_limit(value) == (0 <= value <= 300)


@given(st.floats())
def test_never_crashes(x):
    # ok: numeric-test-not-parametrized
    clamp(x)


def test_reading_arrives(monitor):
    # ok: numeric-test-not-parametrized
    time.sleep(2)
    # ok: numeric-test-not-parametrized
    assert len(monitor.readings) > 0


def helper():
    # ok: numeric-test-not-parametrized
    return check_limit(90)
