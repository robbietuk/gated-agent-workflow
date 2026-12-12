"""`pytest -c pytest.ini test_bad.py` fails: the unit test opens a real connection."""

import socket


def fetch_firmware_version(host: str) -> str:
    with socket.create_connection((host, 80), timeout=1) as conn:
        conn.sendall(b"VERSION\n")
        return conn.recv(64).decode()


def test_firmware_version() -> None:
    assert fetch_firmware_version("192.0.2.10") == "1.2.3"
