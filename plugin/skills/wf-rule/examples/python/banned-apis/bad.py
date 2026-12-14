"""Calls the bans in ruff.toml refuse. `ruff check --config ruff.toml bad.py` fails with TID251 and the messages."""

import pickle
import time
from datetime import datetime


def wait_for_device() -> None:
    time.sleep(2)


def load_profile(data: bytes) -> object:
    return pickle.loads(data)


def stamp() -> datetime:
    return datetime.now()
