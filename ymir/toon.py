"""TOON tables, the house's machine-readable shape: `name[N]{fields}:` then one quoted row each."""
from __future__ import annotations

from typing import Iterable, Sequence


def _cell(value: object) -> str:
    return '"' + " ".join(str(value).replace('"', "'").split()) + '"'


def table(name: str, fields: Sequence[str], rows: Iterable[Sequence[object]]) -> str:
    rows = list(rows)
    lines = [f"{name}[{len(rows)}]{{{','.join(fields)}}}:"]
    lines += ["  " + ",".join(_cell(value) for value in row) for row in rows]
    return "\n".join(lines)
