#!/usr/bin/env python3
"""registry_guard — every writer of a YAML registry validates before and after the write (plan 442).

A registry that stops parsing takes every reader down with it (P-0096, P-0174). This helper parses
the file as it is BEFORE the write and the proposed text AFTER it, refuses when either does not
load, and writes atomically so a refused write leaves the old file whole.
"""
from __future__ import annotations

import os
import tempfile
from pathlib import Path

import yaml


class RegistryError(ValueError):
    """The registry would not load; the write is refused and the file is untouched."""


def validate_text(path, text: str):
    try:
        doc = yaml.safe_load(text)
    except yaml.YAMLError as why:
        raise RegistryError(f"{path} does not parse as YAML: {why}") from why
    if doc is not None and not isinstance(doc, (dict, list)):
        raise RegistryError(f"{path} does not hold a mapping or a list")
    return doc


def write_validated(path, text: str, *, parse_before: bool = True) -> None:
    file = Path(path)
    if parse_before and file.exists():
        validate_text(file, file.read_text(encoding="utf-8"))
    validate_text(file, text)
    file.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".registry-", dir=file.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
        mode = file.stat().st_mode & 0o777 if file.exists() else 0o644
        os.chmod(tmp, mode)
        os.replace(tmp, file)
    finally:
        try:
            os.unlink(tmp)
        except OSError:
            pass
