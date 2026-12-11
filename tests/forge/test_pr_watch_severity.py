"""pr-watch tells about a pull request at MEDIUM: HIGH reaches the phone and is kept for trouble."""
import json
import re
import subprocess
import sys
from pathlib import Path

DOOR = Path(__file__).resolve().parents[2] / "bin" / "forge" / "pr-watch.sh"


def test_a_new_pull_request_is_told_at_medium(tmp_path):
    program = re.search(r"<<PY\n(.*?)\nPY\n", DOOR.read_text(encoding="utf-8"), re.S).group(1)
    prs = [{"number": 7, "title": "a change", "author": {"login": "someone"}, "mergeStateStatus": "CLEAN",
            "createdAt": "2026-01-01T00:00:00Z", "headRefName": "b"}]
    # the heredoc is unquoted: bash would fill $prs and halve the backslashes
    program = program.replace("$prs", json.dumps(prs)).replace("\\\\", "\\")
    send = tmp_path / "bin" / "notify" / "send.sh"
    send.parent.mkdir(parents=True)
    send.write_text('#!/bin/sh\nprintf "%%s\\n" "$@" > "%s"\n' % (tmp_path / "sent"))
    send.chmod(0o755)
    done = subprocess.run([sys.executable, "-", str(tmp_path / "seen.json"), "1767229200", "1", "0", "0",
                           "owner/repo", str(tmp_path)], input=program, capture_output=True, text=True, timeout=30)
    assert done.returncode == 0, done.stderr
    sent = (tmp_path / "sent").read_text().split("\n")
    assert sent[sent.index("--severity") + 1] == "MEDIUM"
