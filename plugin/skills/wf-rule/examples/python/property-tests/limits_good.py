"""The fixed parser: keeps the sign and refuses what is not a finite number."""

import math


def parse_limit(text: str) -> float:
    value = float(text.strip())
    if not math.isfinite(value):
        raise ValueError(f"alarm limit must be a finite number, got {text!r}")
    return value


def format_limit(value: float) -> str:
    return f"{value:.1f}"
