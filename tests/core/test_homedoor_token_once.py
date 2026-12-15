"""One pass keeps one door header, so the vault is decrypted once, not once per request (P-0030)."""
from __future__ import annotations

from ymir.homedoor import client


def test_ward_header_asks_the_ward_once_for_a_whole_pass(tmp_path):
    ward = tmp_path / "bin" / "ward" / "door_ward.py"
    ward.parent.mkdir(parents=True, exist_ok=True)
    calls = tmp_path / "calls"
    ward.write_text(
        "#!/usr/bin/env python3\n"
        "import pathlib, sys\n"
        f"pathlib.Path({str(calls)!r}).open('a').write(' '.join(sys.argv) + '\\n')\n"
        "print('Bearer fixture-token')\n"
    )
    header = client.ward_header(tmp_path)
    assert header() == "Bearer fixture-token"
    assert header() == "Bearer fixture-token"
    assert header() == "Bearer fixture-token"
    assert len(calls.read_text().splitlines()) == 1
