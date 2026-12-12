# Bad: the screen talks to the driver directly, skipping the service that validates and alarms.
from monitor.device import driver


def spo2_text() -> str:
    return f"{driver.read_spo2()} %"
