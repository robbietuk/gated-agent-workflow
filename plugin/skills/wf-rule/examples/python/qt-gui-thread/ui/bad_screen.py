"""Flagged by py-no-blocking-on-gui-thread: the slot blocks the GUI thread."""

import time

import requests


class TrendScreen:
    def on_refresh_clicked(self) -> None:
        data = requests.get(self.url, timeout=5).json()
        time.sleep(0.5)
        self.plot(data)
