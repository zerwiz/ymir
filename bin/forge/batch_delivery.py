#!/usr/bin/env python3
"""batch_delivery.py — one batch per repository: gather, build once, trial every app on every machine, then one PR.

Home plan 391, *Batched delivery, twice a day*. No agent runs in this road and it costs no tokens. An agent is
called only when a merge conflicts or a check fails, once for each new failure.

  run       the batch: for every repository in the config, merge the ready branches (bin/forge/gather.sh), build
            once, install every app side by side on every machine, check it, remove it. Only when EVERY app of
            EVERY repository passed on EVERY machine is one PR opened per repository.
  urgent    priority-1 security and data fixes: the same merge and trial, then (only with "urgent": {"install":
            true} in the config) the fix is activated on the machines. It never opens a PR.
  mark <errand> security|data    say a finished errand is a priority-1 fix
  unmark <errand>
  status    the batches that wait, and the urgent fixes already on the machines

THE MERGE. This door never merges. The PR it opens is merged by the one merge door after the reviewer's APPROVE
(bin/forge/judge-merge.sh -> bin/agents/pr-seal.sh), with every gate and `.seal-hold` as they are.

THE SCHEDULE. Nothing here enables a timer; the operator turns it on (config/cron.yaml.example).

Config: $YMIR_HOME/config/batch-delivery.json (YMIR_BATCH_CONFIG); shape: config/batch-delivery.json.example. The
operator names the machines there; with none named, nothing is installed and no PR is opened.

Exit: 0 done or nothing to do · 1 a fault or a red batch · 2 usage.
"""

from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print(__doc__)
    raise SystemExit(0)

import fcntl
import hashlib
import json
import os
import re
import shlex
import shutil
import socket
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TIMEOUT = int(os.environ.get("YMIR_BATCH_TIMEOUT") or 3600)
UNREACHABLE = "unreachable"
# A trial is never the running machine: no service restarted, no unit, launcher or key redrawn from a trial folder.
TRIAL_ENV = {"YMIR_FLEET_DEPLOY": "off", "YMIR_RELEASE_RESTART": "off", "YMIR_SKIP_DESKTOP": "1"}
_VALUE = r"""("[^"\n]*"|'[^'\n]*'|[^\s"',;&]+)"""
_KEYWORD = r"(?:token|secret|passw(?:or)?d|api[_-]?key|access[_-]?key|private[_-]?key|client[_-]?key|credential|cookie)"
# Applied in order. Group 1, where there is one, is kept; the rest of the match is replaced.
SECRETS = [re.compile(p) for p in (
    r"(?s)-----BEGIN [A-Z ]*PRIVATE KEY(?: BLOCK)?-----.*?(?:-----END [A-Z ]*PRIVATE KEY(?: BLOCK)?-----|\Z)",
    # a whole header line, whatever its scheme (Bearer, Basic, token, …)
    r"(?i)((?:authorization[\"']?\s*[:=]|\b(?:set-)?cookie:)[ \t]*)[^\r\n]+",
    # NAME=value and name: value, the keyword anywhere in the name; short words only as the name's last part
    rf"(?i)((?:[\w.-]*{_KEYWORD}[\w.-]*|[\w.-]*(?:pass|pwd)|(?:[\w.-]*[_.-])?(?<![A-Za-z0-9])(?:key|auth|sig))"
    rf"(?![A-Za-z0-9])[\"']?\s*[=:]\s*){_VALUE}",
    rf"(?i)(\b(?:{_KEYWORD}|bearer)[\"']?[ \t]+[\"']?)[A-Za-z0-9._~+/=-]{{6,}}",
    r"(?i)(\bbasic[ \t]+)[A-Za-z0-9+/=]{12,}",
    # bare key shapes, named by nothing around them
    r"\b(?:gh[pousr]_[A-Za-z0-9]{16,}|github_pat_\w{16,}|glpat-[\w-]{16,}|sk-[A-Za-z0-9_-]{16,}"
    r"|[sr]k_(?:live|test)_\w{10,}|xox[abprs]-[\w-]{10,}|AIza[\w-]{30,}|(?:AKIA|ASIA)[0-9A-Z]{16}|ya29\.[\w-]{20,}"
    r"|npm_[A-Za-z0-9]{30,}|hf_[A-Za-z0-9]{30,}|SG\.[\w-]{16,}\.[\w-]{16,}|AGE-SECRET-KEY-1[0-9A-Z]{20,}"
    r"|eyJ[\w-]{4,}\.[\w-]{4,}\.[\w-]*|\d{8,10}:[\w-]{35})",
    # credentials in a URL
    r"(://[^/\s:@]*:)[^/\s@]+(?=@)",
    r"(://)[^/\s:@]{16,}(?=@)")]
# Asked on the target machine right before `activate`, which restarts services: 75 a call holds the desk, 76 no
# door to ask (bin/desk/in-call.sh of the running pin, else of the batch).
DESK = ('d="$HOME/ymir-runtime/bin/desk/in-call.sh"; [ -r "$d" ] || d="$BATCH_SRC/bin/desk/in-call.sh"\n'
        '[ -r "$d" ] && held="$(bash "$d" holder)" || exit 76\n'
        '[ -z "$held" ] || exit 75\n')
DESK_HELD = "desk held"


class Fault(Exception):
    pass


def redact(text: str) -> str:
    for pattern in SECRETS:
        text = pattern.sub(lambda m: (m.group(1) if m.re.groups else "") + "[redacted]", text)
    return text


def tail(text: str, limit: int) -> str:
    """Redact FIRST, then cut: a cut can part a value from the name that marks it."""
    return redact(text)[-limit:]


def sh(cmd: list[str], **kw) -> subprocess.CompletedProcess:
    kw.setdefault("timeout", TIMEOUT)
    try:
        return subprocess.run(cmd, capture_output=True, text=True, errors="replace", **kw)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(cmd, 124, "", f"timed out after {kw['timeout']}s")


def home() -> Path:
    env = os.environ.get("YMIR_HOME")
    if env:
        return Path(env).expanduser()
    out = sh(["bash", "-c", '. "$1"; ymir_home_root h; printf %s "$h"', "_", str(ROOT / "bin/vault/hoard-lib.sh")])
    if out.returncode != 0 or not out.stdout.strip():
        raise Fault("the home is unresolved (bin/vault/hoard-lib.sh)")
    return Path(out.stdout.strip())


class Door:
    def __init__(self):
        self.state = Path(os.environ.get("YMIR_BATCH_STATE") or os.environ.get("GATHER_STATE") or home() / "state")
        self.dir = self.state / "batch"
        (self.dir / "p1").mkdir(parents=True, exist_ok=True)
        self.rows: list[tuple[str, str, str]] = []
        self.cfg: dict = {}

    # ── config and records ──────────────────────────────────────────────────
    def load(self) -> None:
        path = Path(os.environ.get("YMIR_BATCH_CONFIG") or home() / "config/batch-delivery.json")
        if not path.is_file():
            raise Fault(f"no config at {path} — copy config/batch-delivery.json.example and name the machines")
        try:
            self.cfg = json.loads(path.read_text())
        except ValueError as exc:
            raise Fault(f"{path} is not JSON: {exc}")
        for repo in self.cfg.get("repos") or []:
            repo["path"] = str(Path(repo["path"]).expanduser())
            repo["name"] = repo.get("name") or Path(repo["path"]).name
        if not self.cfg.get("repos"):
            raise Fault(f"{path} names no repository")

    def read(self, name: str) -> dict:
        try:
            return json.loads((self.dir / f"{name}.json").read_text())
        except (OSError, ValueError):
            return {}

    def write(self, name: str, data: dict) -> None:
        tmp = self.dir / f"{name}.json.tmp"
        tmp.write_text(json.dumps(data, indent=1))
        tmp.replace(self.dir / f"{name}.json")

    def forget(self, name: str) -> None:
        (self.dir / f"{name}.json").unlink(missing_ok=True)

    def row(self, subject: str, result: str, detail: str = "") -> None:
        self.rows.append((subject, result, redact(detail)))

    def log(self, batch: str, name: str, text: str) -> Path:
        p = self.dir / "logs" / batch / (re.sub(r"[^\w.-]", "_", name) + ".log")
        p.parent.mkdir(parents=True, exist_ok=True)
        with p.open("a") as fh:
            fh.write(redact(text).rstrip() + "\n")
        return p

    # ── the one road to an agent ────────────────────────────────────────────
    def call_agent(self, key: str, signature: str, message: str) -> None:
        """A conflict or a failed check, once per new failure. The message carries names and paths, never output."""
        seen = self.dir / "called" / hashlib.sha256(f"{key}|{signature}".encode()).hexdigest()[:24]
        if seen.exists():
            return
        cmd = os.environ.get("YMIR_BATCH_AGENT") or self.cfg.get("agent")
        argv = shlex.split(cmd) if cmd else ["bash", str(ROOT / "bin/voice/rodd-arm.sh"), "tell",
                                             "--from", "script batch-delivery"]
        out = sh(argv + [message], timeout=120)
        if out.returncode != 0:
            self.row(key, "agent not called", tail((out.stderr or out.stdout).strip(), 200))
            return
        seen.parent.mkdir(parents=True, exist_ok=True)
        seen.write_text(message + "\n")

    # ── gather ──────────────────────────────────────────────────────────────
    def gather(self, repo: dict, args: list[str], extra: dict | None = None) -> subprocess.CompletedProcess:
        env = dict(os.environ, GATHER_REPO=repo["path"], GATHER_STATE=str(self.state), **(extra or {}))
        if repo.get("gate"):
            gate = self.dir / f"gate-{repo['name']}.sh"
            gate.write_text(f"#!/usr/bin/env bash\ncat >/dev/null\n{repo['gate']}\n")
            env["GATHER_GATES"] = str(gate)
        door = os.environ.get("YMIR_BATCH_GATHER") or str(ROOT / "bin/forge/gather.sh")
        return sh(["bash", door, *args], env=env)

    def finished(self, repo: dict) -> list[str]:
        out = self.gather(repo, ["--list-finished"])
        if out.returncode != 0:
            raise Fault(f"{repo['name']}: cannot list the finished branches: {tail(out.stderr.strip(), 300)}")
        return re.findall(r'^\s+"([^"]+)",', out.stdout, re.M)

    def manifest(self, batch: str) -> dict:
        try:
            lines = (self.state / "gather" / f"{batch}.manifest").read_text().splitlines()
        except OSError:
            return {}
        return dict(l.split("=", 1) for l in lines if l.startswith(("worktree=", "base=", "pr=")))

    def merged(self, repo: dict, rec: dict, args: list[str]) -> dict | None:
        """Merge and gate. A waiting batch is resumed with --continue. Returns the record with its head, or None."""
        key = repo["name"]
        batch = rec.get("batch")
        if batch and not Path(self.manifest(batch).get("worktree", "/nonexistent")).is_dir():
            batch = None
        out = self.gather(repo, ["--continue", batch, "--no-pr"] if batch else [*args, "--no-pr"])
        found = re.search(r"^gather: batch (\S+) in ", out.stdout, re.M)
        batch = batch or (found.group(1) if found else None)
        if not batch:
            self.row(key, "gather refused", tail(out.stderr.strip(), 300))
            self.call_agent(key, "gather", f"batch delivery: the gather of {key} refused before a batch was made. "
                                           f"Run bin/forge/gather.sh --list-finished for {repo['path']} and mend it.")
            return None
        log = self.log(batch, f"{key}-gather", out.stdout + out.stderr)
        wt = self.manifest(batch).get("worktree", "")
        rec = {"batch": batch, "worktree": wt}
        if out.returncode == 4:
            self.row(key, "nothing", "the batch changes nothing against the base")
            self.retire(repo, batch)
            return {}
        if out.returncode != 0:
            stage = "conflict" if out.returncode == 3 else "gate red"
            head = sh(["git", "-C", wt, "rev-parse", "HEAD"]).stdout.strip()
            self.row(key, stage, f"batch {batch} · {log}")
            self.call_agent(key, f"{batch}|{stage}|{head}",
                            f"batch delivery: {stage} in {key}, batch {batch}. Mend it in {wt}, commit, and leave it: "
                            f"the next run resumes it. Log: {log}")
            return rec
        rec["head"] = sh(["git", "-C", wt, "rev-parse", "HEAD"]).stdout.strip()
        base = self.manifest(batch).get("base", "origin/main")
        rec["base"] = base
        return rec

    def retire(self, repo: dict, batch: str | None) -> None:
        """Close a batch that will never ship: its worktree goes, and its branch unless it holds work of its own
        (an agent's mend commit or a hand-resolved merge). Uncommitted tracked changes keep the worktree."""
        if not batch:
            return
        wt = self.manifest(batch).get("worktree", "")
        git = ["git", "-C", repo["path"]]
        if wt and Path(wt).is_dir():
            dirty = sh(["git", "-C", wt, "status", "--porcelain", "--untracked-files=no"])
            if dirty.returncode != 0 or dirty.stdout.strip() or sh(git + ["worktree", "remove", "--force", wt]).returncode:
                self.row(repo["name"], "batch kept", f"{batch} holds uncommitted changes in {wt}")
                return
        branch = f"refs/heads/yggdrasil/{batch}"
        others = sh(git + ["for-each-ref", "--format=%(refname)", "refs/heads/eindri", "refs/heads/urgent"]).stdout.split()
        span = [branch, "--not", self.base_ref(), *others]
        own = sh(git + ["rev-list", "--no-merges", *span])
        hand = sh(git + ["log", "--merges", "--cc", "--format=", *span])
        if own.returncode == 0 and hand.returncode == 0 and not own.stdout.strip() and not hand.stdout.strip():
            sh(git + ["branch", "-q", "-D", branch.removeprefix("refs/heads/")])

    def base_ref(self) -> str:
        return f"{os.environ.get('GATHER_REMOTE') or 'origin'}/{os.environ.get('GATHER_BASE') or 'main'}"

    def landed(self, repo: dict, sha: str) -> bool:
        """The commit's content is in the base: an ancestor of it, or (a squash) a merge that changes nothing."""
        git, base = ["git", "-C", repo["path"]], self.base_ref()
        if sh(git + ["merge-base", "--is-ancestor", sha, base]).returncode == 0:
            return True
        merged = sh(git + ["merge-tree", "--write-tree", base, sha])
        tree = sh(git + ["rev-parse", f"{base}^{{tree}}"]).stdout.strip()
        return merged.returncode == 0 and merged.stdout.split()[:1] == [tree]

    def still_carried(self, repo: dict, on: dict, dry: bool) -> dict:
        """The urgent fixes on the machines that are not in the base yet. Every later urgent build carries them,
        from a branch of its own (urgent/<errand>), so shipping the errand's PR cannot roll the machines back."""
        if not on:
            return {}
        remote, _, branch = self.base_ref().partition("/")
        sh(["git", "-C", repo["path"], "fetch", "-q", remote, branch])
        kept = {}
        for errand, sha in on.items():
            if not self.landed(repo, sha):
                kept[errand] = sha
            elif not dry:
                sh(["git", "-C", repo["path"], "update-ref", "-d", f"refs/heads/urgent/{errand}"])
        return kept

    # ── machines ────────────────────────────────────────────────────────────
    def machines(self) -> list[dict]:
        try:
            fleet = json.loads(Path(os.environ.get("YMIR_FLEET_REGISTRY") or home() / "hodd/data/fleet.json")
                               .read_text()).get("hosts") or {}
        except (OSError, ValueError):
            fleet = {}
        me = os.environ.get("YMIR_HOST") or socket.gethostname().split(".")[0].lower()
        out = []
        for m in self.cfg.get("machines") or []:
            m = {"name": m} if isinstance(m, str) else dict(m)
            row = fleet.get(m["name"]) or {}
            m.setdefault("local", m["name"] == me)
            if not m["local"] and not m.get("ssh"):
                addr = row.get("tailnet") or row.get("lan")
                m["ssh"] = f"{row['user']}@{addr}" if row.get("user") and addr else ""
            out.append(m)
        return out

    def remote(self, machine: dict, script: str, stdin_file: Path | None = None) -> subprocess.CompletedProcess:
        """Run a bash script on a machine. With stdin_file, the script is the command and the file its input."""
        if machine["local"]:
            argv = ["bash", "-c", script]
        else:
            if not machine.get("ssh"):
                return subprocess.CompletedProcess([], 255, "", "the fleet registry gives no ssh road")
            argv = ["bash", "-c", '. "$1"; road_ssh_opts o; shift; exec "$(road_ssh_bin)" "${o[@]}" "$@"', "_",
                    str(ROOT / "bin/fleet/road-lib.sh"), machine["ssh"], "bash -c " + shlex.quote(script)]
        with open(stdin_file or os.devnull, "rb") as fh:
            try:
                p = subprocess.run(argv, stdin=fh, capture_output=True, timeout=TIMEOUT)
            except subprocess.TimeoutExpired:
                return subprocess.CompletedProcess(argv, 124, "", f"timed out after {TIMEOUT}s")
        return subprocess.CompletedProcess(argv, p.returncode, p.stdout.decode(errors="replace"),
                                           p.stderr.decode(errors="replace"))

    def on_machine(self, machine: dict, repo: dict, rec: dict, ship: Path, verb: str,
                   skip: frozenset = frozenset()) -> list[tuple[str, str]]:
        """verb `trial`: install, check, remove each app. verb `activate`: put the proved build in place.
        Returns [(app, "pass" | why)] and always removes the trial directory."""
        name, batch = machine["name"], rec["batch"]
        apps = [a for a in repo["apps"] if f"{a['name']}@{name}" not in skip]
        if not apps:
            return []
        guard = DESK if verb == "activate" else ""
        trial = f'"${{XDG_STATE_HOME:-$HOME/.local/state}}/ymir/batch-trial/{batch}-{re.sub(r"[^A-Za-z0-9_.-]", "_", repo["name"])}-{verb}"'
        env = "".join(f"export {k}={v}\n" for k, v in TRIAL_ENV.items()) if verb == "trial" else ""
        head = (f"set -u\nT={trial}\nexport BATCH_TRIAL=\"$T\" BATCH_SRC=\"$T/src\" BATCH_HEAD={rec['head']} "
                f"BATCH_MACHINE={shlex.quote(name)}\n{env}")
        # The copy keeps the real repository as origin (without credentials): a release built from it must not
        # remember a bundle that is deleted with the trial.
        url = re.sub(r"(://)[^/@]*@", r"\1", sh(["git", "-C", repo["path"], "remote", "get-url", "origin"]).stdout.strip())
        set_url = f' && git -C "$T/src" remote set-url origin {shlex.quote(url)}' if url else ""
        send = self.remote(machine, head + 'rm -rf "$T" && mkdir -p "$T" && cat > "$T/ship.tar" && '
                                           'tar -xf "$T/ship.tar" -C "$T" && git clone -q "$T/batch.bundle" "$T/src" && '
                                           'git -C "$T/src" checkout -q --detach "$BATCH_HEAD" && '
                                           '{ [ ! -f "$T/artifacts.tar" ] || tar -xf "$T/artifacts.tar" -C "$T/src"; }'
                                           + set_url, ship)
        results = []
        if send.returncode != 0:
            why = UNREACHABLE if send.returncode == 255 else "the batch did not arrive"
            self.log(batch, f"{repo['name']}-{name}-send", send.stdout + send.stderr)
            results = [(a["name"], why) for a in apps]
        else:
            for app in apps:
                steps = ["install", "check"] if verb == "trial" else ["activate"]
                result = "pass"
                for step in steps:
                    if not app.get(step):
                        result = f"no {step} command in the config"
                        break
                    out = self.remote(machine, head + 'cd "$BATCH_SRC" || exit 1\n' + guard + app[step])
                    self.log(batch, f"{repo['name']}-{name}-{app['name']}", f"== {step}: exit {out.returncode}\n"
                             + tail(out.stdout, 20000) + tail(out.stderr, 20000))
                    if out.returncode != 0:
                        result = UNREACHABLE if out.returncode == 255 and not machine["local"] else f"{step} failed"
                        if guard and out.returncode in (75, 76):
                            result = DESK_HELD if out.returncode == 75 else "cannot ask the desk (no in-call.sh)"
                        break
                if verb == "trial" and app.get("remove"):
                    gone = self.remote(machine, head + 'cd "$BATCH_SRC" || exit 1\n' + app["remove"])
                    if gone.returncode != 0 and result == "pass":
                        result = "remove failed"
                results.append((app["name"], result))
        if send.returncode != 255:
            self.remote(machine, head + 'rm -rf "$T"')
        return results

    @contextmanager
    def shipped(self, repo: dict, rec: dict):
        """The packed batch, for as long as the machines need it: a full-history bundle is never left behind."""
        try:
            yield self.pack(repo, rec)
        finally:
            shutil.rmtree(self.dir / "ship" / rec["batch"], ignore_errors=True)

    def pack(self, repo: dict, rec: dict) -> Path:
        """One file per batch for every machine: the batch head as a bundle, and the built artifacts."""
        wt = rec["worktree"]
        out = self.dir / "ship" / rec["batch"]
        out.mkdir(parents=True, exist_ok=True)
        names = ["batch.bundle"]
        steps = [["git", "-C", wt, "bundle", "create", str(out / "batch.bundle"), "HEAD"]]
        if repo.get("artifacts"):
            names.append("artifacts.tar")
            steps.append(["tar", "-cf", str(out / "artifacts.tar"), "-C", wt, "--", *repo["artifacts"]])
        steps.append(["tar", "-cf", str(out / "ship.tar"), "-C", str(out), *names])
        for cmd in steps:
            done = sh(cmd)
            if done.returncode != 0:
                raise Fault(f"{repo['name']}: cannot pack the batch: {tail(done.stderr.strip(), 300)}")
        return out / "ship.tar"

    def across(self, repo: dict, rec: dict, ship: Path, verb: str,
               skip: frozenset = frozenset()) -> list[tuple[str, str, str]]:
        machines = self.machines()
        with ThreadPoolExecutor(max_workers=max(1, len(machines))) as pool:
            got = list(pool.map(lambda m: (m["name"], self.on_machine(m, repo, rec, ship, verb, skip)), machines))
        return [(name, app, result) for name, results in got for app, result in results]

    def build_and_trial(self, repo: dict, rec: dict) -> bool:
        key, batch, wt = repo["name"], rec["batch"], rec["worktree"]
        if not repo.get("apps"):
            self.row(key, "no apps", "the config names no app for this repository, so nothing proves the batch")
            return False
        if not self.machines():
            self.row(key, "no machines", "the config names no machine — nothing installed, no PR")
            return False
        if repo.get("build"):
            nice = ROOT / "bin/agents/build-nice.sh"
            cmd = ["bash", str(nice), "--", "bash", "-c", repo["build"]] if nice.is_file() else ["bash", "-c", repo["build"]]
            out = sh(cmd, cwd=wt)
            log = self.log(batch, f"{key}-build", tail(out.stdout, 20000) + tail(out.stderr, 20000))
            if out.returncode != 0:
                self.row(key, "build red", f"batch {batch} · {log}")
                self.call_agent(key, f"{batch}|build|{rec['head']}",
                                f"batch delivery: the build of {key} failed, batch {batch}. Mend it in {wt}, commit, "
                                f"and leave it: the next run resumes it. Log: {log}")
                return False
        with self.shipped(repo, rec) as ship:
            results = self.across(repo, rec, ship, "trial")
        for machine, app, result in results:
            self.row(f"{key}/{app}@{machine}", "pass" if result == "pass" else "RED", "" if result == "pass" else result)
        failed = sorted(f"{a}@{m}" for m, a, r in results if r not in ("pass", UNREACHABLE))
        if failed:
            logs = self.dir / "logs" / batch
            self.call_agent(key, f"{batch}|trial|{rec['head']}|{','.join(failed)}",
                            f"batch delivery: the trial of {key} failed ({', '.join(failed)}), batch {batch}. Mend it in "
                            f"{wt}, commit, and leave it: the next run resumes it. Logs: {logs}")
        return all(r == "pass" for _, _, r in results)

    # ── the verbs ───────────────────────────────────────────────────────────
    def run(self, dry: bool) -> int:
        ready: list[tuple[dict, dict]] = []
        red = False
        for repo in self.cfg["repos"]:
            key = repo["name"]
            rec = self.read(f"run-{key}")
            waiting = [] if rec.get("batch") else self.finished(repo)
            if not rec.get("batch") and not waiting:
                self.row(key, "nothing", "no finished branch waits")
                continue
            if dry:
                self.row(key, "would gather", f"resume {rec['batch']}" if rec.get("batch") else " ".join(waiting))
                continue
            rec = self.merged(repo, rec, ["--finished"])
            if rec is None:
                red = True
                continue
            if not rec:
                self.forget(f"run-{key}")
                continue
            self.write(f"run-{key}", rec)
            if not rec.get("head"):
                red = True
                continue
            if self.build_and_trial(repo, rec):
                ready.append((repo, rec))
            else:
                red = True
        if dry:
            return 0
        # EVERY app of EVERY repository on EVERY machine, or no PR at all.
        if red:
            for repo, _ in ready:
                self.row(repo["name"], "held", "another part of this run is red — no PR is opened")
            return 1
        for repo, rec in ready:
            key = repo["name"]
            args = ["--continue", rec["batch"], "--house", self.cfg.get("house", ""), "--fleet", self.cfg.get("fleet", "")]
            out = self.gather(repo, args, {"GATHER_EXPECT_HEAD": rec["head"]})
            self.log(rec["batch"], f"{key}-pr", out.stdout + out.stderr)
            url = self.manifest(rec["batch"]).get("pr")
            if url:
                self.forget(f"run-{key}")
                self.row(key, "PR opened", f"{url} — merged by the merge door after the reviewer's APPROVE")
            elif out.returncode == 5:
                self.row(key, "base moved", "the batch took the new base; the next run tries that head")
                red = True
            else:
                self.row(key, "PR not opened", tail(out.stderr.strip(), 300))
                red = True
        return 1 if red else 0

    def urgent(self, dry: bool) -> int:
        marked = {p.name for p in (self.dir / "p1").iterdir()}
        red = False
        for repo in self.cfg["repos"]:
            red |= self.urgent_repo(repo, marked, dry)
        if not self.rows:
            self.row("urgent", "nothing", "no marked errand waits" if marked else "no errand is marked priority 1")
        return 1 if red else 0

    def urgent_repo(self, repo: dict, marked: set, dry: bool) -> bool:
        """One repository's urgent fixes. True when something is red."""
        key = repo["name"]
        rec = self.read(f"urgent-{key}")
        if not marked and not rec:
            return False
        on = self.still_carried(repo, rec.get("on") or {}, dry)
        new = {i: sh(["git", "-C", repo["path"], "rev-parse", f"eindri/{i}"]).stdout.strip()
               for i in sorted(marked & set(self.finished(repo)))} if marked else {}
        wanted = {**on, **new}
        if not wanted:
            if rec and not dry:
                self.retire(repo, rec.get("batch"))
                self.forget(f"urgent-{key}")
            return False
        sig = " ".join(f"{i}:{wanted[i]}" for i in sorted(wanted))
        installed = rec.get("installed") or {}
        if all(installed.get(i) == sha for i, sha in wanted.items()):
            if not dry and on != (rec.get("on") or {}):
                self.write(f"urgent-{key}", {**rec, "on": on})
            self.row(key, "on the machines", " ".join(sorted(wanted)))
            return False
        if dry:
            self.row(key, "would fix", " ".join(sorted(wanted)))
            return False
        install = bool((self.cfg.get("urgent") or {}).get("install"))
        if rec.get("sig") != sig:
            self.retire(repo, rec.get("batch"))  # a newer fix set replaces it
            rec = {}
        rec.update(sig=sig, installed=installed, on=on)
        if rec.get("tried") == sig and not install:
            self.row(key, "trial green", 'not put on the machines: "urgent": {"install": true} is not set')
            return False
        # a carried fix is merged from its own branch; a marked one from the errand's
        args = [i if i in new else f"urgent/{i}" for i in sorted(wanted)]
        got = self.merged(repo, rec, args)
        if not got:
            self.write(f"urgent-{key}", {k: v for k, v in rec.items() if k not in ("batch", "worktree", "head")})
            return got is None
        rec.update(got)
        if not got.get("head"):
            rec.pop("head", None)
            self.write(f"urgent-{key}", rec)
            return True
        self.write(f"urgent-{key}", rec)
        # a head already proved (a fix that waits for the desk) is not tried again
        if rec.get("proved") != rec["head"]:
            if not self.build_and_trial(repo, rec):
                return True
            rec.update(proved=rec["head"], tried=sig, done=[])
            self.write(f"urgent-{key}", rec)
        if not install:
            self.row(key, "trial green", 'not put on the machines: "urgent": {"install": true} is not set')
            self.close_urgent(repo, rec)
            return False
        if not self.machines():
            self.row(key, "no machines", "the config names no machine — nothing installed")
            return True
        # Recorded BEFORE the first machine takes it: a half-installed fix is carried like a whole one.
        for errand, sha in wanted.items():
            sh(["git", "-C", repo["path"], "update-ref", f"refs/heads/urgent/{errand}", sha])
        rec["on"] = wanted
        self.write(f"urgent-{key}", rec)
        done = set(rec.get("done") or [])
        with self.shipped(repo, rec) as ship:
            results = self.across(repo, rec, ship, "activate", frozenset(done))
        for machine, app, result in results:
            state = {"pass": "fixed", DESK_HELD: "waits"}.get(result, "RED")
            self.row(f"{key}/{app}@{machine}", state, "" if result == "pass" else result)
            if result == "pass":
                done.add(f"{app}@{machine}")
        rec["done"] = sorted(done)
        if all(r == "pass" for _, _, r in results):
            rec["installed"] = wanted
            self.close_urgent(repo, rec)
            return False
        self.write(f"urgent-{key}", rec)
        if all(r in ("pass", DESK_HELD) for _, _, r in results):
            return False  # the next run puts it on the held desks
        self.call_agent(key, f"{rec['batch']}|activate|{rec['head']}",
                        f"batch delivery: the urgent fix of {key} did not reach every machine, batch "
                        f"{rec['batch']}. Logs: {self.dir / 'logs' / rec['batch']}")
        return True

    def close_urgent(self, repo: dict, rec: dict) -> None:
        self.retire(repo, rec.get("batch"))
        for k in ("batch", "worktree", "head", "proved", "done"):
            rec.pop(k, None)
        self.write(f"urgent-{repo['name']}", rec)

    def status(self) -> int:
        for p in sorted(self.dir.glob("*.json")):
            rec = self.read(p.stem)
            self.row(p.stem, "installed" if rec.get("installed") else "waiting",
                     rec.get("batch") or " ".join(sorted(rec.get("on") or {})))
        for p in sorted((self.dir / "p1").iterdir()):
            self.row(p.name, "priority 1", p.read_text().strip())
        return 0

    def report(self) -> None:
        print(f"batch[{len(self.rows)}]{{subject,result,detail}}:")
        for row in self.rows:
            print("  " + ",".join('"' + " ".join(c.split()).replace('"', "'") + '"' for c in row))


def main(argv: list[str]) -> int:
    verb = argv[0] if argv else ""
    rest = argv[1:]
    dry = "--dry-run" in rest
    rest = [a for a in rest if a != "--dry-run"]
    door = Door()
    if verb in ("mark", "unmark"):
        ok = rest and re.fullmatch(r"[A-Za-z0-9][\w.-]*", rest[0])
        if not ok or (verb == "mark" and (len(rest) != 2 or rest[1] not in ("security", "data"))):
            print("usage: batch-delivery.sh mark <errand> security|data · unmark <errand>", file=sys.stderr)
            return 2
        flag = door.dir / "p1" / rest[0]
        flag.write_text(rest[1] + "\n") if verb == "mark" else flag.unlink(missing_ok=True)
        door.row(rest[0], "priority 1" if verb == "mark" else "unmarked", rest[1] if verb == "mark" else "")
        door.report()
        return 0
    if verb == "status" and not rest:
        rc = door.status()
        door.report()
        return rc
    if verb not in ("run", "urgent") or rest:
        print("usage: batch-delivery.sh run|urgent [--dry-run] · status · mark · unmark", file=sys.stderr)
        return 2
    # One run of a lane at a time; a slow batch never delays the urgent lane.
    with open(door.dir / f"{verb}.lock", "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            door.row(verb, "busy", "the last run of this lane has not ended")
            door.report()
            return 0
        door.load()
        rc = door.run(dry) if verb == "run" else door.urgent(dry)
    door.report()
    return rc


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv[1:]))
    except Fault as exc:
        print(f"error: {exc}", file=sys.stderr)
        raise SystemExit(1)
