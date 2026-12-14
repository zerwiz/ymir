#!/usr/bin/env python3
"""house_names.py — the house's own words, heard right and spoken right. One list: bin/voice/house-names.tsv.

  house_names.py hotwords        the words to bias the speech-to-text toward
  house_names.py heard "<text>"  put back a name the ear wrote another way
  house_names.py say "<text>"    respell names so the Piper mouth says them right
  house_names.py glossary        one sentence for the voice's own prompt

Machine names and people are private and are read from the home too: hodd/identity/heard-as.tsv.

Env: YMIR_VOICE_NAMES — another list file · YMIR_VOICE_HOME_NAMES — another private list
"""
# card:
#   id: house-names
#   does: keep the house's names right both ways: the ear's hint and fixes, the mouth's respelling
#   when: the voice hears a house name wrong; the voice mispronounces a house name; add a name to the voice
#   run: python3 bin/voice/house_names.py heard "<text>"
#   reason: no door held the house's words; voice-door and ear run the engines and read this list
#   effect: read
#   test: bin/voice/tests/test_house_names.sh
# end card
from __future__ import annotations

import os
import re
import subprocess
import sys
from functools import lru_cache
from pathlib import Path


@lru_cache(maxsize=None)
def _rows(path: str) -> tuple:
    rows = []
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        written, said, sounds, heard = (line.split("\t") + ["", "", ""])[:4]
        rows.append((written.strip(), said.strip(), sounds.strip(),
                     tuple(h.strip() for h in heard.split(",") if h.strip())))
    return tuple(rows)


@lru_cache(maxsize=None)
def _home() -> str:
    root = Path(__file__).resolve().parent.parent.parent
    done = subprocess.run(["bash", "-c", '. "$1" >/dev/null 2>&1 && ymir_home_root H >/dev/null 2>&1 && printf %s "$H"',
                           "_", str(root / "bin/vault/hoard-lib.sh")], capture_output=True, text=True, timeout=20)
    return done.stdout.strip()


def rows() -> tuple:
    """The house's public list, then the home's private one (machines and people never enter the code tree)."""
    public = os.environ.get("YMIR_VOICE_NAMES") or str(Path(__file__).resolve().with_name("house-names.tsv"))
    private = os.environ.get("YMIR_VOICE_HOME_NAMES") or os.path.join(_home() or "/nonexistent",
                                                                     "hodd/identity/heard-as.tsv")
    return _rows(public) + (_rows(private) if os.path.isfile(private) else ())


def _swap(text: str, pairs: dict) -> str:
    """Whole words only, any case, the longest spelling first, in one pass."""
    if not pairs:
        return text
    table = {k.lower(): v for k, v in pairs.items()}
    words = "|".join(re.escape(k) for k in sorted(table, key=len, reverse=True))
    return re.sub(rf"(?<![\w-])(?:{words})(?![\w-])", lambda m: table[m.group(0).lower()], text, flags=re.IGNORECASE)


def hotwords() -> str:
    """The hint. A word with a letter English has no sound for is named first and again last: once is not enough."""
    words = [row[0] for row in rows()]
    hard = [w for w in words if set(w) & set("öœ")]
    return ", ".join(hard + [w for w in words if w not in hard] + hard)


def heard(text: str) -> str:
    pairs = {}
    for written, _, _, spellings in rows():
        for spelling in spellings:
            # "wrong phrase>right phrase" fixes a homophone only inside the phrase that shows which word was meant
            wrong, _, right = spelling.partition(">")
            pairs[wrong] = right or written
    return _swap(text or "", pairs)


def say(text: str, mouth: str = "piper") -> str:
    """Names as that mouth must be given them: Piper a respelling, Kokoro the word with its own sounds."""
    pairs = {}
    for written, said, sounds, spellings in rows():
        for spelling in (written, *(s for s in spellings if ">" not in s)):
            if mouth == "kokoro" and sounds:
                pairs[spelling] = f"[{written}](/{sounds}/)"
            elif mouth == "piper" and said:
                pairs[spelling] = said
    return _swap(text or "", pairs)


def glossary() -> str:
    names = ", ".join(row[0] for row in rows() if row[0][:1].isupper())
    return (f"Names of this house, spelled exactly: {names}. 'PRs' means pull requests; a 'pin' is a Ymir release "
            "pin, so a 'pain' beside flip, release or runtime means a pin.")


def main(argv: list[str]) -> int:
    verbs = {"hotwords": (hotwords, 0), "glossary": (glossary, 0), "heard": (heard, 1), "say": (say, 1)}
    if not argv or argv[0] in ("-h", "--help") or argv[0] not in verbs or len(argv) - 1 != verbs[argv[0]][1]:
        print(__doc__.strip())
        return 0 if argv[:1] in (["-h"], ["--help"]) else 2
    print(verbs[argv[0]][0](*argv[1:]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
