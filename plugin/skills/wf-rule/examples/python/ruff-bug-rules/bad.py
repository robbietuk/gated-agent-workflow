"""Each function is a mistake the rules in ruff.toml catch.

`ruff check --config ruff.toml bad.py` fails with B006, BLE001, S307, T201.
"""



# B006: the default list is shared by every call
def add_reading(value: float, readings: list[float] = []) -> list[float]:
    readings.append(value)
    return readings


def read_alarm_limit(path: str) -> float | None:
    try:
        with open(path) as f:
            return float(f.read())
    except Exception:  # BLE001: a lost alarm limit is swallowed with no trace
        pass


def parse_setting(text: str) -> object:
    return eval(text)  # S307: runs whatever is in the settings file


def log_value(value: float) -> None:
    print(value)  # T201: print in library code goes nowhere useful
