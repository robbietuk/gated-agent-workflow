from monitor.device import driver


def current_spo2() -> int:
    return driver.read_spo2()
