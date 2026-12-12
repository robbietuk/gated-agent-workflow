"""`pytest -c pytest.ini test_bad_marker.py` fails at collection: 'slwo' is not a registered marker."""

import pytest


@pytest.mark.slwo
def test_misspelt_marker() -> None:
    assert True
