"""Happy-path-only tests: every rule in this example flags them."""

from limits import check_limit, set_alarm_enabled


def test_limit() -> None:
    assert check_limit(90) is True


def test_alarm_on() -> None:
    assert set_alarm_enabled(True) == "on"
