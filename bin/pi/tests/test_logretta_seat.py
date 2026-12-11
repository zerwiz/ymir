#!/usr/bin/env python3
"""A council seat can read, obeys the stack's timeout and budget, and runs in the pane it is given."""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
SEAT = ROOT / "bin" / "pi" / "logretta_seat.py"

# A stand-in pi: records its argv and stdin, then speaks the JSON events the real one speaks.
STUB = """#!/usr/bin/env python3
import json, os, sys, time
open(os.environ["STUB_LOG"], "w").write(json.dumps({"argv": sys.argv[1:], "stdin": sys.stdin.read()}))
time.sleep(float(os.environ.get("STUB_SLEEP", "0")))
def say(**event): print(json.dumps(event), flush=True)
say(type="message_update", assistantMessageEvent={"type": "text_delta", "delta": "let me look"})
say(type="message_end")
say(type="tool_execution_start", toolName="read", args={"path": "x"})
say(type="message_update", assistantMessageEvent={"type": "text_delta", "delta": os.environ.get("STUB_SAY", "FOUND")})
say(type="message_end")
"""


@pytest.fixture
def seat(tmp_path):
    stub = tmp_path / "pi"
    stub.write_text(STUB)
    stub.chmod(0o755)
    env = dict(os.environ, LOGRETTA_PI=str(stub), STUB_LOG=str(tmp_path / "log"),
               PATH=f"{tmp_path}{os.pathsep}{os.environ['PATH']}")

    def ask(*flags, prompt="what is in x?", **extra):
        return subprocess.run(
            [sys.executable, str(SEAT), "ask", "--seat", "mimir", "--model", "a/b",
             "--sitting", str(tmp_path / "sitting"), *flags],
            input=prompt, capture_output=True, text=True, env={**env, **extra}, timeout=60)

    return ask


def test_the_seat_gets_read_tools_only_and_the_prompt_on_stdin(seat, tmp_path):
    done = seat()
    assert done.returncode == 0, done.stderr
    assert done.stdout == "FOUND\n"  # the report, not the working before the read
    call = json.loads((tmp_path / "log").read_text())
    assert call["argv"][call["argv"].index("--tools") + 1] == "read,grep,find,ls"
    assert "--no-tools" not in call["argv"]
    assert call["stdin"] == "what is in x?"
    assert "→ read" in done.stderr


def test_the_timeout_is_the_one_given(seat):
    done = seat("--timeout", "1", STUB_SLEEP="30")
    assert done.returncode == 1
    assert "timed out after 1s" in done.stderr


def test_the_sitting_budget_cuts_loudly_then_refuses(seat):
    first = seat("--max-chars", "10", STUB_SAY="y" * 50)
    assert first.returncode == 0 and "BUDGET" in first.stdout and "y" * 11 not in first.stdout
    second = seat("--max-chars", "10")
    assert second.returncode == 6 and "BUDGET" in second.stderr


def test_the_chair_has_its_own_allowance(seat):
    """The fault judged on PR #1044: the chair's ask exited 6 after the seats spent 4000 of 4000."""
    # the seats spend the sitting's whole allowance ...
    spent = seat("--max-chars", "10", STUB_SAY="y" * 50)
    assert spent.returncode == 0 and "BUDGET" in spent.stdout
    refused = seat("--max-chars", "10")
    assert refused.returncode == 6
    assert "seats allowance" in refused.stderr

    # ... and the chair is NOT refused by what the seats spent
    division = seat("--max-chars", "10", "--allowance", "chair", STUB_SAY="y" * 50)
    assert division.returncode == 0, division.stderr
    assert division.stdout.startswith("y")
    assert "for the chair allowance" in division.stdout

    # its own allowance is spent in its turn, and its refusal names whose budget ran out
    verdict = seat("--max-chars", "10", "--allowance", "chair")
    assert verdict.returncode == 6
    assert "chair allowance" in verdict.stderr


def test_with_a_pane_the_run_is_typed_into_that_pane(seat, tmp_path):
    herdr = tmp_path / "herdr"
    # stands in for `herdr pane run <pane> <command>`: note the pane, then run the command as its shell would
    herdr.write_text('#!/bin/sh\necho "$3" > "$STUB_LOG.pane"\nsh -c "$4" >"$STUB_LOG.screen" 2>&1 &\n')
    herdr.chmod(0o755)
    done = seat("--pane", "w9:p2")
    assert done.returncode == 0, done.stderr
    assert done.stdout == "FOUND\n"
    assert (tmp_path / "log.pane").read_text().strip() == "w9:p2"
    assert "→ read" in (tmp_path / "log.screen").read_text()
