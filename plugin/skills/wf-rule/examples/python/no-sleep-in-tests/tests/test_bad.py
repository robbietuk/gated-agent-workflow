"""Flagged by py-no-sleep-in-tests: the test waits a fixed time for the worker."""

import time


def test_reading_arrives(monitor) -> None:
    monitor.start()
    time.sleep(2)
    assert monitor.latest() is not None
