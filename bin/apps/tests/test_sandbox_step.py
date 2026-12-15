#!/usr/bin/env python3
"""The one AppArmor profile for Electron and bwrap covers the apps home, the pin and bwrap."""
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
    def make_env(self, knob_value: str = "1") -> tuple[Path, dict]:
        tmp = Path(tempfile.mkdtemp())
        (tmp / "knob").write_text(knob_value + "\n")
        (tmp / "apparmor.d").mkdir()
        (tmp / "pin/releases/abc").mkdir(parents=True)
        (tmp / "pin/current").symlink_to("releases/abc")
        (tmp / "bwrap").write_text("")
        env = {"YMIR_USERNS_KNOB": str(tmp / "knob"), "YMIR_APPARMOR_DIR": str(tmp / "apparmor.d"),
               "XDG_CONFIG_HOME": str(tmp / "config"), "YMIR_APPS_HOME": str(tmp / "apps"),
               "YMIR_RUNTIME_DIR": str(tmp / "pin/current"), "YMIR_BWRAP_BIN": str(tmp / "bwrap"),
               "YMIR_DESK_ROLE": "dev"}  # pinned: seat_has_desk() must not read this seat's real role
        return tmp, env

    def run_step(self, knob_value: str, app: dict = APP, seated: str | None = None) -> tuple[str, Path]:
        tmp, env = self.make_env(knob_value)
        with mock.patch.dict(os.environ, env):
            if seated is not None:
                (tmp / "apparmor.d" / "ymir-apps").write_text(seated)
            return apps.sandbox_step(app), tmp

    def test_refused_names_the_command_and_renders_the_profile(self):
        step, tmp = self.run_step("1")
        self.assertIn("sudo apparmor_parser -r", step)
        profile = (tmp / "config/ymir/apparmor-ymir-apps").read_text()
        self.assertIn(f"{tmp}/apps/*/releases/*/", profile)
        self.assertIn(f"{tmp}/pin/releases/*/", profile)
        self.assertIn(f"{tmp}/bwrap", profile)
        self.assertIn("userns,", profile)

    def test_a_profile_missing_the_pin_or_bwrap_is_not_seated(self):
        tmp, env = self.make_env("1")
        old = (f"profile ymir-apps {tmp}/apps/*/releases/*/node_modules/electron/dist/electron "
               "flags=(unconfined) {\n  userns,\n}\n")
        with mock.patch.dict(os.environ, env):
            (tmp / "apparmor.d" / "ymir-apps").write_text(old)
            self.assertIn("sudo apparmor_parser -r", apps.sandbox_step(APP),
                          "an old apps-only profile must be re-seated")

    def test_silent_otherwise(self):
        self.assertEqual(self.run_step("0")[0], "")
        tmp, env = self.make_env("1")
        with mock.patch.dict(os.environ, env):
            (tmp / "apparmor.d" / "ymir-apps").write_text(apps.apparmor_text())
            self.assertEqual(apps.sandbox_step(APP), "")
            self.assertEqual(apps.sandbox_step({"id": "svc", "kind": "service"}), "")

    def test_a_headless_seat_is_not_asked_for_the_window_profile(self):
        tmp, env = self.make_env("1")
        with mock.patch.dict(os.environ, env), mock.patch.dict(os.environ, {"YMIR_DESK_ROLE": "heart"}):
            self.assertEqual(apps.sandbox_step(APP), "")
            self.assertEqual(apps.apparmor_status()["state"], "skip")

    def test_a_non_dev_role_yields_no_sandbox_step(self):
        for role in ("forge", "hand", "heart"):
            tmp, env = self.make_env("1")
            env["YMIR_DESK_ROLE"] = role
            with mock.patch.dict(os.environ, env):
                self.assertEqual(apps.sandbox_step(APP), "", role)
                self.assertEqual(apps.apparmor_status()["state"], "skip", role)

    def test_apparmor_status_reads_the_seated_profile(self):
        tmp, env = self.make_env("1")
        with mock.patch.dict(os.environ, env):
            self.assertEqual(apps.apparmor_status()["state"], "red")
            (tmp / "apparmor.d" / "ymir-apps").write_text(apps.apparmor_text())
            self.assertEqual(apps.apparmor_status()["state"], "ok")


if __name__ == "__main__":
    unittest.main()
