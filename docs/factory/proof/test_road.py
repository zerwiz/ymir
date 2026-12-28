"""Discovery shim: `unittest discover` collects only `test*.py`, so the test the errand names
(`road_test.py`) is imported here to be collected."""

from road_test import RoadDocumentTest  # noqa: F401  imported so discovery collects it
