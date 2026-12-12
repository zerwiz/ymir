"""The one subprocess helper (plan 318 §2): always a timeout, stderr kept, nothing swallowed."""
from __future__ import annotations

import os
import signal
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Mapping, Sequence


@dataclass(frozen=True)
class Done:
    code: int | None  # None: it never answered (timeout) or never started
    out: str
    err: str


def run(argv: Sequence[str], *, env: Mapping[str, str], timeout: float, cwd: Path | None = None,
        input: str | None = None) -> Done:
    try:
        child = subprocess.Popen(
            list(argv), env=dict(env), cwd=cwd, stdin=subprocess.DEVNULL if input is None else subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE, text=True, errors="replace", start_new_session=True,
        )
    except OSError as error:
        return Done(None, "", f"{argv[0]} could not start: {error}")
    try:
        out, err = child.communicate(input, timeout=timeout)
    except subprocess.TimeoutExpired:
        # the whole group: a door that forked would otherwise hold the pipes open
        try:
            os.killpg(child.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        child.communicate()
        return Done(None, "", f"did not answer in {timeout:g}s")
    return Done(child.returncode, out, err)


def passthrough(argv: Sequence[str], env: Mapping[str, str]) -> int:
    """Become the door: its output, its exit code, its signals. No timeout — `sessions serve` runs for days."""
    try:
        os.execvpe(argv[0], list(argv), dict(env))
    except OSError as error:
        print(f"ymir: {argv[0]} could not start: {error}")
    return 1
