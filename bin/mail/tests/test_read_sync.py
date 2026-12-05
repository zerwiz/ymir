#!/usr/bin/env python3
"""The read sync (2026-12-05): what the operator read in Gmail reaches the house as marks, and one
message is one message in the lanes.

Run: python3 bin/mail/tests/test_read_sync.py   (no network: Gmail's unread set is handed in)
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
MAIL = HERE.parent
HOME = Path(tempfile.mkdtemp(prefix="read-sync-home-"))
os.environ["YMIR_HOME"] = str(HOME)          # before the store is imported: it resolves the home once
MAIL_DIR = HOME / "hodd" / "memory" / "mail"
MAIL_DIR.mkdir(parents=True)
(MAIL_DIR / "accounts.yaml").write_text("accounts:\n  - id: operator@example.com\n    status: scoped\n", encoding="utf-8")
sys.path.insert(0, str(MAIL))
import gna_import  # noqa: E402

ACCOUNT = "operator@example.com"


def row(mid, thread, at, labels, direction="in"):
    return {"id": mid, "account": ACCOUNT, "thread_key": thread, "direction": direction, "received_at": at,
            "labels": labels, "subject": "s", "from": {"name": "", "email": "ada@example.org"},
            "to": [{"name": "", "email": ACCOUNT}]}


def marks(path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()] if path.exists() else []


class ReadSync(unittest.TestCase):
    def setUp(self):
        self.marks = Path(tempfile.mkdtemp()) / "marks.jsonl"
        store = [row("a1", "threadA", "2026-12-01T10:00:00+00:00", ["UNREAD", "INBOX"]),   # read since in Gmail
                 row("b1", "threadB", "2026-12-01T10:00:00+00:00", ["UNREAD", "INBOX"]),   # still unread in Gmail
                 row("c1", "threadC", "2026-12-01T10:00:00+00:00", ["INBOX"]),             # never was unread
                 row("d1", "threadD", "2026-12-01T10:00:00+00:00", ["UNREAD", "INBOX"]),
                 row("d1", "threadD", "2026-12-01T10:00:00+00:00", ["UNREAD", "INBOX"])]   # the same message twice
        (MAIL_DIR / "messages.jsonl").write_text("".join(json.dumps(r) + "\n" for r in store), encoding="utf-8")

    def sync(self, unread, dry=False, truncated=False):
        return gna_import.sync_read(ACCOUNT, dry, unread_ids=set(unread), marks_path=self.marks, truncated=truncated)

    def test_read_in_gmail_becomes_a_read_mark_by_gmail(self):
        res = self.sync({"b1"})
        self.assertEqual((res["read"], res["unread"], res["failed"]), (2, 0, []))
        got = {(m["thread"], m["mark"], m["by"]) for m in marks(self.marks)}
        self.assertEqual(got, {("threadA", "read", "gmail"), ("threadD", "read", "gmail")})

    def test_a_second_run_writes_nothing_new(self):
        self.sync({"b1"})
        self.assertEqual(self.sync({"b1"})["read"], 0)

    def test_marked_unread_in_gmail_takes_back_only_its_own_mark(self):
        self.sync({"b1"})
        self.assertEqual(self.sync({"b1", "a1"})["unread"], 1)          # threadA: Gmail says unread again
        subprocess.run(["bash", str(MAIL / "handle.sh"), "read", "threadB", "--marks", str(self.marks)], check=True,
                       capture_output=True)                             # he marked threadB read in the house
        self.assertEqual(self.sync({"b1", "a1"})["unread"], 0)          # his own mark is never taken back

    def test_a_cut_off_unread_list_marks_nothing_read(self):
        res = self.sync({"b1"}, truncated=True)                        # the cap was hit: absence proves nothing
        self.assertEqual(res["read"], 0)
        self.assertEqual(marks(self.marks), [])

    def test_his_own_unread_mark_is_never_taken_back(self):
        subprocess.run(["bash", str(MAIL / "handle.sh"), "unread", "threadA", "--marks", str(self.marks)], check=True,
                       capture_output=True)                             # he marked threadA unread in the house
        self.assertEqual(self.sync(set())["read"], 2)                   # threadB and threadD; threadA keeps his mark
        got = {(m["thread"], m["mark"], m["by"]) for m in marks(self.marks)}
        self.assertNotIn(("threadA", "read", "gmail"), got)

    def test_dry_run_writes_nothing(self):
        self.assertEqual(self.sync({"b1"}, dry=True)["read"], 2)
        self.assertEqual(marks(self.marks), [])

    def test_lanes_count_one_message_once_and_honour_the_sync(self):
        self.sync({"b1"})
        out = subprocess.run(["bash", str(MAIL / "threads.sh"), "--json", "--store", str(MAIL_DIR / "messages.jsonl"),
                              "--marks", str(self.marks), "--now", "2026-12-05T12:00:00Z"],
                             capture_output=True, text=True, check=True).stdout
        threads = {t["thread"] if "thread" in t else t.get("thread_key"): t for t in json.loads(out)["threads"]}
        self.assertEqual(threads["threadD"]["messages"], 1)
        self.assertFalse(threads["threadA"]["unread"])
        self.assertTrue(threads["threadB"]["unread"])

    def test_a_draft_is_not_an_answer(self):
        store = [row("e1", "threadE", "2026-12-01T10:00:00+00:00", ["INBOX"]),
                 row("e2", "threadE", "2026-12-02T10:00:00+00:00", ["DRAFT"], direction="out")]
        path = Path(tempfile.mkdtemp()) / "store.jsonl"
        path.write_text("".join(json.dumps(r) + "\n" for r in store), encoding="utf-8")
        out = subprocess.run(["bash", str(MAIL / "threads.sh"), "--json", "--store", str(path), "--marks",
                              str(self.marks), "--now", "2026-12-05T12:00:00Z"], capture_output=True, text=True,
                             check=True).stdout
        thread = json.loads(out)["threads"][0]
        self.assertEqual((thread["lane"], thread["messages"]), ("needs-you", 1))


if __name__ == "__main__":
    unittest.main(verbosity=1)
