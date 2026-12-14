#!/usr/bin/env python3
"""A test never reaches the operator's desktop, and a real click survives its caller.

Measured 2026-12-10: the notify proofs sent REAL toasts ("3 drafts are unwritten", "one draft",
"everything is quiet") from a worker's worktree, because the door under test ran the desktop leg with
whatever `notify-send` the seat had. The door now refuses to toast for a test or a worktree.

Nothing here can reach a desktop even when the door is broken: `notify-send` is a shim on PATH that only
logs, and every proof reads that log.

    python3 bin/notify/tests/test_toast_never_leaks.py
"""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
DOOR = ROOT / "bin/notify/open-target.sh"
SEND = ROOT / "bin/notify/send.sh"


class Case(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="toast-leak-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.log = self.tmp / "toasts.log"
        self.answer = self.tmp / "answer"
        self.answer.write_text("default")
        self.shim = self.tmp / "shim"
        self.shim.mkdir()
        # --wait prints the action the operator chose; a dismissed toast prints nothing.
        self.stub("notify-send", f'#!/bin/sh\nprintf "%s\\n" "$*" >>"{self.log}"\n'
                  f'case " $* " in *" --wait "*) sleep "${{SHIM_WAIT:-0}}"; cat "{self.answer}" ;; esac\n')
        self.stub("omarchy-notification-send", "#!/bin/sh\nexit 1\n")
        self.stub("xdg-open", f'#!/bin/sh\ntouch "{self.tmp}/clicked"\n')
        self.doc = self.tmp / "doc.md"
        self.doc.write_text("x")
        home = self.tmp / "home"
        (home / "state").mkdir(parents=True)
        self.env = {k: v for k, v in os.environ.items()
                    if not k.startswith(("TELEGRAM_", "SKIRNIR_TELEGRAM_", "YMIR_NOTIFY_", "YMIR_STATE_DIR",
                                         "YMIR_GIMLE_", "VISUAL", "EDITOR"))}
        self.env.update(PATH=f"{self.shim}:{os.environ['PATH']}", YMIR_HOME=str(home),
                        BROKK_RUNES_FILE=str(self.tmp / "runes.md"), YMIR_NOTIFY_VAULT="0",
                        YMIR_NOTIFY_OWNER_ROAD="0",
                        # the shim stands for the notifier; the session bus is never asked
                        YMIR_NOTIFY_CLICK_ROAD="notify-send")

    def stub(self, name: str, body: str) -> None:
        p = self.shim / name
        p.write_text(body)
        p.chmod(0o755)

    def toasts(self) -> str:
        return self.log.read_text() if self.log.exists() else ""

    def run_door(self, *args: str, **env: str) -> subprocess.CompletedProcess:
        return subprocess.run(["bash", str(DOOR), *args], capture_output=True, text=True,
                              env={**self.env, **env}, timeout=60)

    def wait_for(self, path: Path, seconds: float = 10) -> bool:
        end = time.time() + seconds
        while time.time() < end:
            if path.exists():
                return True
            time.sleep(0.1)
        return False


class NeverLeaks(Case):
    def test_the_hotline_run_from_a_test_shows_no_toast(self):
        subprocess.run(["bash", str(SEND), "--source", "cron", "--severity", "MEDIUM", "--ask", "--no-telegram",
                        "--message", "3 drafts are unwritten"], capture_output=True, text=True,
                       env=self.env, timeout=60)
        time.sleep(0.5)
        self.assertEqual(self.toasts(), "", "a test reached the desktop")

    def test_the_door_refuses_and_says_why(self):
        r = self.run_door("toast", "--title", "one draft", "--target", f"file:{self.doc}")
        self.assertEqual(r.returncode, 4, r.stdout + r.stderr)
        self.assertIn("refused", r.stderr)
        self.assertEqual(self.toasts(), "")

    def test_the_door_says_yes_only_when_allowed(self):
        # every notification opens its app: a toast with nothing to open is refused, so this one has a
        # target, and a clickable toast is shown by its detached waiter, so the proof waits for it
        r = self.run_door("toast", "--title", "allowed", "--target", f"file:{self.doc}", YMIR_NOTIFY_ALLOW_TOAST="1")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.wait_for(self.log, 10)
        self.assertIn("allowed", self.toasts())

    def test_a_test_never_posts_to_the_real_bot_api(self):
        """No TELEGRAM_API_BASE means the real one: curl is shimmed, and it must not be asked."""
        asked = self.tmp / "curl.log"
        self.stub("curl", f'#!/bin/sh\nprintf "%s\\n" "$*" >>"{asked}"\nprintf 200\n')
        subprocess.run(["bash", str(SEND), "--source", "cron", "--severity", "MEDIUM", "--ask",
                        "--message", "everything is quiet"], capture_output=True, text=True,
                       env={**self.env, "TELEGRAM_BOT_TOKEN": "x", "TELEGRAM_OWNER_ID": "1"}, timeout=60)
        self.assertNotIn("sendMessage", asked.read_text() if asked.exists() else "")


class TheClick(Case):
    def toast(self, marker: Path, **env: str) -> subprocess.CompletedProcess:
        return self.run_door("toast", "--title", "t", "--target", f"file:{self.doc}",
                             YMIR_NOTIFY_ALLOW_TOAST="1", **env)

    def test_the_action_runs_the_click(self):
        marker = self.tmp / "clicked"
        self.toast(marker)
        self.assertTrue(self.wait_for(marker), "the click did not run")

    def test_closing_the_toast_opens_nothing(self):
        self.answer.write_text("")
        marker = self.tmp / "clicked"
        self.toast(marker)
        self.assertFalse(self.wait_for(marker, 1.5), "dismissing a toast ran its click")

    def test_the_waiter_survives_a_caller_whose_cgroup_is_killed(self):
        """A cron job's cgroup dies when the job ends: run the toast inside a unit that ends at once."""
        if subprocess.run(["systemd-run", "--user", "--quiet", "--wait", "--collect", "true"],
                          capture_output=True).returncode != 0:
            self.skipTest("no systemd user manager on this seat")
        marker = self.tmp / "clicked"
        env = {**self.env, "YMIR_NOTIFY_ALLOW_TOAST": "1", "SHIM_WAIT": "3"}
        cmd = ["systemd-run", "--user", "--quiet", "--wait", "--collect"]
        cmd += [f"--setenv={k}={env[k]}" for k in
                ("PATH", "YMIR_HOME", "YMIR_NOTIFY_ALLOW_TOAST", "YMIR_NOTIFY_CLICK_ROAD", "SHIM_WAIT")]
        cmd += ["bash", str(DOOR), "toast", "--title", "t", "--target", f"file:{self.doc}"]
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse(marker.exists(), "the job should end before he clicks")
        self.assertTrue(self.wait_for(marker, 15), "the waiter died with its caller: a dead click")


# A notification server on a PRIVATE bus, which clicks (or closes) what it is shown. Ubuntu's own
# notify-send may not even ask it for actions; the door must still bring the click home.
SERVER = """
import sys
from gi.repository import Gio, GLib
N, P = "org.freedesktop.Notifications", "/org/freedesktop/Notifications"
XML = ('<node><interface name="org.freedesktop.Notifications">'
       '<method name="GetCapabilities"><arg type="as" direction="out"/></method>'
       '<method name="Notify"><arg type="s" direction="in"/><arg type="u" direction="in"/>'
       '<arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/>'
       '<arg type="as" direction="in"/><arg type="a{sv}" direction="in"/><arg type="i" direction="in"/>'
       '<arg type="u" direction="out"/></method></interface></node>')
def call(bus, sender, path, iface, method, params, inv):
    if method == "GetCapabilities":
        return inv.return_value(GLib.Variant("(as)", (["actions"],)))
    inv.return_value(GLib.Variant("(u)", (7,)))
    def act():
        if sys.argv[1] == "click":
            bus.emit_signal(None, P, N, "ActionInvoked", GLib.Variant("(us)", (7, "default")))
        bus.emit_signal(None, P, N, "NotificationClosed", GLib.Variant("(uu)", (7, 2)))
    GLib.timeout_add(300, act)
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
bus.register_object(P, Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], call, None, None)
loop = GLib.MainLoop()
Gio.bus_own_name_on_connection(bus, N, Gio.BusNameOwnerFlags.NONE,
                               lambda *a: print("up", flush=True), None)
GLib.timeout_add_seconds(30, loop.quit)
loop.run()
"""


class OverTheSessionBus(Case):
    def setUp(self) -> None:
        super().setUp()
        has_gi = subprocess.run(["python3", "-c", "from gi.repository import Gio"],
                                capture_output=True).returncode == 0
        if not has_gi or not shutil.which("dbus-daemon"):
            self.skipTest("no python gi or no dbus-daemon on this seat")
        daemon = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--print-address"],
                                  stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        self.addCleanup(daemon.wait)
        self.addCleanup(daemon.kill)
        self.addCleanup(daemon.stdout.close)
        self.bus = daemon.stdout.readline().strip()

    def serve(self, how: str) -> None:
        srv = subprocess.Popen(["python3", "-c", SERVER, how], stdout=subprocess.PIPE,
                               stderr=subprocess.DEVNULL, text=True,
                               env={**self.env, "DBUS_SESSION_BUS_ADDRESS": self.bus})
        self.addCleanup(srv.wait)
        self.addCleanup(srv.kill)
        self.addCleanup(srv.stdout.close)
        self.assertEqual(srv.stdout.readline().strip(), "up")

    def toast(self, marker: Path) -> None:
        r = self.run_door("toast", "--title", "t", "--target", f"file:{self.doc}", YMIR_NOTIFY_ALLOW_TOAST="1",
                          YMIR_NOTIFY_CLICK_ROAD="", DBUS_SESSION_BUS_ADDRESS=self.bus)
        self.assertIn('"yes"', r.stdout, r.stdout + r.stderr)

    def test_a_click_comes_back_over_the_bus(self):
        self.serve("click")
        marker = self.tmp / "clicked"
        self.toast(marker)
        self.assertTrue(self.wait_for(marker), "the click did not come back")
        self.assertEqual(self.toasts(), "", "notify-send cannot carry a click on every seat")

    def test_closing_it_over_the_bus_opens_nothing(self):
        self.serve("close")
        marker = self.tmp / "clicked"
        self.toast(marker)
        self.assertFalse(self.wait_for(marker, 1.5))

    def test_no_road_for_a_click_says_no_link(self):
        r = self.run_door("toast", "--title", "t", "--target", f"file:{self.doc}", YMIR_NOTIFY_ALLOW_TOAST="1",
                          YMIR_NOTIFY_CLICK_ROAD="none")
        self.assertIn("t (no link)", self.toasts(), r.stdout + r.stderr)
        self.assertNotIn("--action", self.toasts())


if __name__ == "__main__":
    unittest.main(verbosity=2)
