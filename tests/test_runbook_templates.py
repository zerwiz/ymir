#!/usr/bin/env python3
"""The ten public runbook templates (plan 362): each is there, has the five parts, and names only doors that exist."""
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SHELF = ROOT / "docs" / "runbooks" / "templates"
NAMES = ["deployment", "disaster-recovery", "email", "fleet-messaging", "meeting", "npm-publish", "ops-tasks",
         "pr-sweep", "retiring-agents", "supervisor-and-sweeps"]
PARTS = ["## When to use", "## Before you start", "## Steps", "## Check it worked", "## If it fails"]


class RunbookTemplates(unittest.TestCase):
    def test_the_ten_are_on_the_shelf_and_listed(self):
        self.assertEqual(sorted(p.stem for p in SHELF.glob("*.md") if p.stem != "README"), NAMES)
        index = (SHELF / "README.md").read_text()
        for n in NAMES:
            self.assertIn(f"({n}.md)", index)

    def test_each_has_the_parts_and_names_only_real_doors(self):
        for n in NAMES:
            text = (SHELF / f"{n}.md").read_text()
            for part in PARTS:
                self.assertIn(part, text, f"{n}: {part}")
            for door in re.findall(r"(?:bin|systems|scripts)/[\w./-]+\.(?:sh|py)", text):
                self.assertTrue((ROOT / door).is_file(), f"{n}: {door} is not in the tree")


if __name__ == "__main__":
    unittest.main()
