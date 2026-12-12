"""The same jobs without the banned calls. `ruff check --config ruff.toml good.py` passes."""

import json
from collections.abc import Callable
from datetime import datetime

Clock = Callable[[], datetime]


def wait_for_device(is_ready: Callable[[], bool], poll: Callable[[Callable[[], bool], float], bool]) -> bool:
    return poll(is_ready, 2.0)


def load_profile(data: bytes) -> object:
    return json.loads(data)


def stamp(clock: Clock) -> datetime:
    return clock()
