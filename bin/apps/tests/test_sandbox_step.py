#!/usr/bin/env python3
"""The one root step for Electron's sandbox is named where the system refuses it, and nowhere else."""
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import apps  # noqa: E402

APP = {"id": "demo", "kind": "electron"}


class SandboxStep(unittest.TestCase):
    def run_step(self, knob_value: str, app: dict = APP, installed: bool = False) -> tuple[str, Path]:
        tmp = Path(tempfile.mkdtemp())
        (tmp / "knob").write_text(knob_value + "\n")
        (tmp / "apparmor.d").mkdir()
        if installed:
            (tmp / "apparmor.d" / "ymir-apps").write_text("")
        env = {"YMIR_USERNS_KNOB": str(tmp / "knob"), "YMIR_APPARMOR_DIR": str(tmp / "apparmor.d"),
               "XDG_CONFIG_HOME": str(tmp / "config"), "YMIR_APPS_HOME": str(tmp / "apps")}
        with mock.patch.dict(os.environ, env):
            return apps.sandbox_step(app), tmp

    def test_refused_names_the_command_and_renders_the_profile(self):
        step, tmp = self.run_step("1")
        self.assertIn("sudo apparmor_parser -r", step)
        profile = (tmp / "config/ymir/apparmor-ymir-apps").read_text()
        self.assertIn(f"{tmp}/apps/*/releases/*/", profile)
        self.assertIn("userns,", profile)

    def test_silent_otherwise(self):
        self.assertEqual(self.run_step("0")[0], "")
        self.assertEqual(self.run_step("1", installed=True)[0], "")
        self.assertEqual(self.run_step("1", app={"id": "svc", "kind": "service"})[0], "")


if __name__ == "__main__":
    unittest.main()
