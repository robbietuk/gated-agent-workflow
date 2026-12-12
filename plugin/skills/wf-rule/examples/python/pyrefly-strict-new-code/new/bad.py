"""New module written loosely. `pyrefly check new/bad.py` fails: unannotated, implicit and explicit Any."""

from typing import Any


def scale(value, factor: float):
    return value * factor


def latest(readings: list) -> Any:
    return readings[-1]
