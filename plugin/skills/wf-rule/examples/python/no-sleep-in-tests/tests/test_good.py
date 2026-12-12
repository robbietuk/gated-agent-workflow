"""Passes py-no-sleep-in-tests: the test waits for the condition, with a timeout."""


def test_reading_arrives(monitor, wait_until) -> None:
    monitor.start()
    wait_until(lambda: monitor.latest() is not None, timeout=2.0)


def test_reading_shows_on_screen(qtbot, window) -> None:
    window.monitor.start()
    qtbot.waitUntil(lambda: window.spo2_label.text() != "--", timeout=2000)
