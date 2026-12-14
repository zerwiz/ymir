#!/usr/bin/env python3
# card:
#   id: forge
#   does: answer the house's gh pull request calls on a Forgejo repository, chosen by its remote
#   when: Forgejo; a second forge; pull request on Forgejo; which forge holds a repository
#   run: bin/forge/forge.py route pr list
#   reason: no door spoke to a second forge; every PR door called gh, which answers GitHub only
#   effect: write, network
#   test: bin/forge/tests/test_forge.sh
# end card
"""forge.py — the second forge behind the house's PR road: a Forgejo remote answers the `gh` words.

Every PR door of the house speaks `gh`. A repository that lives on Forgejo keeps those words: the
dispatcher (bin/forge/forge-bin/gh) asks this file which forge a call is for, and a Forgejo call is
answered here through the Forgejo API, in gh's own JSON shape. GitHub stays the default: a home with
no forges file, or a repository no row claims, goes to the real gh untouched.

WHICH FORGE, per repository, in this order:
  1. a host written in the call (-R host/owner/repo, or a pull request URL);
  2. the origin URL of the clone the call runs in, when it is that repository;
  3. the home's forges file, `repos:` (owner/name) or `owners:`;
  otherwise GitHub. A call that names no repository takes YMIR_FORGE_REPO, else the clone's origin.

THE FORGES FILE is the operator's own: $YMIR_HOME/config/forges.yaml (YMIR_FORGES_FILE overrides).

    forges:
      - host: git.example.invalid          # the forge's host, as the clone's origin spells it
        api: https://git.example.invalid/api/v1   # optional; this is the default
        login: <the operator's login there>
        token_file: hodd/secrets/forge.env # relative to the home; KEY=value lines, or the bare token
        token_key: FORGE_TOKEN
        repos: [owner/name]
        owners: []

The token is read from that path at the moment of the call (YMIR_FORGE_TOKEN overrides); it is never
written into a clone, printed or passed on a command line.

    forge.py route <gh args…>        # exit 0 and print the host when the call is for a forge, else exit 1
    forge.py gh <gh args…>           # answer the call on the forge
    forge.py host <owner/repo>       # the forge host that claims it, else exit 1
    forge.py logins                  # the forge logins the file names
    forge.py credential get          # a git credential helper for the forge hosts
"""
from __future__ import annotations

import base64
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

PAGE = 50


class ForgeError(Exception):
    def __init__(self, message: str, code: int = 1):
        super().__init__(message)
        self.code = code


# ── the home and its forges ────────────────────────────────────────────────
def ymir_home() -> Path:
    env = os.environ.get("YMIR_HOME")
    if env:
        return Path(env).expanduser()
    home = Path(os.environ.get("HOME", "~")).expanduser()
    rec = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config") / "ymir" / "home"
    try:
        first = rec.read_text(encoding="utf-8").splitlines()[0].strip()
        if first:
            return Path(first).expanduser()
    except (OSError, IndexError):
        pass
    return home / "Documents" / "ymirhome"


def forges_file() -> Path:
    return Path(os.environ.get("YMIR_FORGES_FILE") or ymir_home() / "config" / "forges.yaml")


def forges() -> list[dict]:
    path = forges_file()
    if not path.exists():
        return []
    try:
        import yaml

        doc = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
    except Exception as exc:  # a broken file must be loud, never a silent fall-back to GitHub
        raise ForgeError(f"forge: {path} cannot be read ({exc.__class__.__name__})") from exc
    return [f for f in (doc.get("forges") or []) if isinstance(f, dict) and f.get("host")]


def forge_for_host(host: str) -> dict | None:
    host = (host or "").lower()
    for f in forges():
        if str(f["host"]).lower() == host:
            return f
    return None


def forge_for_slug(slug: str) -> dict | None:
    slug = (slug or "").lower()
    owner = slug.split("/")[0]
    for f in forges():
        if slug in [str(r).lower() for r in f.get("repos") or []]:
            return f
    for f in forges():
        if owner and owner in [str(o).lower() for o in f.get("owners") or []]:
            return f
    return None


# ── which repository is the call about ─────────────────────────────────────
def parse_remote(url: str) -> tuple[str, str]:
    """(host, owner/repo) of a remote or web URL; ('', '') when it names no host."""
    url = (url or "").strip()
    m = re.match(r"^[a-z+]+://(?:[^@/]*@)?([^/]+)/(.+)$", url) or re.match(r"^(?:[^@/]+@)([^:/]+):(.+)$", url)
    if not m:
        return "", ""
    host, path = m.group(1), m.group(2)
    if "://" in url and url.split("://", 1)[0] == "ssh":
        host = re.sub(r":\d+$", "", host)
    parts = path.split("?")[0].strip("/").removesuffix(".git").split("/")
    return host.lower(), "/".join(parts[:2]) if len(parts) >= 2 else ""


def origin() -> tuple[str, str]:
    try:
        r = subprocess.run(["git", "remote", "get-url", "origin"], capture_output=True, text=True, timeout=15)
    except (OSError, subprocess.SubprocessError):
        return "", ""
    return parse_remote(r.stdout) if r.returncode == 0 else ("", "")


def repo_arg(value: str) -> tuple[str, str]:
    if "://" in value or "@" in value:
        return parse_remote(value)
    parts = value.strip("/").removesuffix(".git").split("/")
    if len(parts) == 3:
        return parts[0].lower(), f"{parts[1]}/{parts[2]}"
    return "", "/".join(parts[:2])


def named_in(argv: list[str]) -> tuple[str, str]:
    """The repository the call itself names, before any clone or environment is asked."""
    for i, a in enumerate(argv):
        if a in ("-R", "--repo") and i + 1 < len(argv):
            return repo_arg(argv[i + 1])
        if a.startswith("--repo="):
            return repo_arg(a[7:])
    if argv[:1] == ["pr"]:
        for a in argv[2:]:
            if re.match(r"^https?://[^/]+/[^/]+/[^/]+/pulls?/\d+", a):
                return parse_remote(a)
    if argv[:1] == ["repo"] and len(argv) > 2 and not argv[2].startswith("-"):
        return repo_arg(argv[2])
    if argv[:1] == ["api"]:
        for a in argv[1:]:
            m = re.match(r"^/?repos/([^/{}]+)/([^/?{}]+)", a)
            if m:
                return "", f"{m.group(1)}/{m.group(2)}"
    return "", ""


def target(argv: list[str]) -> tuple[dict | None, str]:
    """(the forge row or None for GitHub, owner/repo)."""
    host, slug = named_in(argv)
    if host:
        return forge_for_host(host), slug
    if not slug and os.environ.get("YMIR_FORGE_REPO"):
        host, slug = repo_arg(os.environ["YMIR_FORGE_REPO"])
        if host:
            return forge_for_host(host), slug
    ohost, oslug = origin()
    if not slug:
        if os.environ.get("GH_REPO"):
            host, slug = repo_arg(os.environ["GH_REPO"])
            if host:
                return forge_for_host(host), slug
        else:
            return (forge_for_host(ohost) if ohost else None), oslug
    if ohost and oslug.lower() == slug.lower():
        return forge_for_host(ohost), slug
    return forge_for_slug(slug), slug


# ── the API ────────────────────────────────────────────────────────────────
def token(forge: dict) -> str:
    env = os.environ.get("YMIR_FORGE_TOKEN")
    if env:
        return env
    ref = str(forge.get("token_file") or "")
    if not ref:
        raise ForgeError(f"forge: HTTP 401 — no token_file is named for {forge['host']} in {forges_file()}")
    path = Path(os.path.expanduser(ref))
    if not path.is_absolute():
        path = ymir_home() / path
    try:
        lines = [l.strip() for l in path.read_text(encoding="utf-8").splitlines()]
    except OSError:
        raise ForgeError(f"forge: HTTP 401 — the token for {forge['host']} is not there yet ({ref})") from None
    key = str(forge.get("token_key") or "")
    for line in lines:
        if not line or line.startswith("#"):
            continue
        name, sep, value = line.removeprefix("export ").partition("=")
        if key and sep and name.strip() == key:
            return value.strip().strip("\"'")
        if not key and not sep:
            return line
    raise ForgeError(f"forge: HTTP 401 — {ref} holds no {key or 'token'}")


class Api:
    def __init__(self, forge: dict, slug: str = ""):
        self.forge = forge
        self.slug = slug
        self.base = str(forge.get("api") or f"https://{forge['host']}/api/v1").rstrip("/")

    def call(self, method: str, path: str, data=None, raw: bool = False):
        req = urllib.request.Request(self.base + "/" + path.lstrip("/"), method=method)
        req.add_header("Authorization", "token " + token(self.forge))
        req.add_header("Accept", "application/json")
        body = None
        if data is not None:
            body = json.dumps(data).encode()
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, body, timeout=60) as res:
                text = res.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as exc:
            try:
                detail = json.loads(exc.read().decode()).get("message", "")
            except Exception:
                detail = ""
            raise ForgeError(f"forge: HTTP {exc.code}: {detail or exc.reason} ({method} {path})") from None
        except (urllib.error.URLError, TimeoutError, ConnectionError) as exc:
            raise ForgeError(f"forge: error connecting to {self.forge['host']}: {getattr(exc, 'reason', exc)}") from None
        if raw:
            return text
        return json.loads(text) if text.strip() else None

    def repo(self, tail: str = "") -> str:
        if "/" not in self.slug:
            raise ForgeError("forge: the call names no repository (owner/name)")
        return f"repos/{self.slug}" + (f"/{tail}" if tail else "")

    def pages(self, path: str, limit: int):
        out, page = [], 1
        join = "&" if "?" in path else "?"
        while len(out) < limit:
            got = self.call("GET", f"{path}{join}limit={PAGE}&page={page}") or []
            out += got
            if not got:  # the server may cap a page below ours, so only an empty page ends it
                break
            page += 1
        return out[:limit]


# ── gh's shape ─────────────────────────────────────────────────────────────
def state_of(p: dict) -> str:
    return "MERGED" if p.get("merged") else (p.get("state") or "open").upper()


def is_draft(p: dict) -> bool:
    return bool(p.get("draft")) or bool(re.match(r"^\s*(WIP:|\[WIP\])", p.get("title") or "", re.I))


def rollup(api: Api, sha: str) -> list[dict]:
    states = {"success": "SUCCESS", "pending": "PENDING", "failure": "FAILURE", "error": "ERROR", "warning": "FAILURE"}
    latest: dict[str, dict] = {}
    for s in api.pages(api.repo(f"commits/{sha}/statuses"), 1000):
        ctx = s.get("context") or "default"
        if ctx not in latest or (s.get("id") or 0) > (latest[ctx].get("id") or 0):
            latest[ctx] = s
    return [
        {
            "__typename": "StatusContext",
            "context": ctx,
            "state": states.get((s.get("status") or s.get("state") or "").lower(), "PENDING"),
            "startedAt": s.get("created_at") or "",
            "targetUrl": s.get("target_url") or "",
        }
        for ctx, s in latest.items()
    ]


def field(api: Api, p: dict, name: str):
    head, base, n = p.get("head") or {}, p.get("base") or {}, p.get("number")
    mergeable = "MERGEABLE" if p.get("mergeable") else "CONFLICTING"
    if state_of(p) != "OPEN":
        mergeable = "UNKNOWN"
    simple = {
        "number": lambda: n,
        "title": lambda: p.get("title") or "",
        "body": lambda: p.get("body") or "",
        "url": lambda: p.get("html_url") or "",
        "state": lambda: state_of(p),
        "isDraft": lambda: is_draft(p),
        "headRefName": lambda: head.get("ref") or "",
        "headRefOid": lambda: head.get("sha") or "",
        "baseRefName": lambda: base.get("ref") or "",
        "baseRefOid": lambda: base.get("sha") or "",
        "createdAt": lambda: p.get("created_at"),
        "updatedAt": lambda: p.get("updated_at"),
        "mergedAt": lambda: p.get("merged_at"),
        "closedAt": lambda: p.get("closed_at"),
        "mergeable": lambda: mergeable,
        "mergeStateStatus": lambda: "DRAFT" if is_draft(p) else {"MERGEABLE": "CLEAN", "CONFLICTING": "DIRTY"}.get(mergeable, "UNKNOWN"),
        "mergeCommit": lambda: {"oid": p["merge_commit_sha"]} if p.get("merged") and p.get("merge_commit_sha") else None,
        "labels": lambda: [{"name": l.get("name")} for l in p.get("labels") or []],
        "author": lambda: {"login": (p.get("user") or {}).get("login") or ""},
        "isCrossRepository": lambda: (head.get("repo_id") != base.get("repo_id")),
        "reviewDecision": lambda: "",
        "statusCheckRollup": lambda: rollup(api, head.get("sha") or ""),
        "files": lambda: [
            {"path": f.get("filename"), "additions": f.get("additions", 0), "deletions": f.get("deletions", 0)}
            for f in api.pages(api.repo(f"pulls/{n}/files"), 3000)
        ],
        "comments": lambda: [
            {"author": {"login": (c.get("user") or {}).get("login") or ""}, "body": c.get("body") or "", "createdAt": c.get("created_at")}
            for c in api.pages(api.repo(f"issues/{n}/comments"), 1000)
        ],
    }
    if name not in simple:
        raise ForgeError(f"forge: the field '{name}' is not answered for a Forgejo repository")
    return simple[name]()


# ── the gh words ───────────────────────────────────────────────────────────
VALUE_FLAGS = {
    "-R": "repo", "--repo": "repo", "--json": "json", "-q": "jq", "--jq": "jq", "-t": "title", "--title": "title",
    "-b": "body", "--body": "body", "-F": "body_file", "--body-file": "body_file", "-B": "base", "--base": "base",
    "-H": "head", "--head": "head", "-s": "state", "--state": "state", "-L": "limit", "--limit": "limit",
    "-A": "author", "--author": "author", "--subject": "subject", "--match-head-commit": "match_head",
}
BOOL_FLAGS = {
    "--squash": "squash", "--merge": "merge", "--rebase": "rebase", "-d": "delete_branch",
    "--delete-branch": "delete_branch", "--draft": "draft", "--fill": "fill", "--name-only": "name_only",
}


def parse(args: list[str]) -> tuple[list[str], dict]:
    pos, opt, i = [], {}, 0
    while i < len(args):
        a = args[i]
        flag, eq, inline = a.partition("=") if a.startswith("--") else (a, "", "")
        if flag in VALUE_FLAGS:
            if eq:
                opt[VALUE_FLAGS[flag]] = inline
            else:
                if i + 1 >= len(args):
                    raise ForgeError(f"forge: {flag} needs a value", 2)
                opt[VALUE_FLAGS[flag]] = args[i + 1]
                i += 1
        elif flag in BOOL_FLAGS:
            opt[BOOL_FLAGS[flag]] = True
        elif a.startswith("-"):
            raise ForgeError(f"forge: the flag {flag} is not answered for a Forgejo repository", 2)
        else:
            pos.append(a)
        i += 1
    return pos, opt


def emit(data, jq: str | None) -> None:
    text = json.dumps(data, ensure_ascii=False)
    if not jq:
        print(text)
        return
    r = subprocess.run(["jq", "-r", jq], input=text, capture_output=True, text=True)
    sys.stdout.write(r.stdout)
    if r.returncode != 0:
        raise ForgeError("forge: jq: " + r.stderr.strip(), r.returncode)


def body_of(opt: dict) -> str | None:
    if "body_file" in opt:
        ref = opt["body_file"]
        return sys.stdin.read() if ref == "-" else Path(ref).read_text(encoding="utf-8")
    return opt.get("body")


def git_out(*args: str) -> str:
    r = subprocess.run(["git", *args], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


def find_pr(api: Api, ref: str | None) -> dict:
    if ref:
        m = re.search(r"/pulls?/(\d+)", ref)
        num = m.group(1) if m else (ref.lstrip("#") if ref.lstrip("#").isdigit() else "")
        if num:
            return api.call("GET", api.repo(f"pulls/{num}"))
    branch = ref or git_out("symbolic-ref", "--quiet", "--short", "HEAD")
    hits = [p for p in api.pages(api.repo("pulls?state=all"), 500) if (p.get("head") or {}).get("ref") == branch]
    if not branch or not hits:
        raise ForgeError(f"forge: no pull requests found for branch \"{branch}\"")
    hits.sort(key=lambda p: (p.get("state") != "open", -(p.get("number") or 0)))
    return hits[0]


def pr_list(api: Api, opt: dict) -> None:
    want = (opt.get("state") or "open").lower()
    limit = int(opt.get("limit") or 30)
    server = {"open": "open", "closed": "closed", "merged": "closed", "all": "all"}.get(want)
    if not server:
        raise ForgeError(f"forge: unknown state {want}", 2)
    author = opt.get("author")
    if author == "@me":
        author = api.call("GET", "user")["login"]
    # a filtered list reads past the limit, or the newest unmatched rows would hide the matches
    filtered = bool(author or opt.get("head") or opt.get("base") or want in ("merged", "closed"))
    rows = []
    for p in api.pages(api.repo(f"pulls?state={server}&sort=recentupdate"), 1000 if filtered else limit):
        if want == "merged" and not p.get("merged"):
            continue
        if want == "closed" and p.get("merged"):
            continue
        if author and ((p.get("user") or {}).get("login") or "").lower() != author.lower():
            continue
        if opt.get("head") and (p.get("head") or {}).get("ref") != opt["head"]:
            continue
        if opt.get("base") and (p.get("base") or {}).get("ref") != opt["base"]:
            continue
        rows.append(p)
    rows = rows[:limit]
    if "json" in opt:
        emit([{f: field(api, p, f) for f in opt["json"].split(",")} for p in rows], opt.get("jq"))
        return
    for p in rows:
        print("\t".join([str(p["number"]), p.get("title") or "", (p.get("head") or {}).get("ref") or "", state_of(p)]))


def pr_create(api: Api, opt: dict) -> None:
    head = opt.get("head") or git_out("symbolic-ref", "--quiet", "--short", "HEAD")
    base = opt.get("base") or api.call("GET", api.repo())["default_branch"]
    title, body = opt.get("title"), body_of(opt)
    if opt.get("fill"):
        rng = f"origin/{base}..HEAD"
        subjects = git_out("log", "--reverse", "--format=%s", rng).splitlines()
        title = title or (subjects[0] if len(subjects) == 1 else head)
        if body is None:
            body = git_out("log", "--reverse", "--format=%b", rng) if len(subjects) == 1 else "\n".join(f"- {s}" for s in subjects)
    if not title or not head:
        raise ForgeError("forge: a pull request needs a title and a branch (--title/--fill)", 2)
    if opt.get("draft"):
        title = "WIP: " + title
    made = api.call("POST", api.repo("pulls"), {"head": head, "base": base, "title": title, "body": body or ""})
    print(made["html_url"])


def pr_merge(api: Api, p: dict, opt: dict) -> None:
    methods = [m for m in ("squash", "merge", "rebase") if opt.get(m)]
    if len(methods) != 1:
        raise ForgeError("forge: name one of --squash, --merge or --rebase", 2)
    title = opt.get("subject") or f"{p.get('title')} (#{p['number']})"
    message = body_of(opt)
    # the message is always written here: a server default carries co-author trailers and mailboxes
    data = {"Do": methods[0], "MergeTitleField": title, "MergeMessageField": message if message is not None else (p.get("title") or ""),
            "delete_branch_after_merge": bool(opt.get("delete_branch"))}
    if opt.get("match_head"):
        data["head_commit_id"] = opt["match_head"]
    api.call("POST", api.repo(f"pulls/{p['number']}/merge"), data)


def pr_checks(api: Api, p: dict) -> None:
    roll = rollup(api, (p.get("head") or {}).get("sha") or "")
    if not roll:
        raise ForgeError(f"no checks reported on the '{(p.get('head') or {}).get('ref')}' branch")
    words = {"SUCCESS": "pass", "PENDING": "pending", "FAILURE": "fail", "ERROR": "fail"}
    for c in roll:
        print("\t".join([c["context"], words[c["state"]], "0", c["targetUrl"]]))
    states = {words[c["state"]] for c in roll}
    if "fail" in states:
        raise SystemExit(1)
    if "pending" in states:
        raise SystemExit(8)


def cmd_pr(api: Api, args: list[str]) -> None:
    if not args:
        raise ForgeError("forge: pr needs a verb", 2)
    verb, (pos, opt) = args[0], parse(args[1:])
    ref = pos[0] if pos else None
    if verb == "list":
        return pr_list(api, opt)
    if verb == "create":
        return pr_create(api, opt)
    if verb not in ("view", "merge", "comment", "close", "reopen", "edit", "ready", "checks", "diff"):
        raise ForgeError(f"forge: 'pr {verb}' is not answered for a Forgejo repository", 2)
    p = find_pr(api, ref)
    n = p["number"]
    if verb == "view":
        if "json" in opt:
            return emit({f: field(api, p, f) for f in opt["json"].split(",")}, opt.get("jq"))
        print(f"{p.get('title')} #{n}\n{state_of(p)}\n{p.get('html_url')}\n\n{p.get('body') or ''}")
    elif verb == "merge":
        pr_merge(api, p, opt)
    elif verb == "comment":
        text = body_of(opt)
        if not text:
            raise ForgeError("forge: a comment needs --body or --body-file", 2)
        print(api.call("POST", api.repo(f"issues/{n}/comments"), {"body": text})["html_url"])
    elif verb in ("close", "reopen"):
        api.call("PATCH", api.repo(f"pulls/{n}"), {"state": "closed" if verb == "close" else "open"})
    elif verb == "edit":
        data = {k: v for k, v in (("title", opt.get("title")), ("body", body_of(opt)), ("base", opt.get("base"))) if v is not None}
        api.call("PATCH", api.repo(f"pulls/{n}"), data)
        print(p.get("html_url"))
    elif verb == "ready":
        title = re.sub(r"^\s*(WIP:|\[WIP\])\s*", "", p.get("title") or "", flags=re.I)
        api.call("PATCH", api.repo(f"pulls/{n}"), {"title": title})
    elif verb == "checks":
        pr_checks(api, p)
    elif verb == "diff":
        if opt.get("name_only"):
            for f in field(api, p, "files"):
                print(f["path"])
        else:
            sys.stdout.write(api.call("GET", api.repo(f"pulls/{n}.diff"), raw=True))


def cmd_api(api: Api, args: list[str]) -> None:
    method, path, data, jq, i = "", "", {}, None, 0
    while i < len(args):
        a = args[i]
        if a in ("-X", "--method"):
            method, i = args[i + 1].upper(), i + 2
        elif a in ("-q", "--jq"):
            jq, i = args[i + 1], i + 2
        elif a in ("-f", "--raw-field", "-F", "--field"):
            key, _, value = args[i + 1].partition("=")
            if a in ("-F", "--field"):
                if value.startswith("@"):
                    value = sys.stdin.read() if value == "@-" else Path(value[1:]).read_text(encoding="utf-8")
                elif value in ("true", "false", "null") or re.fullmatch(r"-?\d+", value):
                    value = json.loads(value)
            data[key], i = value, i + 2
        elif a == "--paginate":
            i += 1
        elif a.startswith("-"):
            raise ForgeError(f"forge: the api flag {a} is not answered for a Forgejo repository", 2)
        else:
            path, i = a, i + 1
    path = path.lstrip("/")
    if path == "graphql":
        raise ForgeError("forge: this forge has no GraphQL")
    if "{owner}" in path or "{repo}" in path:
        owner, _, repo = api.slug.partition("/")
        path = path.replace("{owner}", owner).replace("{repo}", repo)
    method = method or ("POST" if data else "GET")
    url = urllib.parse.urlsplit(path)
    query = dict(urllib.parse.parse_qsl(url.query))
    if method == "GET" and re.fullmatch(r"repos/[^/]+/[^/]+/pulls", url.path):
        # the forge's list has no base or head filter, so it is applied here
        rows = api.pages(f"{url.path}?state={query.get('state', 'open')}", 1000)
        if query.get("base"):
            rows = [p for p in rows if (p.get("base") or {}).get("ref") == query["base"]]
        if query.get("head"):
            rows = [p for p in rows if (p.get("head") or {}).get("ref") == query["head"].split(":")[-1]]
        return emit(rows, jq)
    if method == "GET" and re.fullmatch(r"repos/[^/]+/[^/]+/commits/[^/]+/statuses", url.path):
        rows = api.pages(url.path, 1000)
        return emit([{**s, "state": s.get("status") or s.get("state")} for s in rows], jq)
    got = api.call(method, path, data or None)
    emit(got, jq)


def cmd_repo(api: Api, args: list[str]) -> None:
    if args[:1] != ["view"]:
        raise ForgeError(f"forge: 'repo {' '.join(args[:1])}' is not answered for a Forgejo repository", 2)
    rest = args[2:] if len(args) > 1 and not args[1].startswith("-") else args[1:]
    _, opt = parse(rest)
    r = api.call("GET", api.repo())
    perms = r.get("permissions") or {}
    values = {
        "visibility": "PRIVATE" if r.get("private") else "PUBLIC",
        "viewerPermission": "ADMIN" if perms.get("admin") else "WRITE" if perms.get("push") else "READ",
        "nameWithOwner": r.get("full_name"),
        "defaultBranchRef": {"name": r.get("default_branch")},
        "isArchived": bool(r.get("archived")),
        "hasIssuesEnabled": bool(r.get("has_issues")),
        "url": r.get("html_url"),
    }
    if "json" not in opt:
        print(r.get("full_name"))
        return
    missing = [f for f in opt["json"].split(",") if f not in values]
    if missing:
        raise ForgeError(f"forge: the field '{missing[0]}' is not answered for a Forgejo repository")
    emit({f: values[f] for f in opt["json"].split(",")}, opt.get("jq"))


def cmd_gh(argv: list[str]) -> None:
    forge, slug = target(argv)
    if forge is None:
        raise ForgeError("forge: no forge claims this call — it belongs to gh")
    api = Api(forge, slug)
    word, rest = (argv[0] if argv else ""), argv[1:]
    # -R names the repository (already read by target); api takes its own flags
    if word == "pr":
        cmd_pr(api, rest)
    elif word == "api":
        cmd_api(api, rest)
    elif word == "repo":
        cmd_repo(api, rest)
    elif word == "auth" and rest[:1] == ["status"]:
        print(f"{forge['host']}\n  logged in as {api.call('GET', 'user')['login']}")
    else:
        raise ForgeError(f"forge: 'gh {word} {' '.join(rest[:1])}' is not answered for a Forgejo repository", 2)


def cmd_credential(args: list[str]) -> None:
    if args[:1] != ["get"]:  # store and erase are git's to ask; nothing is ever stored
        return
    want = dict(l.split("=", 1) for l in sys.stdin.read().splitlines() if "=" in l)
    forge = forge_for_host(want.get("host", ""))
    if forge and want.get("protocol", "https") == "https":
        print(f"username={forge.get('login') or 'token'}\npassword={token(forge)}")


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0
    cmd, rest = argv[0], argv[1:]
    try:
        if cmd == "route":
            forge, _ = target(rest)
            if forge is None:
                return 1
            print(forge["host"])
        elif cmd == "host":
            forge = forge_for_slug(rest[0]) if rest else None
            if forge is None:
                return 1
            print(forge["host"])
        elif cmd == "logins":
            for f in forges():
                if f.get("login"):
                    print(str(f["login"]).lower())
        elif cmd == "gh":
            cmd_gh(rest)
        elif cmd == "credential":
            cmd_credential(rest)
        else:
            print(f"forge: unknown command {cmd}", file=sys.stderr)
            return 2
    except ForgeError as exc:
        print(exc, file=sys.stderr)
        # 3 is "the file is broken" for route: the dispatcher must refuse, never fall back to gh
        return 3 if cmd == "route" else exc.code
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
