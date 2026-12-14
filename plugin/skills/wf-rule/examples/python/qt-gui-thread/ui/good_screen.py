"""Passes py-no-blocking-on-gui-thread: the fetch runs on a worker, the screen updates from a signal."""

from PySide6.QtCore import QObject, QRunnable, QThreadPool, QTimer, Signal


class FetchSignals(QObject):
    done = Signal(object)


class FetchTask(QRunnable):
    def __init__(self, client, signals: FetchSignals) -> None:
        super().__init__()
        self.client = client
        self.signals = signals

    def run(self) -> None:  # runs on a pool thread, may block
        self.signals.done.emit(self.client.fetch_trend())


class TrendScreen:
    def on_refresh_clicked(self) -> None:
        signals = FetchSignals()
        signals.done.connect(self.plot)
        QThreadPool.globalInstance().start(FetchTask(self.client, signals))
        QTimer.singleShot(500, self.update_age_label)
