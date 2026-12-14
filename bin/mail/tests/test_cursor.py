#!/usr/bin/env python3
"""The cursor (2026-12-14): mail behind the high-water mark that the store does not hold is still asked for, and the
mark moves only after the rows are written.

Run: python3 bin/mail/tests/test_cursor.py   (no network: Gmail is a fake)
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
MAIL = HERE.parent
HOME = Path(tempfile.mkdtemp(prefix="cursor-home-"))
os.environ["YMIR_HOME"] = str(HOME)          # before the store is imported: it resolves the home once
MAIL_DIR = HOME / "hodd" / "memory" / "mail"
MAIL_DIR.mkdir(parents=True)
(MAIL_DIR / "accounts.yaml").write_text("accounts:\n  - id: operator@example.com\n    status: scoped\n"
                                        "  - id: reader@example.org\n    transport: imap\n    status: scoped\n",
                                        encoding="utf-8")
sys.path.insert(0, str(MAIL))
import gna_import  # noqa: E402
import gna_store   # noqa: E402

ACCOUNT = "operator@example.com"
IMAP_ACCOUNT = "reader@example.org"
ROOT = MAIL.parent.parent
NOW = int(time.time())
DAY = 86400


class FakeGmail:
    def __init__(self, box):
        self.box = box          # id -> epoch
        self.queries, self.fetched = [], []

    def __call__(self, token, path, params=None):
        if path.endswith("/profile"):
            return {"emailAddress": ACCOUNT}
        if path.endswith("/messages"):
            self.queries.append(params["q"])
            since = int(params["q"].split()[0].split(":")[1])
            hit = sorted((i for i, at in self.box.items() if at > since), key=lambda i: -self.box[i])
            start, size = int(params.get("pageToken") or 0), int(params["maxResults"])     # paged as Gmail pages
            page = {"messages": [{"id": i} for i in hit[start:start + size]]}
            if start + size < len(hit):
                page["nextPageToken"] = str(start + size)
            return page
        mid = path.rsplit("/", 1)[-1]
        self.fetched.append(mid)
        return {"id": mid, "threadId": "t-" + mid, "internalDate": str(self.box[mid] * 1000), "labelIds": ["INBOX"],
                "payload": {"mimeType": "text/plain", "headers": [{"name": "From", "value": "ada@example.org"},
                                                                 {"name": "To", "value": ACCOUNT}]}}


class Cursor(unittest.TestCase):
    def setUp(self):
        for path in (gna_store.SPINE, gna_import.watermark_path()):
            path.unlink(missing_ok=True)

    def run_import(self, box, *extra):
        gmail = FakeGmail(box)
        with mock.patch.object(gna_import, "api", gmail), mock.patch.object(gna_import, "token_for", lambda row: "t"), \
                mock.patch.object(gna_import.time, "sleep", lambda s: None), \
                mock.patch.object(sys, "argv", ["gna_import.py", "--account", ACCOUNT, *extra]):
            gna_import.main()
        return gmail

    def held(self):
        return sorted(r["id"] for r in gna_store.latest(ACCOUNT))

    def newest(self):
        return gna_import.watermark_for(ACCOUNT).get("newest")

    def iso(self, epoch):
        return datetime.fromtimestamp(epoch, timezone.utc).isoformat(timespec="seconds")

    def test_a_row_lost_behind_the_mark_is_read_again_and_held_ones_are_not_fetched(self):
        box = {"m1": NOW - 3 * DAY, "m2": NOW - 2 * DAY}
        self.run_import(box)
        lines = gna_store.SPINE.read_text(encoding="utf-8").splitlines()
        gna_store.SPINE.write_text("".join(l + "\n" for l in lines if '"id": "m1"' not in l), encoding="utf-8")
        gmail = self.run_import(box)
        self.assertEqual(self.held(), ["m1", "m2"])
        self.assertEqual(gmail.fetched, ["m1"])
        self.assertEqual(self.newest(), self.iso(box["m2"]), "the mark never moves backwards")

    def test_the_mark_stays_when_the_write_fails(self):
        self.run_import({"m1": NOW - 2 * DAY})
        box = {"m1": NOW - 2 * DAY, "m2": NOW - DAY}
        with mock.patch.object(gna_store, "append", side_effect=OSError("disk full")), self.assertRaises(OSError):
            self.run_import(box)
        self.assertEqual(self.newest(), self.iso(box["m1"]))
        self.run_import(box)
        self.assertEqual(self.held(), ["m1", "m2"])
        self.assertEqual(self.newest(), self.iso(box["m2"]))

    def test_a_truncated_read_leaves_the_mark_and_the_next_run_takes_the_rest(self):
        self.run_import({"m0": NOW - 4 * DAY})
        box = {"m0": NOW - 4 * DAY, "m1": NOW - 3 * DAY, "m2": NOW - 2 * DAY, "m3": NOW - DAY}
        self.run_import(box, "--max", "2")
        self.assertEqual(self.newest(), self.iso(box["m0"]))
        self.run_import(box, "--max", "2")
        self.assertEqual(self.held(), ["m0", "m1", "m2", "m3"])
        self.assertEqual(self.newest(), self.iso(box["m3"]))

    def test_a_long_listing_drops_nothing_and_the_mark_moves(self):
        self.run_import({"m0": NOW - 6 * DAY})
        box = {"m0": NOW - 6 * DAY, **{f"m{n}": NOW - (6 - n) * DAY for n in range(1, 6)}}
        with mock.patch.object(gna_import, "GMAIL_PAGE", 2), mock.patch.object(gna_import, "LIST_CAP", 3, create=True):
            for _ in range(3):
                self.run_import(box, "--max", "3")
        self.assertEqual(self.held(), sorted(box))
        self.assertEqual(self.newest(), self.iso(box["m5"]))


class FakeImap:
    def __init__(self, box):
        self.box = box          # uid -> epoch
        self.bodies = []

    def select(self, *a, **k):
        return "OK", []

    def logout(self):
        pass

    def uid(self, verb, *args):
        if verb == "search":
            since = datetime.strptime(args[args.index("SINCE") + 1], "%d-%b-%Y").replace(tzinfo=timezone.utc)
            return "OK", [b" ".join(str(u).encode() for u, at in sorted(self.box.items()) if at >= since.timestamp())]
        uid = int(args[0])
        when = datetime.fromtimestamp(self.box[uid], timezone.utc).strftime("%a, %d %b %Y %H:%M:%S +0000")
        head = f"Message-ID: <n{uid}@example.org>\r\n"
        if "HEADER" in args[1]:
            return "OK", [(b"h", (head + "\r\n").encode())]
        self.bodies.append(uid)
        raw = f"{head}From: ada@example.org\r\nTo: {IMAP_ACCOUNT}\r\nDate: {when}\r\n\r\nhello\r\n"
        return "OK", [(b"b", raw.encode())]


class ImapCursor(unittest.TestCase):
    def setUp(self):
        for path in (gna_store.SPINE, gna_import.watermark_path()):
            path.unlink(missing_ok=True)

    def run_import(self, box):
        conn = FakeImap(box)
        with mock.patch.object(gna_import, "imap_connect", lambda target: conn), \
                mock.patch.object(gna_import, "imap_target", lambda row: {"mailbox": "INBOX"}), \
                mock.patch.object(sys, "argv", ["gna_import.py", "--account", IMAP_ACCOUNT]):
            gna_import.main()
        return conn

    def test_an_imap_row_lost_behind_the_mark_is_read_again(self):
        box = {1: NOW - 6 * DAY, 2: NOW - DAY}
        self.run_import(box)
        lines = gna_store.SPINE.read_text(encoding="utf-8").splitlines()
        gna_store.SPINE.write_text("".join(l + "\n" for l in lines if "n1@" not in l), encoding="utf-8")
        conn = self.run_import(box)
        self.assertEqual(sorted(r["id"] for r in gna_store.latest(IMAP_ACCOUNT)), ["n1@example.org", "n2@example.org"])
        self.assertEqual(conn.bodies, [1], "a held letter's body is not read again")


class PollKeepsTheGap(unittest.TestCase):
    """The poll is the first job after an outage: what it writes must still say the desk was blind."""

    def test_two_polls_after_three_days_leave_the_gap_unspoken_and_known(self):
        tree = Path(tempfile.mkdtemp(prefix="poll-tree-"))
        home = tree / "home"
        for sub in ("bin/time", "bin/mail", "bin/vault", "bin/forge"):
            (tree / sub).mkdir(parents=True)
        (home / "hodd" / "memory" / "mail").mkdir(parents=True)
        (home / "state").mkdir()
        (home / "hodd/memory/mail/accounts.yaml").write_text("accounts:\n  - id: operator@example.com\n", encoding="utf-8")
        shutil.copy(ROOT / "bin/time/nornir-job-gna-mail.sh", tree / "bin/time")
        (tree / "bin/vault/hoard-lib.sh").write_text('ymir_home_root() { printf -v "$1" %s "$YMIR_HOME"; }\n')
        (tree / "bin/forge/warden-lib.sh").write_text(
            "warden_begin() { :; }\nwarden_require_door() { :; }\nwarden_require_identity() { :; }\n")
        # the real importer for the records; the mailbox read itself is a quiet success
        (tree / "bin/mail/gna_import.py").write_text(
            "import runpy, sys\nif '--account' in sys.argv: raise SystemExit(0)\n"
            f"sys.path.insert(0, {str(MAIL)!r})\nrunpy.run_path({str(MAIL / 'gna_import.py')!r}, run_name='__main__')\n")
        record = home / "state" / "gna-mail-last-run.json"
        away = datetime.fromtimestamp(NOW - 3 * DAY, timezone.utc).isoformat(timespec="seconds")
        record.write_text(json.dumps({"at": away, "rc": 0, "gap": {"exceeded": False}}))
        env = dict(os.environ, YMIR_HOME=str(home), BROKK_MACHINE_STATE_DIR=str(tree / "machine"))
        for _ in range(2):
            run = subprocess.run(["bash", str(tree / "bin/time/nornir-job-gna-mail.sh"), "poll"], env=env,
                                 capture_output=True, text=True, timeout=60)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        gap = json.loads(record.read_text())["gap"]
        self.assertTrue(gap.get("exceeded"), gap)
        self.assertEqual(gap.get("from"), away)


if __name__ == "__main__":
    unittest.main()
