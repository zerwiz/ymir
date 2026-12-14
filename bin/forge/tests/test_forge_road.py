#!/usr/bin/env python3
"""The PR road reaches a second forge: a made-up Forgejo, a made-up gh, and the house's own doors."""
import json
import os
import subprocess
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

FORGE = Path(__file__).resolve().parents[1]
ROOT = FORGE.parents[1]
SLUG = "acme/widget"


class Stub(BaseHTTPRequestHandler):
    log: list = []
    prs: dict = {}
    statuses: list = []

    def log_message(self, *a):
        pass

    def reply(self, data, code=200):
        raw = json.dumps(data).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(raw)

    def body(self):
        size = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(size) or b"null")

    def do_GET(self):
        if self.headers.get("User-Agent", "").startswith("Python-urllib"):
            return self.reply({"message": "error 1010"}, 403)
        if self.headers.get("Authorization") != "token stub-token":
            return self.reply({"message": "bad credentials"}, 401)
        path = self.path.split("?")[0].removeprefix("/api/v1/")
        first = "page=1" in self.path or "page=" not in self.path
        if path == "user":
            return self.reply({"login": "keeper"})
        if path == f"repos/{SLUG}":
            return self.reply({"full_name": SLUG, "default_branch": "main", "private": True,
                               "permissions": {"push": True}})
        if path == f"repos/{SLUG}/pulls":
            return self.reply(list(self.prs.values()) if first else [])
        if path.startswith(f"repos/{SLUG}/pulls/"):
            return self.reply(self.prs[int(path.rsplit("/", 1)[1])])
        if path.startswith(f"repos/{SLUG}/statuses/"):
            return self.reply(self.statuses if first else [])
        if path.startswith(f"repos/{SLUG}/issues/"):
            return self.reply([{"user": {"login": "judge"}, "body": "APPROVE"}])
        return self.reply({"message": "not found"}, 404)

    def do_POST(self):
        data, path = self.body(), self.path.removeprefix("/api/v1/")
        self.log.append(("POST", path, data))
        if path == f"repos/{SLUG}/pulls":
            self.prs[2] = pr(2, data["head"], data["title"], data["body"])
            return self.reply(self.prs[2], 201)
        if path.endswith("/merge"):
            n = int(path.split("/")[-2])
            self.prs[n].update(merged=True, state="closed", merge_commit_sha="f" * 40)
            return self.reply(None)
        return self.reply({"html_url": "https://forge.example.invalid/comment"}, 201)

    def do_PATCH(self):
        data, n = self.body(), int(self.path.rsplit("/", 1)[1])
        self.log.append(("PATCH", self.path, data))
        self.prs[n].update(data)
        self.reply(self.prs[n])


def pr(n, branch, title="a change", body="body"):
    repo = {"full_name": SLUG}
    return {"number": n, "title": title, "body": body, "state": "open", "merged": False, "mergeable": True,
            "html_url": f"https://forge.example.invalid/{SLUG}/pulls/{n}", "user": {"login": "keeper"}, "labels": [],
            "head": {"ref": branch, "sha": "a" * 40, "repo": repo}, "base": {"ref": "main", "sha": "b" * 40, "repo": repo}}


class Road(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), Stub)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        Stub.log, Stub.prs = [], {1: pr(1, "eindri/x")}
        Stub.statuses = [{"context": "local-ci", "status": "success", "created_at": "2026-01-01T00:00:00Z"}]
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        (t / "home/config").mkdir(parents=True)
        (t / "home/token").write_text("FORGEJO_TOKEN=stub-token\n")
        (t / "home/config/forges.yaml").write_text(
            "forges:\n  - host: forge.example.invalid\n    api: http://localhost:%d\n    token_file: token\n"
            % self.server.server_address[1])
        (t / "bin").mkdir()
        (t / "bin/gh").write_text('#!/bin/sh\necho "real-gh $*"\n')
        (t / "bin/gh").chmod(0o755)
        self.forge_repo = self.checkout(t / "on-forge", f"git@forge.example.invalid:{SLUG}.git")
        self.github_repo = self.checkout(t / "on-github", "https://github.com/acme/other.git")
        self.env = {**os.environ, "YMIR_HOME": str(t / "home"), "PATH": f"{t / 'bin'}:/usr/bin:/bin"}
        self.env["XDG_CONFIG_HOME"] = str(t / "no-tea")
        for k in ("YMIR_FORGES", "PROJECTS_YAML", "GH_REPO", "GH_HOST", "YMIR_SMITH", "YMIR_GH_REAL"):
            self.env.pop(k, None)

    def tearDown(self):
        self.tmp.cleanup()

    def checkout(self, path, url):
        subprocess.run(["git", "init", "-q", "-b", "eindri/y", str(path)], check=True)
        subprocess.run(["git", "-C", str(path), "remote", "add", "origin", url], check=True)
        return path

    def gh(self, *args, cwd=None, door="road/gh", **env):
        return subprocess.run([str(FORGE / door), *args], cwd=cwd or self.forge_repo, capture_output=True,
                              text=True, env={**self.env, **env}, timeout=60)

    def test_github_stays_with_the_real_gh(self):
        r = self.gh("pr", "view", "7", cwd=self.github_repo)
        self.assertEqual(r.stdout.strip(), "real-gh pr view 7", r.stderr)

    def test_no_forges_file_changes_nothing(self):
        r = self.gh("pr", "view", "7", YMIR_HOME=str(Path(self.tmp.name) / "empty"))
        self.assertEqual(r.stdout.strip(), "real-gh pr view 7", r.stderr)

    def test_remote_url_chooses_the_forge(self):
        r = self.gh("pr", "view", "1", "--json", "number,headRefName,mergeable,state,statusCheckRollup")
        got = json.loads(r.stdout)
        self.assertEqual((got["headRefName"], got["mergeable"], got["state"]), ("eindri/x", "MERGEABLE", "OPEN"))
        self.assertEqual(got["statusCheckRollup"][0]["state"], "SUCCESS")

    def test_slug_and_url_reach_the_forge_from_anywhere(self):
        for args in (["pr", "view", "1", "-R", SLUG, "--json", "title", "-q", ".title"],
                     ["pr", "view", f"https://forge.example.invalid/{SLUG}/pulls/1", "--json", "title", "-q", ".title"]):
            r = self.gh(*args, cwd=self.forge_repo if "-R" in args else self.github_repo)
            self.assertEqual(r.stdout, "a change\n", r.stderr)

    def test_owners_switch_a_slug_before_the_registry_moves(self):
        t = Path(self.tmp.name)
        (t / "home/hodd/identity").mkdir(parents=True)
        (t / "home/hodd/identity/projects.yaml").write_text(
            "projects:\n  - git: {host: github.com, owner: acme, repo: widget}\n")
        args = ("pr", "view", "1", "-R", SLUG, "--json", "number", "-q", ".number")
        self.assertIn("real-gh", self.gh(*args, cwd=self.github_repo).stdout)
        conf = t / "home/config/forges.yaml"
        conf.write_text(conf.read_text() + "    owners: [acme]\n")
        self.assertEqual(self.gh(*args, cwd=self.github_repo).stdout.strip(), "1")

    def test_list_comment_and_checks(self):
        r = self.gh("pr", "list", "--state", "open", "--author", "@me", "--json", "number", "-q", ".[].number")
        self.assertEqual(r.stdout.strip(), "1", r.stderr)
        self.assertEqual(self.gh("pr", "comment", "1", "--body", "verdict: APPROVE").returncode, 0)
        self.assertEqual(Stub.log[-1], ("POST", f"repos/{SLUG}/issues/1/comments", {"body": "verdict: APPROVE"}))
        self.assertEqual(self.gh("pr", "checks", "1").returncode, 0)
        Stub.statuses = [{"context": "local-ci", "status": "pending"}]
        self.assertEqual(self.gh("pr", "checks", "1").returncode, 8)

    def test_merge_writes_its_own_message_and_pins_the_head(self):
        r = self.gh("pr", "merge", "1", "--squash", "--delete-branch", "--match-head-commit", "a" * 40)
        self.assertEqual(r.returncode, 0, r.stderr)
        sent = Stub.log[-1][2]
        self.assertEqual((sent["Do"], sent["head_commit_id"], sent["delete_branch_after_merge"]),
                         ("squash", "a" * 40, True))
        self.assertTrue(sent["MergeMessageField"])
        view = self.gh("pr", "view", "1", "--json", "mergeCommit", "-q", ".mergeCommit.oid")
        self.assertEqual(view.stdout.strip(), "f" * 40)

    def test_api_paths_are_carried(self):
        r = self.gh("api", f"repos/{SLUG}/pulls/1", "--jq", ".head.ref + \" \" + .base.ref")
        self.assertEqual(r.stdout.strip(), "eindri/x main", r.stderr)
        r = self.gh("api", "-X", "POST", f"repos/{SLUG}/statuses/{'a' * 40}", "-f", "state=success")
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_a_tea_login_serves_when_there_is_no_token_file(self):
        t = Path(self.tmp.name)
        (t / "home/token").unlink()
        (t / "xdg/tea").mkdir(parents=True)
        (t / "xdg/tea/config.yml").write_text(
            "logins:\n  - name: x\n    url: https://forge.example.invalid\n    token: stub-token\n")
        r = self.gh("pr", "view", "1", "--json", "number", "-q", ".number", XDG_CONFIG_HOME=str(t / "xdg"))
        self.assertEqual(r.stdout.strip(), "1", r.stderr)

    def test_git_credential_answers_only_for_the_forge(self):
        def ask(host):
            return subprocess.run(["python3", str(FORGE / "forge_road.py"), "credential", "get"], env=self.env,
                                  input=f"protocol=https\nhost={host}\n", capture_output=True, text=True).stdout
        self.assertIn("password=stub-token", ask("forge.example.invalid"))
        self.assertEqual(ask("github.com"), "")

    def tea(self, line):
        """The smith's tea over a made-up real tea: (refused, what reached the real one)."""
        real = Path(self.tmp.name) / "bin/tea"
        real.write_text('#!/bin/sh\necho "real-tea $*"\n')
        real.chmod(0o755)
        r = subprocess.run([str(FORGE / "smith-bin/tea"), *line.split()], env=self.env, capture_output=True,
                           text=True)
        return r.returncode, r.stdout.strip()

    def test_a_smiths_tea_does_not_ship(self):
        # every name tea 0.16.0 prints for a ship act, and a flag put before the verb
        acts = [f"{g} {v} 3" for g in ("pr", "pull", "pulls")
                for v in ("merge", "m", "approve", "lgtm", "a", "close", "reopen", "open", "clean", "review", "reject")]
        acts += [f"{g} {v} o/r" for g in ("repos", "repo") for v in ("delete", "rm")]
        acts += [f"{g} {v} v1" for g in ("releases", "release", "r") for v in ("create", "c", "delete", "rm")]
        acts += [f"{g} add" for g in ("logins", "login")]
        acts += [f"issues {v} 3" for v in ("close", "reopen", "open")]
        acts += ["pulls --repo o/r merge 3", "pr --login x m 3", "pr -r o/r lgtm 3", "--debug pr merge 3",
                 "r --repo o/r delete v1", "pr 3 merge", "api repos/o/r", "admin users list", "ssh-keys add"]
        for line in acts:
            with self.subTest(line):
                self.assertEqual(self.tea(line), (1, ""))

    def test_a_smiths_tea_still_reads_and_opens(self):
        for line in ("pr", "pr list --repo o/r", "pulls ls", "pr 3", "pr 3 --repo o/r -o json", "pr create -t x",
                     "pull checkout 3", "issues list", "comment 3 looks-good", "releases ls", "login list",
                     "whoami", "--help", "pr --help"):
            with self.subTest(line):
                self.assertEqual(self.tea(line), (0, f"real-tea {line}"))

    def test_the_rollup_keeps_the_newest_status_of_each_context(self):
        Stub.statuses = [{"id": 2, "context": "ci", "status": "success", "created_at": "2026-01-01T00:05:00Z"},
                         {"id": 1, "context": "ci", "status": "pending", "created_at": "2026-01-01T00:00:00Z"}]
        r = self.gh("pr", "view", "1", "--json", "statusCheckRollup", "-q", ".statusCheckRollup[].state")
        self.assertEqual(r.stdout.split(), ["SUCCESS"], r.stderr)

    def test_claim_guard_knows_a_repository_on_the_forge(self):
        text = (ROOT / "bin/gates/guards/claim-guard.sh").read_text()
        line = next(x for x in text.splitlines() if x.startswith("slug="))
        for url in (f"git@forge.example.invalid:{SLUG}.git", f"https://forge.example.invalid/{SLUG}",
                    f"https://github.com/{SLUG}.git", f"ssh://git@forge.example.invalid:22/{SLUG}.git"):
            r = subprocess.run(["bash", "-c", line + '\nprintf %s "$slug"'], env={**self.env, "url": url},
                               capture_output=True, text=True)
            self.assertEqual(r.stdout, SLUG, url)

    def test_the_identity_guard_names_the_owner_on_the_forge(self):
        text = (ROOT / "bin/gates/guards/pr-identity-guard.sh").read_text()
        line = next(x for x in text.splitlines() if x.startswith("owner="))
        for url in (f"git@forge.example.invalid:{SLUG}.git", f"https://forge.example.invalid/{SLUG}.git"):
            subprocess.run(["git", "-C", str(self.forge_repo), "remote", "set-url", "origin", url], check=True)
            r = subprocess.run(["bash", "-c", line + '\nprintf %s "$owner"'], cwd=self.forge_repo, env=self.env,
                               capture_output=True, text=True)
            self.assertEqual(r.stdout, "acme", url)

    def test_a_missing_token_is_said_not_guessed(self):
        (Path(self.tmp.name) / "home/token").unlink()
        r = self.gh("pr", "view", "1")
        self.assertEqual(r.returncode, 1)
        self.assertIn("not logged in to forge.example.invalid", r.stderr)

    def test_a_smith_is_refused_on_the_forge_too(self):
        for door in ("road/gh", "smith-bin/gh"):
            path = f"{FORGE / 'smith-bin'}:{self.env['PATH']}"
            r = self.gh("pr", "merge", "1", "--squash", door=door, YMIR_SMITH="s", PATH=path)
            self.assertEqual(r.returncode, 1, door)
            self.assertIn("reviewer's act", r.stderr)
        self.assertEqual(Stub.log, [])
        r = self.gh("pr", "view", "1", "--json", "number", "-q", ".number", door="smith-bin/gh", YMIR_SMITH="s")
        self.assertEqual(r.stdout.strip(), "1", r.stderr)

    def test_pr_open_door_opens_on_the_forge(self):
        body = Path(self.tmp.name) / "body.md"
        body.write_text("a plain body\n")
        clone = Path(self.tmp.name) / "tree"
        subprocess.run(["git", "clone", "-q", str(ROOT), str(clone)], check=True)
        # the door runs from its own tree: a throwaway copy whose origin is the forge
        subprocess.run(["rsync", "-a", "--exclude=.git", "--exclude=.yggdrasil", f"{ROOT}/bin/", f"{clone}/bin/"],
                       check=True)
        subprocess.run(["git", "-C", str(clone), "remote", "set-url", "origin",
                        f"https://forge.example.invalid/{SLUG}.git"], check=True)
        r = subprocess.run(["bash", str(clone / "bin/forge/pr-open.sh"), "--role", "coder", "--house", "h",
                            "--fleet", "f", "--errand", "e", "--authority", "a", "--proves", "p",
                            "--title", "a change", "--body-file", str(body)],
                           capture_output=True, text=True, env=self.env, timeout=120)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn(f"/{SLUG}/pulls/2", r.stdout)
        self.assertIn("a plain body", Stub.prs[2]["body"])


if __name__ == "__main__":
    unittest.main()
