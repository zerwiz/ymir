#!/usr/bin/env python3
"""The cloth's text colours are read: every token meant for words meets WCAG AA on every canvas it is drawn on.

Reads midgard/design-system/tokens.css itself (no copy of a value lives here) and measures each text token against
the stone (bg-0..bg-3, bg-sunk) and the danger, warn and accent washes laid over bg-0..bg-2, alpha-composited as the
browser draws them. The marks that are not words (--ymir-text-3, --ymir-danger) are measured too, so the test says
plainly that they fail as text and must stay borders, glyphs and rules.

Run: python3 tests/test_cloth_contrast.py
"""
import re
import sys
import unittest
from pathlib import Path

TOKENS = Path(__file__).resolve().parents[1] / "midgard" / "design-system" / "tokens.css"
# words, anywhere: on the stone and on every wash
TEXT = ["--ymir-text-0", "--ymir-text-1", "--ymir-text-quiet", "--ymir-danger-text",
        "--ymir-cyan-1", "--ymir-ok", "--ymir-warn"]
# words on the stone only: --ymir-text-2 / --ymir-info (#9a8f75) are 4.42:1 on a bronze wash over bg-2
TEXT_ON_STONE = ["--ymir-text-2", "--ymir-info"]
MARKS = ["--ymir-text-3", "--ymir-danger"]                            # marks only: measured, expected to fail as text
CANVAS = ["--ymir-bg-0", "--ymir-bg-1", "--ymir-bg-2", "--ymir-bg-3", "--ymir-bg-sunk"]
WASHES = ["--ymir-danger-dim", "--ymir-warn-dim", "--ymir-accent-wash"]
AA = 4.5


def tokens() -> dict:
    css = re.sub(r"/\*.*?\*/", "", TOKENS.read_text(encoding="utf-8"), flags=re.S)
    root = css[css.index(":root"):css.index("}", css.index(":root"))]
    found = dict(re.findall(r"(--ymir-[\w-]+)\s*:\s*([^;]+);", root))
    return {k: v.strip() for k, v in found.items()}


def rgba(value: str, t: dict):
    value = value.strip()
    m = re.fullmatch(r"var\((--ymir-[\w-]+)\)", value)
    if m:
        return rgba(t[m.group(1)], t)
    m = re.fullmatch(r"#([0-9a-fA-F]{6})", value)
    if m:
        h = m.group(1)
        return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (1.0,)
    m = re.fullmatch(r"rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+))?\s*\)", value)
    if m:
        return (float(m.group(1)), float(m.group(2)), float(m.group(3)), float(m.group(4) or 1))
    raise ValueError(f"not a colour: {value}")


def over(top, below):
    a = top[3]
    return tuple(a * x + (1 - a) * y for x, y in zip(top[:3], below[:3])) + (1.0,)


def luminance(c):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch(c[0]) + 0.7152 * ch(c[1]) + 0.0722 * ch(c[2])


def ratio(fg, bg):
    a, b = luminance(fg), luminance(bg)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)


def grounds(t):
    out = {name: rgba(t[name], t) for name in CANVAS}
    for wash in WASHES:
        for base in CANVAS[:3]:
            out[f"{wash} over {base}"] = over(rgba(t[wash], t), rgba(t[base], t))
    return out


class ClothContrast(unittest.TestCase):
    def test_every_text_token_meets_aa_everywhere(self):
        t = tokens()
        g = grounds(t)
        for name in TEXT + TEXT_ON_STONE:
            for where, bg in g.items():
                if name in TEXT_ON_STONE and where not in CANVAS:
                    continue
                fg = over(rgba(t[name], t), bg)          # a translucent bone is drawn over its own ground
                self.assertGreaterEqual(round(ratio(fg, bg), 2), AA, f"{name} on {where}: {ratio(fg, bg):.2f}:1")

    def test_the_marks_are_not_text(self):
        t = tokens()
        worst = {name: min(ratio(rgba(t[name], t), bg) for bg in grounds(t).values()) for name in MARKS}
        for name, r in worst.items():
            self.assertLess(r, AA, f"{name} now passes AA ({r:.2f}:1): it may be used for words; update this test")

    def test_the_text_safe_tokens_exist(self):
        t = tokens()
        for name in ("--ymir-danger-text", "--ymir-text-quiet"):
            self.assertIn(name, t)
        css = TOKENS.read_text(encoding="utf-8")
        self.assertRegex(css, r"\.status-danger\s*\{\s*color:\s*var\(--ymir-danger-text\)")


if __name__ == "__main__":
    t = tokens()
    for name in TEXT + TEXT_ON_STONE + MARKS:
        w = min(((ratio(over(rgba(t[name], t), bg), bg), where) for where, bg in grounds(t).items()))
        print(f"{name:22} worst {w[0]:.2f}:1 on {w[1]}")
    sys.exit(0 if unittest.main(argv=[sys.argv[0]], exit=False).result.wasSuccessful() else 1)
