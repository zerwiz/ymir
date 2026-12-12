"""`ymir doctor`: TOON on stdout, exit 1 on any FAIL or STALE."""
from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

import pytest

from ymir import cli, doctor

ROOT = Path(__file__).resolve().parents[2]


def fake_checks(monkeypatch, *results):
    monkeypatch.setattr(doctor, "CHECKS", (lambda resolver: list(results),))


def row(status, detail="d"):
    return doctor.Result("check", "target", status, detail)


@pytest.mark.parametrize("statuses,code", [
    (["OK", "SKIP"], 0), (["OK", "FAIL"], 1), (["STALE"], 1), (["SKIP"], 0),
])
def test_exit_code(monkeypatch, capsys, statuses, code):
    fake_checks(monkeypatch, *[row(s) for s in statuses])
    assert cli.main(["doctor"]) == code


def test_output_is_toon_with_a_counted_header(monkeypatch, capsys):
    fake_checks(monkeypatch, row("OK"), row("FAIL", 'says "no"\nsecond line'))
    cli.main(["doctor"])
    lines = capsys.readouterr().out.splitlines()
    assert lines[0] == "doctor[2]{check,target,status,detail}:"
    assert lines[1] == '  "check","target","OK","d"'
    assert lines[2] == '  "check","target","FAIL","says \'no\' second line"'
    assert lines[3] == "verdict: FAIL — 1 failing of 2"


def test_a_check_that_crashes_is_a_fail_row_and_the_rest_still_run(monkeypatch, capsys):
    def boom(resolver):
        raise RuntimeError("kaboom")

    monkeypatch.setattr(doctor, "CHECKS", (boom, lambda resolver: [row("OK")]))
    assert cli.main(["doctor"]) == 1
    out = capsys.readouterr().out
    assert "kaboom" in out and '"OK"' in out


def test_no_verb_is_usage_exit_2(capsys):
    assert cli.main([]) == 2


@pytest.mark.parametrize("words", [
    ["sessions"], ["work"], ["projects"], ["landing"], ["hermes"], ["wait-worker"], ["doctor", "hermes"],
])
def test_every_verb_the_pages_name_answers_help(tmp_path, words):
    done = subprocess.run([str(ROOT / "bin" / "ymir"), *words, "--help"], cwd=tmp_path,
                          capture_output=True, text=True, env=dict(os.environ), timeout=300)
    assert done.returncode == 0, done.stderr
    assert "usage" in done.stdout.lower() or words[0] in done.stdout


def test_the_shim_finds_uv_in_its_own_install_road(tmp_path):
    local = tmp_path / ".local" / "bin"
    local.mkdir(parents=True)
    (local / "uv").write_text("#!/bin/sh\necho found\n")
    (local / "uv").chmod(0o755)
    done = subprocess.run([str(ROOT / "bin" / "ymir")], capture_output=True, text=True,
                          env={"HOME": str(tmp_path), "PATH": "/usr/bin/false-dir:/bin"}, timeout=30)
    assert done.stdout.strip() == "found" or Path("/bin/uv").exists(), done.stderr


def test_the_engine_still_imports_beside_the_core():
    import ymir_runtime

    assert callable(ymir_runtime.seat)


@pytest.mark.parametrize("command", [
    [sys.executable, "-m", "ymir", "--help"],
    [str(ROOT / "bin" / "ymir"), "--help"],
])
def test_the_doors_answer_help_from_any_directory(tmp_path, command):
    done = subprocess.run(command, cwd=tmp_path, capture_output=True, text=True,
                          env=dict(os.environ), timeout=300)
    assert done.returncode == 0, done.stderr
    assert "doctor" in done.stdout


def test_the_shim_carries_no_logic():
    code = [line for line in (ROOT / "bin" / "ymir").read_text().splitlines()
            if line.strip() and not line.startswith("#")]
    assert len(code) == 1 and code[0].startswith("exec ")
