#!/usr/bin/env python3
"""control_markup.py — keep a model's control markup out of what the house speaks and shows.

DeepSeek writes its tool calls in a markup of its own (DSML): `<｜DSML｜function_calls> <｜DSML｜invoke name=…>
…</｜DSML｜invoke> </｜DSML｜function_calls>`. When the provider hands such a call back as plain content instead of
a tool call, the text reaches the speech engine and the transcript: on 2026-12-15 Nanna said, and wrote,
"</DSML invoke> </DSML calls>" on a live call.

`strip(text)` removes it from a whole answer. `Stream` does the same over streamed pieces: a tag split across two
pieces is held until it can be judged, and a call block (open tag to close tag) is dropped whole, its arguments
with it. Law: a call block is never spoken. (The same rules are kept in Bilskirnir, server/src/lib/markup.ts.)
"""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("control_markup.py — keep a model's control markup out of what the house speaks and shows.")
    raise SystemExit(0)
import re

_MAX_TAG = 120                       # a control tag is short; a longer "<" is just a "<"
_BAR = "|｜"
_CONTROL = re.compile(
    r"dsml|[" + _BAR + r"]|tool[_▁ ]?(?:calls?|sep|output|outputs)|function_calls?|^/?\s*(?:invoke|parameter)\b",
    re.IGNORECASE,
)
_TAG = re.compile(r"<([^<>\n]{1,%d})>" % _MAX_TAG)
_BLOCK_OPEN = re.compile(r"function_calls|tool[_▁ ]?calls?(?:[_▁ ]?begin)?", re.IGNORECASE)


def _is_control(inner: str) -> bool:
    return bool(_CONTROL.search(inner.strip()))


def _is_block_open(inner: str) -> bool:
    s = inner.strip()
    return not s.startswith("/") and _is_control(s) and bool(_BLOCK_OPEN.search(s)) and "end" not in s.lower()


def _is_block_close(inner: str) -> bool:
    s = inner.strip()
    return _is_control(s) and bool(_BLOCK_OPEN.search(s)) and (s.startswith("/") or "end" in s.lower())


class Stream:
    """Feed pieces; `feed` returns the text that is safe to speak. `finish` returns what was held back."""

    def __init__(self) -> None:
        self.hold = ""
        self.in_block = False

    def feed(self, piece: str) -> str:
        text = self.hold + piece
        self.hold = ""
        out: list[str] = []
        i = 0
        while i < len(text):
            lt = text.find("<", i)
            if lt < 0:
                if not self.in_block:
                    out.append(text[i:])
                break
            if not self.in_block:
                out.append(text[i:lt])
            gt = text.find(">", lt)
            if gt < 0 or gt - lt > _MAX_TAG:
                if gt < 0 and len(text) - lt <= _MAX_TAG:
                    self.hold = text[lt:]          # may become a tag with the next piece
                    break
                if not self.in_block:
                    out.append("<")                 # a "<" that is only a "<"
                i = lt + 1
                continue
            inner = text[lt + 1:gt]
            if "<" in inner or "\n" in inner:
                if not self.in_block:
                    out.append("<")
                i = lt + 1
                continue
            if self.in_block:
                if _is_block_close(inner):
                    self.in_block = False
                i = gt + 1
                continue
            if _is_block_open(inner):
                self.in_block = True
            elif not _is_control(inner):
                out.append(text[lt:gt + 1])
            i = gt + 1
        return re.sub(r"[ \t]{2,}", " ", "".join(out)) if out else ""

    def finish(self) -> str:
        held, self.hold = self.hold, ""
        return "" if self.in_block else held if not _is_control(held.lstrip("<")) else ""


def strip(text: str) -> str:
    s = Stream()
    return (s.feed(text) + s.finish()).strip()


if __name__ == "__main__":
    import sys
    print(strip(sys.stdin.read()))
