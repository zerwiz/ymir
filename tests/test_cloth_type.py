#!/usr/bin/env python3
"""The cloth's type steps climb without a gap or a tie: every step is a size and a line-height the size fits in, and
the title step sits between the 18 px heading and display; and the targets are 44 px for a finger and a compact
size for a mouse.

Reads midgard/design-system/tokens.css itself. Run: python3 tests/test_cloth_type.py
"""
import re
import unittest
from pathlib import Path

TOKENS = Path(__file__).resolve().parents[1] / "midgard" / "design-system" / "tokens.css"
FIXED = ["--ymir-s-mono-s", "--ymir-s-caption", "--ymir-s-mono-m", "--ymir-s-body", "--ymir-s-mono-l", "--ymir-s-title"]


def steps() -> dict:
    css = re.sub(r"/\*.*?\*/", "", TOKENS.read_text(encoding="utf-8"), flags=re.S)
    return {k: v.strip() for k, v in re.findall(r"(--ymir-s-[\w-]+)\s*:\s*([^;]+);", css)}


def fixed(v: str):
    m = re.fullmatch(r"([\d.]+)px\s*/\s*([\d.]+)px", v)
    return (float(m.group(1)), float(m.group(2))) if m else None


class ClothType(unittest.TestCase):
    def test_every_fixed_step_is_size_over_line_height(self):
        s = steps()
        for name in FIXED:
            self.assertIn(name, s)
            pair = fixed(s[name])
            self.assertIsNotNone(pair, f"{name}: {s[name]} is not 'Npx / Mpx'")
            self.assertGreaterEqual(pair[1], pair[0], f"{name}: the line-height is smaller than the size")

    def test_the_steps_climb_without_a_tie(self):
        s = steps()
        sizes = [fixed(s[n])[0] for n in FIXED]
        self.assertEqual(sizes, sorted(sizes), f"the steps are out of order: {dict(zip(FIXED, sizes))}")
        self.assertEqual(len(sizes), len(set(sizes)), "two steps share a size")

    def test_the_title_sits_between_heading_and_display(self):
        s = steps()
        title, heading = fixed(s["--ymir-s-title"])[0], fixed(s["--ymir-s-mono-l"])[0]
        display_min = float(re.match(r"clamp\(\s*([\d.]+)px", s["--ymir-s-display"]).group(1))
        self.assertLess(heading, title)
        self.assertLess(title, display_min)


class ClothTargets(unittest.TestCase):
    def test_targets_are_a_finger_and_a_mouse(self):
        css = TOKENS.read_text(encoding="utf-8")
        s = steps_all(css)
        self.assertEqual(s.get("--ymir-tap"), "44px", "a finger needs 44 px (WCAG 2.5.5)")
        fine = float(re.match(r"([\d.]+)px", s.get("--ymir-tap-fine", "0px")).group(1))
        self.assertGreaterEqual(fine, 24, "a mouse target under 24 px fails WCAG 2.5.8")
        self.assertLess(fine, 44)
        self.assertEqual(s.get("--ymir-target"), "var(--ymir-tap-fine)")
        self.assertRegex(re.sub(r"/\*.*?\*/", "", css, flags=re.S),
                         r"@media\s*\(pointer:\s*coarse\)\s*\{\s*:root\s*\{\s*--ymir-target:\s*var\(--ymir-tap\);")


def steps_all(css: str) -> dict:
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
    out = {}
    for k, v in re.findall(r"(--ymir-[\w-]+)\s*:\s*([^;]+);", css):
        out.setdefault(k, v.strip())       # the first declaration is the default; the media query overrides it
    return out


if __name__ == "__main__":
    unittest.main()
