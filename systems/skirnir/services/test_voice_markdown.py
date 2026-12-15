#!/usr/bin/env python3
"""test_voice_markdown.py — the Telegram voice reply strips Markdown before it speaks (the Allfather, 2026-12-15)."""
import importlib.util
import subprocess
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("speech_text", HERE / "speech-text.py")
speech = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(speech)

RAW = """# Heading
This is **bold** and __strong__ and *italic* and _emphasis_ with `inline code`.
- first bullet
* second bullet
1. numbered item
| Name | Value |
| --- | --- |
| Alpha | 1 |
A [link text](https://example.com/page) and ![alt words](https://example.com/a.png).
```python
print("hi")
```
<!-- hidden comment -->
Extra    whitespace
"""
CLEAN = ("Heading This is bold and strong and italic and emphasis with inline code. "
         "first bullet second bullet numbered item Name Value Alpha 1 "
         "A link text and alt words. print(\"hi\") Extra whitespace")


class MarkdownSpeech(unittest.TestCase):
    def test_strips_all_markdown_syntax(self):
        self.assertEqual(speech.strip_markdown(RAW), CLEAN)

    def test_the_cli_markdown_mode_matches(self):
        done = subprocess.run([sys.executable, str(HERE / "speech-text.py"), "--markdown"],
                              input=RAW, capture_output=True, text=True, check=True)
        self.assertEqual(done.stdout, CLEAN)


if __name__ == "__main__":
    unittest.main()
