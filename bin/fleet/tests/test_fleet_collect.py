#!/usr/bin/env python3
"""test_fleet_collect.py — every seat holds a capability record for every online seat (queue row 1.15).

The fleet tick and `ymir fleet collect` run against a throwaway home and a fake `ssh`, so no real machine is
touched. `machine-record.sh show` is the proof: it must list this seat and each seat that answers.
"""
import json, os, subprocess, sys, tempfile, unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))

FAKE_SSH = r'''#!/usr/bin/env python3
import json, sys, time
sys.stdin.read()
host = next(a for a in sys.argv[1:] if "seat-" in a).split("@")[-1].split(".")[0]
if host == "seat-gone":
    print("ssh: connect to host x port 22: Connection timed out", file=sys.stderr); sys.exit(255)
if host == "seat-locked":
    print("Permission denied (publickey).", file=sys.stderr); sys.exit(255)
print(json.dumps({"host": host, "at": int(time.time()), "roles": ["dev"], "gpus": [], "harnesses": ["pi"],
                  "models": [], "disk_free_gib": 1, "unread": []}))
'''


class Collect(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        home = self.tmp.name
        os.makedirs(os.path.join(home, "hodd", "data"))
        hosts = {n: {"roles": ["dev"], "tailnet": n + ".example"} for n in ("seat-here", "seat-a", "seat-gone")}
        self.fleet = os.path.join(home, "hodd", "data", "fleet.json")
        self.hosts(hosts)
        ssh = os.path.join(home, "ssh")
        with open(ssh, "w") as fh:
            fh.write(FAKE_SSH)
        os.chmod(ssh, 0o755)
        self.env = dict(os.environ, HOME=home, YMIR_HOME=home, YMIR_STATE_DIR=os.path.join(home, "state"),
                        BROKK_STATE_OVERRIDE="", YMIR_HOARD="", YMIR_DATA_DIR="", BROKK_DATA_OVERRIDE="",
                        YMIR_FLEET_REGISTRY=self.fleet, YMIR_ROOT=ROOT, YMIR_ROAD_SSH=ssh, YMIR_SEAT="seat-here",
                        YMIR_HOST="seat-here", YMIR_RAIL_PORTS="1", LLAMA_SWAP_API_KEY="")

    def hosts(self, hosts):
        with open(self.fleet, "w") as fh:
            json.dump({"hosts": hosts}, fh)

    def run_(self, *argv):
        return subprocess.run(argv, cwd=ROOT, env=self.env, capture_output=True, text=True, timeout=300)

    def shown(self):
        out = self.run_("bash", "bin/fleet/machine-record.sh", "show").stdout
        return sorted(line.split('"')[1] for line in out.splitlines() if line.startswith("  "))

    def test_the_tick_leaves_a_record_per_online_seat(self):
        self.run_("bash", "bin/time/nornir-job-fleet-jobs.sh")
        self.assertEqual(self.shown(), ["seat-a", "seat-here"])

    def test_the_verb_says_dark_and_stays_green(self):
        r = self.run_(sys.executable, "-m", "ymir", "fleet", "collect")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn('"seat-gone","dark"', r.stdout)
        self.assertEqual(self.shown(), ["seat-a", "seat-here"])

    def test_silence_with_no_tailnet_road_does_not_turn_the_tick_red(self):
        self.hosts({"seat-here": {}, "seat-gone": {"address": "seat-gone.example"}})
        r = self.run_(sys.executable, "-m", "ymir", "fleet", "collect")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("no answer", r.stdout)

    def test_a_refused_key_is_named_not_called_dark(self):
        self.hosts({n: {"tailnet": n + ".example"} for n in ("seat-here", "seat-locked")})
        r = self.run_(sys.executable, "-m", "ymir", "fleet", "collect")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("refused", r.stdout)
        self.assertEqual(self.shown(), ["seat-here"])

    def test_a_host_marked_not_ours_is_not_asked_or_unread(self):
        self.hosts({"seat-here": {}, "seat-separate": {"address": "seat-separate.example", "ours": False}})
        r = self.run_(sys.executable, "-m", "ymir", "fleet", "collect")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertNotIn("seat-separate", r.stdout)
        self.assertEqual(self.shown(), ["seat-here"])


if __name__ == "__main__":
    unittest.main()
