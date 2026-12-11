#!/usr/bin/env python3
"""test_gitleaks_ensure.py — the secret scanner is pinned, verified, and found without a PATH.

No network: the download is a local archive. What is proved: the pin is the one CI uses; a
digest that does not match installs nothing; a matching one installs and a second run keeps it;
bin/gates/secret-scan.sh finds the installed binary with no ~/.local/bin on its PATH.

    python3 bin/engine/tests/test_gitleaks_ensure.py

Exit: 0 every case held · 1 a case failed.
"""
from __future__ import annotations

import hashlib
import io
import os
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "bin" / "engine"))
import gitleaks_ensure as ge  # noqa: E402


def release() -> bytes:
    script = f"#!/bin/sh\necho {ge.VERSION}\n".encode()
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:gz") as tar:
        member = tarfile.TarInfo("gitleaks")
        member.size = len(script)
        tar.addfile(member, io.BytesIO(script))
    return out.getvalue()


class Ensure(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.dir = Path(scratch.name) / "bin"
        env = mock.patch.dict(os.environ, {"YMIR_GITLEAKS_DIR": str(self.dir)})
        env.start()
        self.addCleanup(env.stop)

    def run_ensure(self, archive: bytes, digest: str) -> int:
        with mock.patch.object(ge.urllib.request, "urlopen", lambda *a, **k: io.BytesIO(archive)), \
             mock.patch.object(ge, "asset", lambda: "linux_x64"), \
             mock.patch.dict(ge.DIGESTS, {"linux_x64": digest}), \
             mock.patch("sys.stdout", io.StringIO()):
            return ge.main(["ensure"])

    def test_the_pin_is_the_one_ci_uses(self):
        workflow = (ROOT / ".github/workflows/ymir-secret-scan.yml").read_text()
        self.assertIn(f'GITLEAKS_VERSION: "{ge.VERSION}"', workflow)
        self.assertIn(f'GITLEAKS_SHA256: "{ge.DIGESTS["linux_x64"]}"', workflow)

    def test_a_wrong_digest_installs_nothing(self):
        with self.assertRaises(SystemExit) as refused:
            self.run_ensure(release(), "0" * 64)
        self.assertIn("checksum mismatch", str(refused.exception))
        self.assertFalse((self.dir / "gitleaks").exists())

    def test_a_matching_archive_installs_once_and_the_scan_door_finds_it(self):
        archive = release()
        digest = hashlib.sha256(archive).hexdigest()
        self.assertEqual(self.run_ensure(archive, digest), 0)
        # present now: a second run downloads nothing, so a broken archive is never read
        self.assertEqual(self.run_ensure(b"not an archive", digest), 0)
        env = {k: v for k, v in os.environ.items() if k != "YMIR_GITLEAKS"}
        env["PATH"] = "/usr/bin:/bin"
        done = subprocess.run(["bash", str(ROOT / "bin/gates/secret-scan.sh"), "status"],
                              capture_output=True, text=True, env=env, timeout=60)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn(f'"{ge.VERSION} at {self.dir}/gitleaks"', done.stdout)


if __name__ == "__main__":
    unittest.main()
