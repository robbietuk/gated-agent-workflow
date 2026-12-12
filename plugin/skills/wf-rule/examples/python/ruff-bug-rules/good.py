"""The same code, written the way the rules ask.

`ruff check --config ruff.toml good.py` passes.
"""

import ast
import logging

log = logging.getLogger(__name__)


def add_reading(value: float, readings: list[float] | None = None) -> list[float]:
    readings = [] if readings is None else readings
    readings.append(value)
    return readings


class AlarmLimitError(RuntimeError):
    """The alarm limit could not be read; callers must not fall back silently."""


def read_alarm_limit(path: str) -> float:
    try:
        with open(path) as f:
            return float(f.read())
    except (OSError, ValueError) as exc:
        raise AlarmLimitError(path) from exc


def parse_setting(text: str) -> object:
    return ast.literal_eval(text)


def log_value(value: float) -> None:
    log.info("value=%s", value)
