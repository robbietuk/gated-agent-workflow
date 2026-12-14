"""Hands the polling helper to tests as a fixture."""

from collections.abc import Callable

import pytest

from tests.support.polling import wait_until as _wait_until


@pytest.fixture
def wait_until() -> Callable[..., None]:
    return _wait_until
