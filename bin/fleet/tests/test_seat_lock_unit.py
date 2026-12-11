#!/usr/bin/env python3
"""Every seat that hosts a helm owns the seat-lock unit, written from the register.

The real unit writer renders it into a scratch unit dir, and the real `raise_seat_lock` of
fleet-ensure.sh runs against a stand-in systemctl. Nothing touches this machine's units.

Run: python3 -m unittest bin/fleet/tests/test_seat_lock_unit.py
"""

import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


class SeatLockUnitTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)
        (self.tmp / "pin" / ".git").mkdir(parents=True)
        self.units = self.tmp / "units"
        self.calls = self.tmp / "calls"
        self.calls.write_text("")

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def env(self, **extra: str) -> dict:
        shim = self.tmp / "shim"
        shim.mkdir(exist_ok=True)
        stub = shim / "systemctl"
        stub.write_text(
            '#!/usr/bin/env bash\n'
            f'echo "$*" >>"{self.calls}"\n'
            'case "$*" in *"show -p Transient"*) echo "${STUB_TRANSIENT:-no}" ;; esac\n'
        )
        stub.chmod(0o755)
        env = dict(os.environ)
        env.update(
            PATH=f"{shim}{os.pathsep}{env['PATH']}",
            YMIR_UNITS_SYSTEMCTL=str(stub),
            YMIR_UNIT_DIR=str(self.units),
            YMIR_RUNTIME_DIR=str(self.tmp / "pin"),
            YMIR_HOME=str(self.tmp / "home"),
            YMIR_STATE_DIR=str(self.tmp / "state"),
            YMIR_UNITS_ROLES="dev",
        )
        env.update(extra)
        return env

    def raise_seat_lock(self, roles: str, **extra: str) -> str:
        source = (ROOT / "bin" / "fleet" / "fleet-ensure.sh").read_text()
        function = re.search(r"^raise_seat_lock\(\) \{\n.*?^\}\n", source, re.S | re.M).group(0)
        script = (
            'say() { printf "%s\\n" "$*"; }\n'
            f'SCRIPT_DIR="{ROOT}/bin/fleet"\nAUTOBOOT_HOST_ROLES="{roles}"\n{function}raise_seat_lock\n'
        )
        done = subprocess.run(["bash", "-c", script], env=self.env(**extra), capture_output=True, text=True, timeout=60)
        return done.stdout + done.stderr

    def test_the_register_renders_a_holder_that_runs_from_the_pin(self) -> None:
        out = self.raise_seat_lock("dev")
        unit = self.units / "ymir-seat-lock.service"
        self.assertTrue(unit.is_file(), out)
        text = unit.read_text()
        self.assertIn(f"{self.tmp}/pin/bin/seat/lock-hold.sh", text)
        self.assertIn("Restart=always", text)
        self.assertIn("enable --now ymir-seat-lock.service", self.calls.read_text())

    def test_heart_forge_and_dev_owe_it_and_a_hand_does_not(self) -> None:
        for role in ("heart", "forge", "dev"):
            self.calls.write_text("")
            self.raise_seat_lock(role)
            self.assertIn("enable --now ymir-seat-lock.service", self.calls.read_text(), role)
        self.calls.write_text("")
        self.raise_seat_lock("hand")
        self.assertEqual(self.calls.read_text(), "")

    def test_a_transient_unit_is_stopped_before_the_written_one_starts(self) -> None:
        self.raise_seat_lock("forge", STUB_TRANSIENT="yes")
        calls = self.calls.read_text()
        stop = calls.index("stop ymir-seat-lock.service")
        self.assertLess(stop, calls.index("enable --now ymir-seat-lock.service"))


if __name__ == "__main__":
    unittest.main()
