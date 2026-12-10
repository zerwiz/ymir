#!/usr/bin/env python3
"""test_agent_links.py — each harness holds one link per figure in .agents/agents, and --check says so.

Two figures were added to .agents/agents and never linked, so every harness held fewer than the source and
nothing failed. `bin/seat/valknut-load.sh --check-agents` (also part of --check) compares the sets.
"""
import glob, os, re, shutil, subprocess, tempfile, unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
HARNESSES = (".claude", ".codex", ".cursor", ".pi", ".opencode")


def figures(root):
    return sorted(glob.glob(os.path.join(root, ".agents", "agents", "*.md")))


def frontmatter_name(path):
    with open(path) as fh:
        return re.search(r"^name:\s*(\S+)", fh.read(), re.M).group(1)


class TheTreeAsShipped(unittest.TestCase):
    def test_every_harness_links_every_figure(self):
        for harness in HARNESSES:
            with self.subTest(harness=harness):
                links = glob.glob(os.path.join(ROOT, harness, "agents", "*.md"))
                got = sorted(os.path.realpath(p) for p in links)
                self.assertEqual(got, [os.path.realpath(p) for p in figures(ROOT)])

    def test_opencode_links_carry_the_frontmatter_name(self):
        for fig in figures(ROOT):
            name = frontmatter_name(fig) + ".md"
            self.assertTrue(os.path.islink(os.path.join(ROOT, ".opencode", "agents", name)), name)


class TheGate(unittest.TestCase):
    """A throwaway tree with the real loader, so breaking it touches nothing real."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.tree = os.path.join(self.tmp.name, "tree")
        for d in ("RULES", ".pi", "bin/seat", ".agents/agents", ".claude", ".codex", ".cursor", ".opencode"):
            os.makedirs(os.path.join(self.tree, d))
        shutil.copy(os.path.join(ROOT, "bin", "seat", "valknut-load.sh"), os.path.join(self.tree, "bin", "seat"))
        for name in ("one-craft", "two"):
            with open(os.path.join(self.tree, ".agents", "agents", name + ".md"), "w") as fh:
                fh.write("---\nname: %s\n---\n" % name.split("-")[0])

    def tearDown(self):
        self.tmp.cleanup()

    def run_loader(self, flag):
        env = dict(os.environ, HOME=self.tmp.name, YMIR_HOME=os.path.join(self.tmp.name, "home"))
        return subprocess.run(["bash", os.path.join(self.tree, "bin", "seat", "valknut-load.sh"), flag],
                              capture_output=True, text=True, env=env, timeout=60)

    def test_link_agents_generates_every_set_then_the_check_passes(self):
        self.assertEqual(self.run_loader("--link-agents").returncode, 0)
        r = self.run_loader("--check-agents")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(r.stdout.count("2=2"), len(HARNESSES))

    def test_a_missing_link_fails_and_is_named(self):
        self.run_loader("--link-agents")
        os.remove(os.path.join(self.tree, ".codex", "agents", "two.md"))
        r = self.run_loader("--check-agents")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn(".codex", r.stdout)
        self.assertIn("two.md", r.stdout)

    def test_a_leftover_link_fails(self):
        self.run_loader("--link-agents")
        os.symlink("../../.agents/agents/gone.md", os.path.join(self.tree, ".pi", "agents", "gone.md"))
        r = self.run_loader("--check-agents")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("gone.md", r.stdout)


if __name__ == "__main__":
    unittest.main()
