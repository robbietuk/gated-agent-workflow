# No network in unit tests (Python, fast)

- **Adds:** pytest-socket with `--disable-socket`: any socket a unit test opens fails it. Integration
  tests opt in with `@pytest.mark.enable_socket` and run in `CI_CMD`. File: [`pytest.ini`](pytest.ini).
- **Layer:** fast, part of `TEST_CMD`.
- **Retro keys it answers:** `test:` / `ci:` failures with connection refused, timeouts, DNS errors:
  tests that pass on one machine and fail on another.
- **Hazard it helps with:** unit tests that depend on a device or server being there, so a red run means
  "the network", and real regressions hide among them.

**Agent-facing message:** `SocketBlockedError: A test tried to use socket.socket.` Pair it with a repo
lesson naming the fake to use (an injected transport, `respx`/`responses` for HTTP).

**Proof:** `pytest -c pytest.ini test_bad.py` fails with `SocketBlockedError`; `test_good.py` (injected,
faked transport) passes.

**Adopt:** add pytest-socket to the dev dependencies and the flag to `addopts`. For the clock, inject it
or use time-machine / freezegun, and ban `datetime.now` ([banned-apis](../banned-apis/)).
