#!/usr/bin/env python3
"""test_governor_cap_note.py — a hot machine's verdict names its CPU power cap and the live watts.

The governor used to say "CPU at 91 °C (limit 90 °C)" and, for work it could not pause, "hand over". On a laptop
part left at its firmware limit the cause is the cap, so the reason now ends with the cap, the watts, the home's
value and whether the limit is above it. Every case runs on a fixture measurement and a throwaway home; nothing real
is read and no machine is named in the repository (the host names below are fixtures).

  · the measurement reports the package's limits and the live watts from a fake sysfs, and skips the MMIO view
  · a hot machine whose limit is above the home's value is told to run the door
  · a hot machine already at the home's value is told the heat is the load
  · a machine with no home value is told to set one; a machine with no writable limit says so
  · a machine that reported no cap (an older release) gets the old reason, unchanged
  · the running-work (strain) reason carries the same note
"""
import json
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import room  # noqa: E402

ROW = {"builders": 4}


def hot(cap, host="alpha", temp=91.0):
    m = {"host": host, "cores": 16, "load": {"1m": 1.0, "5m": 1.0, "15m": 1.0}, "temp_c": temp,
         "memory": {"available_pct": 80, "available_mb": 8000, "total_mb": 16000}, "swap": None, "gpus": []}
    if cap is not False:
        m["power_cap"] = cap
    return m


class CapNote(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.home, "config"))
        with open(os.path.join(self.home, "config", "power-cap.yaml"), "w") as fh:
            fh.write("hosts:\n  alpha:\n    pl1_w: 35\n    pl2_w: 50\n  beta: { pl1_w: 15, pl2_w: 20 }\n")
        room.set_home(self.home)

    def tearDown(self):
        room.set_home(None)

    def reason(self, m):
        state, reasons, _ = room.judge(m, ROW)
        self.assertEqual(state, "hold")
        return next(r for r in reasons if r.startswith("CPU at"))

    def test_limit_above_the_home_value(self):
        r = self.reason(hot({"pl1_w": 85.0, "pl2_w": 130.0, "watts": 78.0}))
        self.assertIn("CPU at 91 °C (limit 90 °C)", r)
        self.assertIn("capped at 85 / 130 W, drawing 78 W live", r)
        self.assertIn("the home holds 35 / 50 W, so the limit is above it", r)
        self.assertIn("bin/fleet/power-cap.sh install", r)

    def test_limit_already_the_home_value(self):
        r = self.reason(hot({"pl1_w": 35.0, "pl2_w": 50.0, "watts": 33.0}))
        self.assertIn("that is the home's 35 / 50 W, so the heat is the load", r)
        self.assertNotIn("above it", r)

    def test_no_home_value_for_the_machine(self):
        r = self.reason(hot({"pl1_w": 85.0, "pl2_w": 130.0, "watts": 70.0}, host="gamma"))
        self.assertIn("the home holds no cap for this machine", r)

    def test_flow_form_in_the_home(self):
        r = self.reason(hot({"pl1_w": 28.0, "pl2_w": 64.0, "watts": 20.0}, host="beta"))
        self.assertIn("the home holds 15 / 20 W, so the limit is above it", r)

    def test_no_writable_limit(self):
        r = self.reason(hot({"pl1_w": None, "pl2_w": None, "watts": 41.0}))
        self.assertIn("exposes no CPU power limit to set, drawing 41 W live; the heat is the load", r)

    def test_an_older_release_keeps_the_old_reason(self):
        r = self.reason(hot(False))
        self.assertEqual(r, "CPU at 91 °C (limit 90 °C)")

    def test_no_live_watts_is_not_zero(self):
        r = self.reason(hot({"pl1_w": 85.0, "pl2_w": 130.0, "watts": None}))
        self.assertNotIn("drawing", r)

    def test_strain_names_the_cap_for_running_work(self):
        why, _ = room.strain(hot({"pl1_w": 85.0, "pl2_w": 130.0, "watts": 78.0}), ROW)
        cpu = next(w for w in why if w.startswith("CPU at"))
        self.assertIn("the limit is above it", cpu)


class Measurement(unittest.TestCase):
    def test_measure_reads_the_package_and_skips_the_mmio_view(self):
        sys_root = tempfile.mkdtemp()
        base = os.path.join(sys_root, "class", "powercap")

        def zone(name, label, pl1, pl2, energy):
            d = os.path.join(base, name)
            os.makedirs(d)
            for f, v in (("name", label), ("constraint_0_name", "long_term"), ("constraint_0_power_limit_uw", pl1),
                         ("constraint_1_name", "short_term"), ("constraint_1_power_limit_uw", pl2)):
                open(os.path.join(d, f), "w").write(v)
            if energy is not None:
                open(os.path.join(d, "energy_uj"), "w").write(energy)
            return d

        zone("intel-rapl-mmio:0", "package-0", "48000000", "130000000", None)
        real = zone("intel-rapl:0", "package-0", "35000000", "50000000", "1000000")
        # the bump lands mid-window: well after the measurer has read its first counter (a loaded seat can take
        # over 50 ms just to start python), and well before the window closes
        env = dict(os.environ, ROOM_SYS=sys_root, ROOM_SAMPLE_S="0.1", ROOM_SWAP_WINDOW_S="1.2")
        proc = subprocess.Popen([sys.executable, "-I", os.path.join(HERE, "..", "room_measure.py")],
                                stdout=subprocess.PIPE, text=True, env=env)
        import time
        time.sleep(0.6)
        open(os.path.join(real, "energy_uj"), "w").write("2000000")  # +1 J inside the window
        out, _ = proc.communicate(timeout=30)
        cap = json.loads(out)["power_cap"]
        self.assertEqual((cap["pl1_w"], cap["pl2_w"]), (35.0, 50.0))
        self.assertIsNotNone(cap["watts"])
        self.assertGreater(cap["watts"], 0)

    def test_a_machine_without_powercap_reports_none(self):
        sys_root = tempfile.mkdtemp()
        env = dict(os.environ, ROOM_SYS=sys_root, ROOM_SAMPLE_S="0.1", ROOM_SWAP_WINDOW_S="0.1")
        out = subprocess.run([sys.executable, "-I", os.path.join(HERE, "..", "room_measure.py")],
                             capture_output=True, text=True, env=env, timeout=30).stdout
        self.assertIsNone(json.loads(out)["power_cap"])


if __name__ == "__main__":
    unittest.main()
