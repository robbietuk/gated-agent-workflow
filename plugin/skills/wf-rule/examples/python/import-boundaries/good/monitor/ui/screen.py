# Good: the screen asks the service layer.
from monitor.services import readings


def spo2_text() -> str:
    return f"{readings.current_spo2()} %"
