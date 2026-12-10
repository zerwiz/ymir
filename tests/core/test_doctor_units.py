"""A systemd user unit whose ExecStart names a missing file is STALE (the 2881-restart fault)."""
from __future__ import annotations

import pytest

from conftest import write
from ymir import doctor


@pytest.fixture
def units(seat, user_home, tmp_path):
    unit_dir = user_home / ".config" / "systemd" / "user"
    unit_dir.mkdir(parents=True)
    fake_bin = tmp_path / "fakebin"
    write(fake_bin / "systemctl", "#!/bin/sh\nexit 0\n", 0o755)

    def add(name: str, body: str):
        write(unit_dir / name, body)

    def run(**env):
        env.setdefault("PATH", f"{fake_bin}:/usr/bin:/bin")
        return doctor.check_units(seat(**env))

    add.run = run
    add.dir = unit_dir
    return add


def exec_unit(line: str, extra: str = "") -> str:
    return f"[Service]\n{extra}ExecStart={line}\n"


def stale(results):
    return {r.target: r.detail for r in results if r.status == "STALE"}


def test_a_script_that_moved_is_stale_and_named(units, tmp_path):
    units("gateway.service", exec_unit(f"/bin/bash {tmp_path}/gone/mcp-gateway.sh serve"))
    got = stale(units.run())
    assert "gone/mcp-gateway.sh" in got["gateway.service"]


def test_a_missing_binary_is_stale(units):
    units("x.service", exec_unit("/nowhere/at/all --flag"))
    assert "x.service" in stale(units.run())


def test_units_whose_files_exist_are_ok(units, user_home):
    write(user_home / "bin" / "run.sh", "#!/bin/sh\n", 0o755)
    units("a.service", exec_unit("%h/bin/run.sh serve"))
    units("b.service", exec_unit("-/usr/bin/env bash %h/bin/run.sh"))
    results = units.run()
    assert [r.status for r in results] == ["OK"], results
    assert "2" in results[0].detail


def test_env_wrapper_and_interpreter_flags_do_not_hide_a_missing_script(units, tmp_path):
    units("a.service", exec_unit(f"/usr/bin/env FOO=1 python3 -u {tmp_path}/missing.py --port 1"))
    assert "missing.py" in stale(units.run())["a.service"]


def test_a_relative_script_is_resolved_against_the_working_directory(units, user_home):
    write(user_home / "app" / "src" / "server.js", "")
    units("ok.service", exec_unit("/usr/bin/env node src/server.js", "WorkingDirectory=%h/app\n"))
    units("bad.service", exec_unit("/usr/bin/env node src/gone.js", "WorkingDirectory=%h/app\n"))
    assert list(stale(units.run())) == ["bad.service"]


def test_inline_commands_arguments_and_unknown_specifiers_are_not_judged(units):
    units("c.service", exec_unit("/bin/sh -c 'cd /nowhere && run'"))
    units("d@.service", exec_unit("/bin/bash /srv/%i/run.sh"))
    units("e.service", exec_unit("/bin/true --config /nowhere/config.yaml"))
    assert not stale(units.run())


def test_a_continued_line_and_a_drop_in_override_are_read(units, tmp_path):
    units("f.service", exec_unit(f"/bin/bash \\\n  {tmp_path}/cont.sh"))
    units("g.service", exec_unit("/bin/true"))
    units("g.service.d/override.conf", f"[Service]\nExecStart=\nExecStart={tmp_path}/override-bin\n")
    got = stale(units.run())
    assert "cont.sh" in got["f.service"]
    assert "override-bin" in got["g.service"]


def test_a_drop_in_that_replaces_a_broken_line_heals_the_unit(units):
    units("h.service", exec_unit("/nowhere/old"))
    units("h.service.d/override.conf", "[Service]\nExecStart=\nExecStart=/bin/true\n")
    assert not stale(units.run())


def test_a_masked_unit_is_not_stale(units):
    (units.dir / "m.service").symlink_to("/dev/null")
    assert not stale(units.run())


def test_a_host_without_systemd_is_a_clean_skip(units, tmp_path):
    units("x.service", exec_unit("/nowhere"))
    results = units.run(PATH=str(tmp_path / "empty"))
    assert [r.status for r in results] == ["SKIP"]
    assert "systemctl" in results[0].detail


# The four false alarms of the first fleet run (2026-12-10), as the units were really written.
def test_combined_shell_flags_still_mean_inline_code(units):
    units("desk.service", exec_unit("/bin/bash -lc 'bash /x/a.sh save; bash /x/b.sh check'", "WorkingDirectory=%h\n"))
    units("e.service", exec_unit("/bin/sh -ec 'exit 0'", "WorkingDirectory=%h\n"))
    assert not stale(units.run())


def test_bun_run_judges_the_file_after_the_subcommand(units, user_home):
    write(user_home / ".bun" / "bin" / "bun", "", 0o755)
    write(user_home / "app" / "server" / "index.ts", "")
    units("ok.service", exec_unit("%h/.bun/bin/bun run server/index.ts", "WorkingDirectory=%h/app\n"))
    units("gone.service", exec_unit("%h/.bun/bin/bun run server/gone.ts", "WorkingDirectory=%h/app\n"))
    got = stale(units.run())
    assert list(got) == ["gone.service"]
    assert "server/gone.ts" in got["gone.service"]


def test_a_word_that_is_not_a_file_name_is_not_judged(units, user_home):
    write(user_home / ".bun" / "bin" / "bun", "", 0o755)
    units("task.service", exec_unit("%h/.bun/bin/bun run start", "WorkingDirectory=%h\n"))
    units("loader.service", exec_unit("/usr/bin/env node --import tsx %h/.bun/bin/bun", "WorkingDirectory=%h\n"))
    assert not stale(units.run())
