"""`pytest -c pytest.ini test_good.py` passes: the transport is injected and faked."""

from collections.abc import Callable

Transport = Callable[[bytes], bytes]


def fetch_firmware_version(send: Transport) -> str:
    return send(b"VERSION\n").decode()


def test_firmware_version() -> None:
    sent: list[bytes] = []

    def fake_send(request: bytes) -> bytes:
        sent.append(request)
        return b"1.2.3"

    assert fetch_firmware_version(fake_send) == "1.2.3"
    assert sent == [b"VERSION\n"]
