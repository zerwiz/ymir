#!/usr/bin/env python3
"""hodd_read.py — the hoard's values into a Python process, never onto its output (P-0105).

`bin/vault/hodd.sh` prints no value. It writes `export NAME=<quoted>` lines into a file
we name; this reads that file from a private temp dir and removes it at once.

    read_env(file)        {NAME: value}, {} when the door refuses
    read_key(name, file)  one value, "" when it is not there

A door that cannot be run raises OSError or subprocess.SubprocessError.
"""

import os
import shlex
import subprocess
import tempfile

DOOR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "hodd.sh")


def read_env(file="secrets/platform.env", *, door=None, env=None, timeout=60):
    with tempfile.TemporaryDirectory(prefix="hodd-") as tmp:
        out = os.path.join(tmp, "env")
        done = subprocess.run(
            ["bash", str(door or DOOR), "emit", str(file), "--out", out],
            capture_output=True, env=None if env is None else dict(env), timeout=timeout, check=False,
        )
        if done.returncode != 0:
            return {}
        try:
            with open(out, "rb") as fh:
                text = fh.read().decode("utf-8", "replace")
        except FileNotFoundError:
            return {}
    values = {}
    try:
        for word in shlex.split(text, comments=False):
            name, eq, value = word.partition("=")
            if eq:
                values[name] = value
    except ValueError:
        return {}
    return values


def read_key(name, file="secrets/platform.env", **kwargs):
    return read_env(file, **kwargs).get(name, "")
