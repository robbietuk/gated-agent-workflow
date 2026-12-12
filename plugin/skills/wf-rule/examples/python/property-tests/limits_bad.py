"""An alarm-limit parser with a bug that example tests miss: it drops the sign of a negative limit."""


def parse_limit(text: str) -> float:
    number = text.strip().lstrip("+-")
    return float(number)


def format_limit(value: float) -> str:
    return f"{value:.1f}"
