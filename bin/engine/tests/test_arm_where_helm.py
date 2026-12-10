#!/usr/bin/env python3
"""test_arm_where_helm.py — every seat that hosts a helm owes the arm unit, whatever its role.

The boot table (bin/engine/autoboot-lib.sh) gave `syn-watch` to heart and dev only, so a forge seat with a
helm on it had no arm unit and no lease. A seat hosts a helm when the roster in the home names a primary
for it that is not retired.
"""
import json, os, subprocess, tempfile, unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LIB = os.path.join(ROOT, "bin", "engine", "autoboot-lib.sh")

ROSTER = """seats:
  seat-forge:
    primary: someone
    status: sealed
  seat-old:
    primary: someone-else
    status: retired
  seat-hand:
    primary: a-third
    status: sealed
"""


class ArmWhereHelm(unittest.TestCase):
    def owed(self, host, roles):
        with tempfile.TemporaryDirectory() as home:
            os.makedirs(os.path.join(home, "hodd", "data"))
            os.makedirs(os.path.join(home, "hodd", "identity"))
            with open(os.path.join(home, "hodd", "data", "fleet.json"), "w") as fh:
                json.dump({"hosts": {host: {"roles": roles}}}, fh)
            with open(os.path.join(home, "hodd", "identity", "seats.yaml"), "w") as fh:
                fh.write(ROSTER)
            env = dict(os.environ, YMIR_HOME=home, YMIR_HOST=host)
            env.pop("YMIR_FLEET_REGISTRY", None)
            env.pop("SEAT_ROSTER", None)
            r = subprocess.run(["bash", "-c", '. "$1"; autoboot_owed o; printf "%s" "$o"', "-", LIB],
                               capture_output=True, text=True, env=env, timeout=60)
            self.assertEqual(r.returncode, 0, r.stderr)
            return r.stdout.split()

    def test_a_forge_seat_with_a_helm_owes_the_arm(self):
        self.assertIn("syn-watch", self.owed("seat-forge", ["forge"]))

    def test_a_forge_seat_with_no_helm_does_not(self):
        self.assertNotIn("syn-watch", self.owed("seat-nobody", ["forge"]))

    def test_a_retired_helm_is_no_helm(self):
        self.assertNotIn("syn-watch", self.owed("seat-old", ["forge"]))

    def test_a_forge_owes_the_scheduler_that_writes_its_capability_record(self):
        self.assertIn("nornir", self.owed("seat-nobody", ["forge"]))

    def test_the_arm_is_owed_once(self):
        self.assertEqual(self.owed("seat-forge", ["dev"]).count("syn-watch"), 1)

    def test_a_role_that_owes_nothing_still_owes_the_arm_for_its_helm(self):
        self.assertIn("syn-watch", self.owed("seat-hand", ["hand"]))


if __name__ == "__main__":
    unittest.main()
