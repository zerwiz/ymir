#!/usr/bin/env python3
"""test_ext_home_pinned.py — with a pinned runtime serving, a worktree with no extension tree of its own is
one home. `valknut-load.sh --check` called it a second copy, because it looked at the pin's tree instead."""
import os, shutil, subprocess, tempfile, unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))


class PinnedExtensionHome(unittest.TestCase):
    def state(self, worktree_has_copy):
        with tempfile.TemporaryDirectory() as tmp:
            main, tree, pin = (os.path.join(tmp, n) for n in ("main", "tree", "pin"))
            for d in ("RULES", ".pi", "bin/seat", "bin/pi"):
                os.makedirs(os.path.join(main, d))
            shutil.copy(os.path.join(ROOT, "bin", "seat", "valknut-load.sh"), os.path.join(main, "bin", "seat"))
            arm = os.path.join(main, "bin", "pi", "syn-watch-arm.sh")
            for path in (arm, os.path.join(main, "RULES", "r.md"), os.path.join(main, ".pi", "keep")):
                open(path, "w").close()
            os.chmod(arm, 0o755)
            env = dict(os.environ, HOME=tmp, YMIR_HOME=os.path.join(tmp, "home"),
                       GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
                       GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid")
            for argv in (["init", "-q"], ["add", "."], ["commit", "-qm", "x"], ["worktree", "add", "-q", tree]):
                subprocess.run(["git", "-C", main, *argv], check=True, env=env)
            os.makedirs(os.path.join(pin, ".pi", "extensions"))
            if worktree_has_copy:
                os.makedirs(os.path.join(tree, ".pi", "extensions"))
            ext_home = os.path.join(tmp, "ext-home")
            os.makedirs(ext_home)
            with open(os.path.join(ext_home, ".ymir-root"), "w") as fh:
                fh.write(main + "\n")
            env.update(PI_EXT_SRC=os.path.join(pin, ".pi", "extensions"), PI_EXT_HOME=ext_home)
            r = subprocess.run(["bash", os.path.join(tree, "bin", "seat", "valknut-load.sh"), "--ext-home"],
                               capture_output=True, text=True, env=env, timeout=60)
            self.assertEqual(r.returncode, 0, r.stderr)
            return r.stdout.splitlines()[1].split(",")[1].strip('"')

    def test_no_copy_is_shared(self):
        self.assertEqual(self.state(False), "shared")

    def test_a_copy_is_still_the_fault(self):
        self.assertEqual(self.state(True), "shared-copy")


if __name__ == "__main__":
    unittest.main()
