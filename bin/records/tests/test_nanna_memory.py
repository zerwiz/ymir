#!/usr/bin/env python3
"""Nanna's own memory keeps, finds, corrects and refuses. Runs on an invented home; touches no real one."""
import asyncio
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "bin" / "records"))
import nanna_memory as nm  # noqa: E402

# assembled at run time, so this file carries nothing shaped like a key
FAKE_KEY = "ghp" + "_" + "a" * 30


class Memory(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        self.store = nm.Store(self.home / "hodd" / "memory" / "rodd")

    def test_keep_and_find_across_sessions(self):
        self.store.remember("The kettle in the hall runs hot.", "machine", "heat,hall")
        again = nm.Store(self.store.base)   # a new session, a new process's view
        self.assertEqual(again.recall("kettle heating")[0]["kind"], "machine")
        self.assertEqual(again.recall("kettle", kind="person"), [])
        self.assertEqual(again.recall("?!"), [])

    def test_same_words_kept_once(self):
        first, new = self.store.remember("Tea, never coffee.", "preference")
        second, again = self.store.remember("tea,  never coffee.", "preference")
        self.assertTrue(new)
        self.assertFalse(again)
        self.assertEqual(first["id"], second["id"])

    def test_correct_and_forget_append(self):
        row, _ = self.store.remember("The meeting is on Monday.")
        self.store.correct(row["id"], "The meeting is on Tuesday.")
        self.assertIn("Tuesday", self.store.recall("meeting")[0]["text"])
        self.store.forget(row["id"])
        self.assertEqual(self.store.recall("meeting"), [])
        self.assertEqual(len(self.store.log.read_text().splitlines()), 3)

    def test_secrets_are_refused(self):
        for text in (f"the token is {FAKE_KEY}", "password: hunter2hunter2"):
            with self.assertRaises(nm.Refused):
                self.store.remember(text)
        self.assertFalse(self.store.log.exists())

    def test_the_index_is_never_tracked(self):
        self.store.remember("x marks the spot")
        self.store.recall("spot")
        self.assertIn("nanna-memory.db", (self.store.base / ".gitignore").read_text())

    def test_the_lock_lives_on_the_state_shelf_not_the_record(self):
        self.store.remember("x marks the spot")
        self.assertFalse((self.store.base / ".lock").exists())
        self.assertTrue(self.store.lock.is_file())
        self.assertEqual(self.store.lock.parent.name, "nanna-memory")

    def test_seed_from_sheet_and_well(self):
        sheet = self.store.base / "NANNA-MEMORY.md"
        sheet.parent.mkdir(parents=True)
        sheet.write_text("# sheet\n\n- 2026-01-02 · lesson · Ask before\n  you edit.\n\n## CHANGE LOG\n- 2026-01-02 · no · x\n")
        well = self.home / "hodd" / "memory" / "well" / "episodes.jsonl"
        well.parent.mkdir(parents=True)
        well.write_text(json.dumps({"source": "voice", "content": "Speak slowly.", "salience": "0.8", "timestamp": "2026-01-03T10:00:00.1Z"})
                        + "\n" + json.dumps({"source": "other", "content": "not hers"}) + "\n")
        self.assertEqual(nm.seed(self.store, self.home), (2, 0))
        self.assertEqual(nm.seed(self.store, self.home), (0, 0))
        self.assertEqual({r["text"] for r in self.store.recall("", limit=9)}, {"Ask before you edit.", "Speak slowly."})


class Voice(unittest.TestCase):
    def test_nanna_calls_both_doors(self):
        with tempfile.TemporaryDirectory() as tmp:
            old = {k: os.environ.get(k) for k in ("YMIR_HOME", "YMIR_STATE_DIR")}
            os.environ.update(YMIR_HOME=tmp, YMIR_STATE_DIR=tmp + "/state")
            try:
                sys.path.insert(0, str(ROOT / "bin" / "voice"))
                import voice_tools as vt
                names = [t["name"] for t in vt.TOOLS]
                self.assertIn("remember_own", names)
                self.assertIn("recall_own", names)
                def say(name, args):
                    result = asyncio.run(vt.execute_tool(name, args))
                    return getattr(result, "output", None) or result["output"]

                kept = say("remember_own", {"text": "The ravens fly at dawn.", "kind": "fact"})
                self.assertIn("kept", kept)
                self.assertIn("dawn", say("recall_own", {"query": "ravens"}))
                self.assertIn("secret", say("remember_own", {"text": f"key {FAKE_KEY}", "kind": "fact"}))
                for path in Path(tmp).rglob("*"):
                    if path.is_file():
                        self.assertNotIn(FAKE_KEY.encode(), path.read_bytes(), str(path))
            finally:
                for key, value in old.items():
                    os.environ.pop(key, None) if value is None else os.environ.update({key: value})


if __name__ == "__main__":
    unittest.main()
