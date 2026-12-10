#!/usr/bin/env python3
"""test_registry_derive.py — the fleet registry is derived from capability records, never typed.

`bin/fleet/registry-check.sh derive` runs the one measurer (bin/fleet/machine-record.sh) on each seat and
writes roles, state and GPU into the home's two registry files. Every case runs against a throwaway home and
a fake `ssh` that answers a record per seat, so no real machine is touched.
"""
import http.server, json, os, subprocess, tempfile, threading, unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
DOOR = os.path.join(ROOT, "bin", "fleet", "registry-check.sh")

FAKE_SSH = r'''#!/usr/bin/env python3
import json, os, sys
sys.stdin.read()
host = next(a for a in sys.argv[1:] if "seat-" in a).split("@")[-1].split(".")[0]
answers = json.load(open(os.environ["FAKE_ANSWERS"]))
a = answers.get(host, {"fail": "ssh: connect to host x port 22: Connection timed out"})
if "fail" in a:
    print(a["fail"], file=sys.stderr); sys.exit(255)
print(json.dumps(a))
'''


def probe(gpus=None, rail=None, harnesses=("pi",), pin=True):
    """A record as machine-record.sh prints it; what it could not read is named in `unread`."""
    return {"gpus": gpus or [], "rail": rail, "harnesses": list(harnesses), "pin": pin,
            "unread": (["gpus"] if gpus is None else []) + (["rail"] if rail is None else [])}


class Derive(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = self.tmp.name
        os.makedirs(os.path.join(self.home, "hodd", "data"))
        hosts = {
            "seat-big": {"roles": ["dev"], "tailnet": "seat-big.example", "state": "unknown"},
            "seat-small": {"roles": ["forge"], "tailnet": "seat-small.example", "state": "dark",
                           "dark_since": "2000-01-01"},
            "seat-heart": {"roles": ["heart"], "tailnet": "seat-heart.example", "state": "up"},
            "seat-gone": {"roles": ["dev"], "tailnet": "seat-gone.example", "state": "unknown"},
            "seat-locked": {"roles": ["dev"], "tailnet": "seat-locked.example", "state": "unknown"},
            "seat-noroad": {"roles": ["hand"], "state": "unknown"},
        }
        self.write("fleet.json", {"heart": "seat-heart", "hosts": hosts})
        self.write("fleet-models.json", {"version": 1, "seats": {
            "seat-big": {"gpu": "typed by hand", "models": {"old-model": {"ctx": 1}, "kept": {"ctx": 7}}},
            "seat-small": {"gpu": "typed by hand", "models": {"m": {"ctx": 2}}},
            "seat-gone": {"gpu": "typed by hand", "models": {"g": {"ctx": 3}}},
        }})
        self.ssh = os.path.join(self.home, "ssh")
        with open(self.ssh, "w") as fh:
            fh.write(FAKE_SSH)
        os.chmod(self.ssh, 0o755)
        self.answers = os.path.join(self.home, "answers.json")
        with open(self.answers, "w") as fh:
            json.dump({
                "seat-big": probe([{"name": "Big Card", "vram_mib": 16384}], ["kept", "new-model"]),
                "seat-small": probe([{"name": "Small Card", "vram_mib": 5120}], ["m"]),
                "seat-heart": probe(None, ["embed"]),
                "seat-locked": {"fail": "who@seat-locked: Permission denied (publickey)."},
            }, fh)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, name, doc):
        with open(os.path.join(self.home, "hodd", "data", name), "w") as fh:
            json.dump(doc, fh, indent=1)
            fh.write("\n")

    def read(self, name):
        with open(os.path.join(self.home, "hodd", "data", name)) as fh:
            return json.load(fh)

    def run_door(self, *args):
        env = dict(os.environ, YMIR_HOME=self.home, YMIR_ROAD_SSH=self.ssh, FAKE_ANSWERS=self.answers,
                   YMIR_HOST="the-runner", LLAMA_SWAP_API_KEY="",
                   YMIR_STATE_DIR=os.path.join(self.home, "state"))
        env.pop("YMIR_FLEET_REGISTRY", None)
        return subprocess.run(["bash", DOOR, "derive", *args], capture_output=True, text=True,
                              env=env, timeout=120)

    def test_without_write_it_prints_a_diff_and_touches_nothing(self):
        before = self.read("fleet.json")
        r = self.run_door()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("+++ b/hodd/data/fleet.json", r.stdout)
        self.assertEqual(before, self.read("fleet.json"))

    def test_a_big_card_that_serves_models_is_a_forge(self):
        r = self.run_door("--write")
        self.assertEqual(r.returncode, 0, r.stderr)
        row = self.read("fleet.json")["hosts"]["seat-big"]
        self.assertEqual(row["roles"], ["dev", "forge"])
        self.assertEqual(row["state"], "up")
        self.assertEqual(row["gpu"], [{"name": "Big Card", "vram_mib": 16384}])
        seat = self.read("fleet-models.json")["seats"]["seat-big"]
        self.assertEqual(seat["gpu"], "Big Card 16 GiB")
        self.assertEqual(seat["models"], {"kept": {"ctx": 7}, "new-model": {}})

    def test_a_small_card_loses_forge_and_a_full_body_is_dev(self):
        self.run_door("--write")
        row = self.read("fleet.json")["hosts"]["seat-small"]
        self.assertEqual(row["roles"], ["dev"])
        self.assertEqual(row["state"], "up")
        self.assertNotIn("dark_since", row)

    def test_the_heart_stays_the_heart(self):
        self.run_door("--write")
        self.assertEqual(self.read("fleet.json")["hosts"]["seat-heart"]["roles"], ["heart"])

    def test_a_seat_that_does_not_answer_is_dark_and_keeps_its_facts(self):
        self.run_door("--write")
        row = self.read("fleet.json")["hosts"]["seat-gone"]
        self.assertEqual(row["state"], "dark")
        self.assertEqual(row["roles"], ["dev"])
        self.assertRegex(row["dark_since"], r"^\d{4}-\d\d-\d\d$")
        seat = self.read("fleet-models.json")["seats"]["seat-gone"]
        self.assertEqual((seat["gpu"], seat["models"], seat["dark"]), ("typed by hand", {"g": {"ctx": 3}}, True))

    def test_a_refused_key_is_not_a_dark_machine(self):
        r = self.run_door("--write")
        self.assertEqual(self.read("fleet.json")["hosts"]["seat-locked"]["state"], "unknown")
        self.assertIn("seat-locked", r.stderr)
        self.assertIn("refused", r.stderr)

    def test_a_row_with_no_road_is_left_alone(self):
        self.run_door("--write")
        self.assertEqual(self.read("fleet.json")["hosts"]["seat-noroad"], {"roles": ["hand"], "state": "unknown"})

    def test_each_answer_is_kept_as_a_capability_record(self):
        self.run_door()
        store = os.path.join(self.home, "state", "fleet", "capability")
        self.assertEqual(sorted(os.listdir(store)), ["seat-big.json", "seat-heart.json", "seat-small.json"])

    def test_a_second_run_changes_nothing(self):
        self.run_door("--write")
        r = self.run_door()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.strip(), "")


class TheOneMeasurer(unittest.TestCase):
    """machine-record.sh itself, fed on stdin as it travels over ssh, against a fake card and a fake rail."""

    def test_print_reads_card_and_rail_and_writes_nothing(self):
        class Rail(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                ok = self.headers.get("Authorization") == "Bearer k"
                self.send_response(200 if ok else 401)
                self.end_headers()
                if ok:
                    self.wfile.write(json.dumps({"data": [{"id": "a-model"}]}).encode())

            def log_message(self, *a):
                pass

        srv = http.server.HTTPServer(("127.0.0.1", 0), Rail)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        with tempfile.TemporaryDirectory() as tmp:
            smi = os.path.join(tmp, "smi")
            with open(smi, "w") as fh:
                fh.write("#!/bin/sh\necho 'A Card, 4096'\n")
            os.chmod(smi, 0o755)
            with open(os.path.join(ROOT, "bin", "fleet", "machine-record.sh")) as fh:
                script = fh.read()
            for key, rail in (("k", ["a-model"]), ("wrong", None)):
                env = {"PATH": os.environ["PATH"], "HOME": tmp, "YMIR_SEAT": "seat-x", "LLAMA_SWAP_API_KEY": key,
                       "YMIR_MACHINE_NVIDIA_SMI": smi, "YMIR_RAIL_PORTS": str(srv.server_port)}
                r = subprocess.run(["bash", "-s", "--", "print"], input=script, capture_output=True,
                                   text=True, env=env, timeout=60)
                self.assertEqual(r.returncode, 0, r.stderr)
                rec = json.loads(r.stdout)
                self.assertEqual(rec["gpus"], [{"name": "A Card", "vram_mib": 4096}])
                self.assertEqual(rec["rail"], rail)
            self.assertEqual(os.listdir(tmp), ["smi"])


if __name__ == "__main__":
    unittest.main()
