"""The arm is held, and pi's extensions have one home. Both are asked of the door that owns the fact."""
from __future__ import annotations

from conftest import make_tree, write
from ymir import doctor


def arm_door(tree, body):
    write(tree / "bin" / "voice" / "rodd-arm.sh", f"#!/usr/bin/env bash\n{body}\n", 0o755)


def valknut(tree, body):
    write(tree / "bin" / "seat" / "valknut-load.sh", f"#!/usr/bin/env bash\n{body}\n", 0o755)


def test_a_held_arm_is_ok(tmp_path, seat):
    arm_door(tmp_path / "tree", """[ "$1" = who ] && printf 'helm[1]{seat,role}:\\n  "kvasir","forge"\\n'""")
    [row] = doctor.check_arm(seat())
    assert row.status == "OK", row.detail
    assert "kvasir" in row.detail


def test_no_arm_is_a_fail(tmp_path, seat):
    arm_door(tmp_path / "tree", "echo 'no arm is held'; echo 'rodd-arm: lease is stale' >&2; exit 3")
    [row] = doctor.check_arm(seat())
    assert row.status == "FAIL"
    assert "stale" in row.detail


def test_a_missing_arm_door_is_a_fail_not_a_pass(seat):
    [row] = doctor.check_arm(seat())
    assert row.status == "FAIL"
    assert "rodd-arm.sh" in row.detail


def test_the_arm_door_is_asked_of_the_pin(tmp_path, seat):
    arm_door(tmp_path / "tree", "exit 3")
    pin = make_tree(tmp_path / "pin")
    arm_door(pin, "echo 'helm:'; echo '  \"pinned\",\"x\"'")
    [row] = doctor.check_arm(seat(YMIR_RUNTIME_DIR=str(pin)))
    assert row.status == "OK" and "pinned" in row.detail


def test_one_home_green_is_ok(tmp_path, seat, user_home):
    (user_home / ".pi" / "agent").mkdir(parents=True)
    valknut(tmp_path / "tree", """[ "$1" = --check ] && echo '  valknut-load --check   PASS'""")
    [row] = doctor.check_one_home(seat())
    assert row.status == "OK", row.detail


def test_one_home_red_is_a_fail_that_names_the_finding(tmp_path, seat, user_home):
    (user_home / ".pi" / "agent").mkdir(parents=True)
    valknut(tmp_path / "tree",
            "echo '  ext.ts    DUPLICATE'; echo '  double-registered extensions    FAIL (1)'; exit 1")
    [row] = doctor.check_one_home(seat())
    assert row.status == "FAIL"
    assert "double-registered" in row.detail


def test_a_seat_without_pi_is_a_skip(tmp_path, seat):
    valknut(tmp_path / "tree", "exit 1")
    [row] = doctor.check_one_home(seat(PATH="/usr/bin/nonexistent"))
    assert row.status == "SKIP"


def test_a_door_that_hangs_is_a_fail(tmp_path, seat):
    arm_door(tmp_path / "tree", "exec sleep 5")
    [row] = doctor.check_arm(seat(YMIR_DOCTOR_TIMEOUT="0.3"))
    assert row.status == "FAIL"
    assert "did not answer" in row.detail
