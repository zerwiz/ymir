#!/usr/bin/env python3
"""The claims checker fails on a planted missing path, in each way a page can name one —
and does not fail on a CHANGE LOG entry, which records a path that has since moved."""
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

    def run_doc(self, body):
        self.write("docs/features/_catalogue/entries/00-001-x.md", f"---\nsection: x\n---\n{body}")
        env = {**os.environ, "YMIR_CLAIMS_ROOT": str(self.root)}
        return subprocess.run(["bash", str(DOOR), "--catalogue"], capture_output=True, text=True, env=env)

    def run_over(self, row):
        return self.run_doc(f"| X | {row} |\n")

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

    def test_a_change_log_entry_may_name_a_path_that_has_since_moved(self):
        done = self.run_doc(
            "| X | `bin/real.sh` |\n\n## CHANGE LOG\n\n"
            "- **2026-11-14** — its history is the git log of `bin/since-moved.sh`; entries are never rewritten (RULES/06).\n"
        )
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertNotIn("since-moved", done.stdout)

    def test_the_body_above_the_change_log_is_still_a_claim(self):
        done = self.run_doc("| X | `bin/planted.sh` |\n\n## CHANGE LOG\n\n- **2026-11-14** — written.\n")
        self.assertEqual(done.returncode, 1, done.stdout)
        self.assertIn('"MISSING PATH","bin/planted.sh"', done.stdout)

    def test_a_section_after_the_change_log_is_read_again(self):
        done = self.run_doc(
            "## CHANGE LOG\n\n- **2026-11-14** — written with `bin/since-moved.sh`.\n\n"
            "## If it does not work\n\n| `bin/planted.sh` | run it |\n"
        )
        self.assertEqual(done.returncode, 1, done.stdout)
        self.assertIn('"MISSING PATH","bin/planted.sh"', done.stdout)

    def test_a_fenced_changelog_comment_does_not_silence_the_page(self):
        done = self.run_doc(
            "## Use it\n\n```bash\n# changelog: print the recent entries\nbin/real.sh\n```\n\n"
            "| X | `bin/planted.sh` |\n"
        )
        self.assertEqual(done.returncode, 1, done.stdout)
        self.assertIn('"MISSING PATH","bin/planted.sh"', done.stdout)

    def test_a_real_change_log_after_a_fence_still_records(self):
        done = self.run_doc(
            "```\n## not a heading\n```\n\n## CHANGE LOG\n\n"
            "- **2026-11-14** — written with `bin/since-moved.sh`.\n"
        )
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertNotIn("since-moved", done.stdout)

    def test_a_fence_inside_the_change_log_does_not_close_it(self):
        done = self.run_doc(
            "## The door\n\n## CHANGE LOG\n\n```bash\n# comment\n```\n\n"
            "- **2026-11-14** — written with `bin/since-moved.sh`.\n"
        )
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertNotIn("since-moved", done.stdout)

    def test_a_nested_change_log_ends_with_its_parent_section(self):
        done = self.run_doc(
            "## The door\n\n### CHANGE LOG\n\n- **2026-11-14** — written with `bin/since-moved.sh`.\n\n"
            "## Limits\n\n`bin/planted.sh`\n"
        )
        self.assertEqual(done.returncode, 1, done.stdout)
        self.assertIn('"MISSING PATH","bin/planted.sh"', done.stdout)

    def test_no_catalogue_is_not_a_pass(self):
        env = {**os.environ, "YMIR_CLAIMS_ROOT": str(self.root)}
        done = subprocess.run(["bash", str(DOOR), "--catalogue"], capture_output=True, text=True, env=env)
        self.assertEqual(done.returncode, 1)


if __name__ == "__main__":
    unittest.main()
