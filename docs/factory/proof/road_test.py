"""The road document exists and says something."""

import unittest
from pathlib import Path


class RoadDocumentTest(unittest.TestCase):
    """The proof's own document is never blank."""

    def test_road_document_is_not_empty(self):
        road = Path(__file__).resolve().with_name("road.md")
        self.assertTrue(road.is_file(), f"road.md is missing beside {__file__}")
        self.assertTrue(road.read_text(encoding="utf-8").strip(), "road.md is empty")
