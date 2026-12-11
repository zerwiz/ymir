#!/usr/bin/env python3
"""test_mimir_grade_documents.py — `grade --no-documents` moves and reports no document.

Every seat grades its own engram, but the documents are the fleet's, so only one seat
may move them (pull request 1043). This proves the flag on a throwaway home: one old
document that declares `superseded_by:`, a minimal store, and the grading door run
twice. With `--no-documents` the document stays and is not reported; without it the
same document is moved to `hodd/reference/`."""
import json, os, sqlite3, subprocess, sys, tempfile, unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
POLICY = ROOT / "bin/records/mimir-policy.py"
OLD = "2020-01-01T00:00:00Z"


def _home(tmp: Path) -> tuple[Path, Path, Path]:
    home = tmp / "home"
    doc = home / "hodd" / "notes" / "old-plan.md"
    doc.parent.mkdir(parents=True)
    doc.write_text("# old plan\nsuperseded_by: notes/new-plan.md\n\nwhat was believed.\n", encoding="utf-8")
    env = dict(os.environ, GIT_AUTHOR_DATE=OLD, GIT_COMMITTER_DATE=OLD,
               GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
               GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid")
    for cmd in (["init", "-q"], ["add", "hodd/notes/old-plan.md"], ["commit", "-q", "-m", "old"]):
        subprocess.run(["git", "-C", str(home), *cmd], check=True, env=env, capture_output=True)
    store = home / "hodd" / "memory" / "test.engram"
    store.parent.mkdir(parents=True)
    con = sqlite3.connect(str(store))
    con.execute("create table episodes (id text, content text, timestamp text, tags text, "
                "actors text, salience real, importance_score real, agent_id text)")
    con.execute("insert into episodes values ('e1','a lesson','2026-01-01T00:00:00Z','[]','[]',0.5,0.5,'t')")
    con.commit(); con.close()
    return home, doc, store


def _grade(home: Path, store: Path, *flags: str) -> dict:
    env = dict(os.environ, YMIR_HOME=str(home), YMIR_STATE_DIR=str(home / "state"), ENGRAM_DB=str(store))
    r = subprocess.run([sys.executable, str(POLICY), "grade", "--apply", "--json", *flags],
                       capture_output=True, text=True, env=env)
    return json.loads(r.stdout)


class GradeDocuments(unittest.TestCase):
    def test_no_documents_moves_nothing_and_documents_still_moves(self):
        with tempfile.TemporaryDirectory() as t:
            home, doc, store = _home(Path(t))
            ref = home / "hodd" / "reference" / "notes" / "old-plan.md"

            r = _grade(home, store, "--no-documents")
            self.assertEqual(r["documents_moved"], [])
            self.assertEqual(r["documents_kept"], [])
            self.assertTrue(doc.exists(), "--no-documents moved a document")
            self.assertFalse(ref.exists())
            self.assertEqual(r["episodes_after"], r["episodes_before"])

            r = _grade(home, store)
            self.assertEqual([d["path"] for d in r["documents_moved"]], ["notes/old-plan.md"])
            self.assertFalse(doc.exists(), "the superseded document was not moved")
            self.assertTrue(ref.exists())


if __name__ == "__main__":
    unittest.main()
