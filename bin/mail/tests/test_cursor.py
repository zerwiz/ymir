#!/usr/bin/env python3
"""The cursor (2026-12-14): mail behind the high-water mark that the store does not hold is still asked for, and the
mark moves only after the rows are written.

Run: python3 bin/mail/tests/test_cursor.py   (no network: Gmail is a fake)
"""
from __future__ import annotations

import os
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
(MAIL_DIR / "accounts.yaml").write_text("accounts:\n  - id: operator@example.com\n    status: scoped\n", encoding="utf-8")
sys.path.insert(0, str(MAIL))
import gna_import  # noqa: E402
import gna_store   # noqa: E402

ACCOUNT = "operator@example.com"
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
            return {"messages": [{"id": i} for i in hit]}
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


if __name__ == "__main__":
    unittest.main()
