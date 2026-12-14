"""The polling helper for non-Qt code: waits for a condition instead of a fixed time.

This file is the one place a test may sleep; py-no-sleep-in-tests lists it under `ignores`.
"""

import time
from collections.abc import Callable


def wait_until(condition: Callable[[], bool], timeout: float = 2.0, interval: float = 0.01) -> None:
    deadline = time.monotonic() + timeout
    while not condition():
        if time.monotonic() > deadline:
            raise AssertionError(f"condition not met within {timeout}s")
        time.sleep(interval)
