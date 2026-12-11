#!/usr/bin/env python3
"""The claims checker fails on a planted missing path, in each way a page can name one."""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

DOOR = Path(__file__).resolve().parents[1] / "checks" / "readme-claims.sh"


class Claims(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.write("bin/real.sh", "")
        self.write("systems/a/one.sh", "")
        self.write("config/mine.yaml.example", "")

    def write(self, path, text):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)

    def run_over(self, row):
        self.write("docs/features/_catalogue/entries/00-001-x.md", f"---\nsection: x\n---\n| X | {row} |\n")
        env = {**os.environ, "YMIR_CLAIMS_ROOT": str(self.root)}
        return subprocess.run(["bash", str(DOOR), "--catalogue"], capture_output=True, text=True, env=env)

    def test_true_claims_pass(self):
        done = self.run_over("`bin/real.sh status` · `config/mine.yaml` · `systems/a/one.{sh}` · `bin/<name>.sh`")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)

    def test_a_planted_missing_path_fails(self):
        planted = {
            "alone": ("`bin/planted.sh`", "bin/planted.sh"),
            "with arguments": ("`bash bin/planted.sh status`", "bin/planted.sh"),
            "under systems/": ("`systems/a/planted.sh`", "systems/a/planted.sh"),
            "in a brace list": ("`systems/a/{one,planted}.sh`", "systems/a/planted.sh"),
            "as a link": ("[how-to](docs/features/planted.md)", "docs/features/planted.md"),
            "with a line number": ("`bin/planted.sh:12`", "bin/planted.sh"),
        }
        for how, (row, path) in planted.items():
            with self.subTest(how):
                done = self.run_over(row)
                self.assertEqual(done.returncode, 1, done.stdout)
                self.assertIn(f'"MISSING PATH","{path}"', done.stdout)

    def test_a_written_waiver_passes(self):
        self.assertEqual(self.run_over("`bin/planted.sh` <!-- stale-ok: quoted -->").returncode, 0)

    def test_no_catalogue_is_not_a_pass(self):
        env = {**os.environ, "YMIR_CLAIMS_ROOT": str(self.root)}
        done = subprocess.run(["bash", str(DOOR), "--catalogue"], capture_output=True, text=True, env=env)
        self.assertEqual(done.returncode, 1)


if __name__ == "__main__":
    unittest.main()
