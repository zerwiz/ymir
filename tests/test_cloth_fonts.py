#!/usr/bin/env python3
"""The cloth's three faces are served from the house: fonts.css names only files that are here, in woff2, under the
families tokens.css asks for, with their licence beside them.

Run: python3 tests/test_cloth_fonts.py
"""
import re
import unittest
from pathlib import Path

DS = Path(__file__).resolve().parents[1] / "midgard" / "design-system"


class ClothFonts(unittest.TestCase):
    def setUp(self):
        self.css = (DS / "fonts.css").read_text(encoding="utf-8")
        self.tokens = (DS / "tokens.css").read_text(encoding="utf-8")

    def test_every_face_is_a_file_here(self):
        urls = re.findall(r"url\(([^)]+)\)", self.css)
        self.assertTrue(urls)
        for u in urls:
            self.assertFalse(u.startswith(("http:", "https:", "//")), f"{u}: a face fetched from elsewhere")
            f = DS / u
            self.assertTrue(f.is_file(), f"{u} is named in fonts.css but missing")
            self.assertEqual(f.read_bytes()[:4], b"wOF2", f"{u} is not woff2")

    def test_no_file_is_unnamed(self):
        named = {Path(u).name for u in re.findall(r"url\(([^)]+)\)", self.css)}
        here = {p.name for p in (DS / "fonts").glob("*.woff2")}
        self.assertEqual(here - named, set(), "a font file no @font-face names")

    def test_the_families_are_the_ones_the_tokens_ask_for(self):
        families = set(re.findall(r"font-family:\s*'([^']+)'", self.css))
        for want in ("Cormorant", "Newsreader", "IBM Plex Mono", "Noto Sans Runic"):
            self.assertIn(want, families)
            self.assertIn(f"'{want}'", self.tokens, f"tokens.css no longer asks for {want}")

    def test_the_licence_is_beside_them(self):
        ofl = (DS / "fonts" / "OFL.txt").read_text(encoding="utf-8")
        self.assertIn("SIL OPEN FONT LICENSE Version 1.1", ofl)
        for name in ("Cormorant", "Newsreader", "IBM Plex", "Noto Sans Runic"):
            self.assertIn(name, ofl)


if __name__ == "__main__":
    unittest.main()
