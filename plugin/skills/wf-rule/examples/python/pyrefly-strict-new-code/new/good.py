"""The same module, fully typed. `pyrefly check new/good.py` passes."""


def scale(value: float, factor: float) -> float:
    return value * factor


def latest(readings: list[float]) -> float:
    return readings[-1]
