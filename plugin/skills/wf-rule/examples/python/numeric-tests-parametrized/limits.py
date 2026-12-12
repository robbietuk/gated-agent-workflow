"""The code under test."""


def check_limit(value: float, high: float = 300.0) -> bool:
    return 0.0 <= value <= high


def set_alarm_enabled(enabled: bool) -> str:
    return "on" if enabled else "off"


def label(name: str) -> str:
    return name.upper()
