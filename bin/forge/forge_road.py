#!/usr/bin/env python3
# card:
#   id: forge-road
#   does: speak the house's gh commands to a Forgejo repository, chosen by the repository's remote URL
#   when: a pull request lives on a second forge; which forge serves this repository
#   run: python3 bin/forge/forge_road.py which [-R <owner/repo>]
#   effect: read, write, network
#   test: bin/forge/tests/test_forge_road.py
#   reason: the PR doors (pr-open, delivery-queue) only speak gh; no door spoke to a second forge
# end card
"""forge_road.py — one PR road, two forges.

  forge_road.py which [gh args…]     print the forge host that serves this call; exit 1 when it is GitHub
  forge_road.py gh <gh args…>        run the gh command: on Forgejo through its API, else the real gh
  forge_road.py credential get       git's credential helper for a forge's host (token by path, never stored):
                                     git config --global credential.https://<host>.helper \
                                       '!python3 ~/ymir-runtime/bin/forge/forge_road.py credential'

The house doors keep calling `gh`. bin/forge/road/gh stands first on their PATH and hands a call for a
Forgejo repository to this file, which answers in gh's own shapes (--json, --jq, --repo).

WHICH FORGE. The repository's remote URL decides. The hosts that are Forgejo are named only in the home,
$YMIR_HOME/config/forges.yaml (YMIR_FORGES overrides the path):

  forges:
    - host: forge.example.invalid          # the host as a remote URL spells it
      kind: forgejo
      api: https://forge.example.invalid   # optional; default https://<host>
      token_file: hodd/secrets/forge.env   # raw token, or KEY=value lines; relative to the home;
                                           # unset or absent: the token of the seat's `tea` login for this host
      token_key: FORGEJO_TOKEN             # default FORGEJO_TOKEN
      aliases: [forge-ssh]                 # optional ssh host aliases that mean this host
      owners: []                           # optional: owners whose slug-only calls belong here

For a call that names only owner/repo: the checkout's own origin when it is that repository, then a
forge's `owners`, then the project registry's git{host,owner,repo}. Anything else is GitHub.
No forges.yaml, no change: every call is GitHub's.
Exit: gh's own codes · 1 on a refusal or an API error · 8 `pr checks` pending · 2 usage.
"""
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

GITHUB = "github.com"


class Refused(Exception):
    pass


# ── the home's word ─────────────────────────────────────────────────────────
def home() -> Path:
    """The operator's home, asked of the one resolver (bin/vault/hoard-lib.sh): never guessed here."""
    if os.environ.get("YMIR_HOME"):
        return Path(os.environ["YMIR_HOME"])
    lib = Path(__file__).resolve().parents[1] / "vault/hoard-lib.sh"
    r = subprocess.run(["bash", "-c", '. "$1" && ymir_home_root h && printf %s "$h"', "bash", str(lib)],
                       capture_output=True, text=True, timeout=30)
    return Path(r.stdout or "/nonexistent")


def forges_path() -> Path:
    return Path(os.environ.get("YMIR_FORGES") or home() / "config/forges.yaml")


def forges() -> list[dict]:
    path = forges_path()
    if not path.is_file():
        return []
    import yaml

    doc = yaml.safe_load(path.read_text()) or {}
    return [f for f in doc.get("forges") or [] if isinstance(f, dict) and f.get("host")]


def forge_for(host: str) -> dict | None:
    host = (host or "").lower()
    for f in forges():
        names = [f["host"], *(f.get("aliases") or [])]
        if host in (str(n).lower() for n in names):
            return f
    return None


def parse_url(url: str) -> tuple[str, str]:
    """(host, owner/repo) of a remote or web URL; ('', '') for a local path."""
    url = (url or "").strip()
    m = re.match(r"^[a-z+]+://(?:[^@/]+@)?([^/:]+)(?::\d+)?/(.+)$", url) or re.match(r"^(?:[^@/]+@)?([^/:]{2,}):(?!//)(.+)$", url)
    if not m:
        return "", ""
    parts = [p for p in m.group(2).split("/") if p]
    if len(parts) < 2:
        return "", ""
    return m.group(1).lower(), f"{parts[0]}/{parts[1].removesuffix('.git')}"


def git(*args: str, cwd: str | None = None) -> str:
    r = subprocess.run(["git", *(["-C", cwd] if cwd else []), *args], capture_output=True, text=True, timeout=60)
    return r.stdout.strip() if r.returncode == 0 else ""


def origin() -> tuple[str, str]:
    return parse_url(git("remote", "get-url", "origin"))


def registry_host(slug: str) -> str:
    path = Path(os.environ.get("PROJECTS_YAML") or home() / "hodd/identity/projects.yaml")
    if not path.is_file():
        return ""
    import yaml

    doc = yaml.load(path.read_text(), Loader=getattr(yaml, "CSafeLoader", yaml.SafeLoader)) or {}
    for row in doc.get("projects") or []:
        g = (row or {}).get("git") or {}
        if f"{g.get('owner', '')}/{g.get('repo', '')}".lower() == slug.lower():
            return str(g.get("host") or GITHUB).lower()
    return ""


def host_of_slug(slug: str) -> str:
    host, mine = origin()
    if host and mine.lower() == slug.lower():
        return host
    # a forge's `owners` is the operator's explicit switch, so it outranks a registry row not yet moved
    owner = slug.split("/")[0].lower()
    for f in forges():
        if owner in (str(o).lower() for o in f.get("owners") or []):
            return f["host"]
    return registry_host(slug) or GITHUB


def resolve(args: list[str]) -> tuple[str, str]:
    """(host, owner/repo) the gh call `args` is aimed at."""
    repo = ""
    for i, a in enumerate(args):
        if a in ("-R", "--repo") and i + 1 < len(args):
            repo = args[i + 1]
        elif a.startswith("--repo="):
            repo = a[7:]
    if not repo:
        for a in args:
            m = re.match(r"^(https?://[^/]+/[^/]+/[^/]+)/(?:pulls?|issues)/\d+", a)
            if m:
                return parse_url(m.group(1))
    if not repo and args[:1] == ["api"]:
        for a in args[1:]:
            m = re.match(r"^/?repos/([^/{}]+/[^/?{}]+)", a)
            if m:
                repo = m.group(1)
                break
    if not repo and args[:2] == ["repo", "view"] and len(args) > 2 and not args[2].startswith("-"):
        repo = args[2]
    repo = repo or os.environ.get("GH_REPO", "")
    if repo:
        if "://" in repo or "@" in repo:
            return parse_url(repo)
        parts = repo.split("/")
        if len(parts) == 3:
            return parts[0].lower(), "/".join(parts[1:])
        return host_of_slug(repo), repo
    if os.environ.get("GH_HOST"):
        return os.environ["GH_HOST"].lower(), origin()[1]
    return origin()


# ── the API ─────────────────────────────────────────────────────────────────
class Forge:
    def __init__(self, conf: dict, slug: str):
        self.conf, self.slug = conf, slug
        self.host = str(conf["host"])
        self.web = str(conf.get("api") or f"https://{self.host}").rstrip("/").removesuffix("/api/v1")
        self._token = None

    def tea_token(self) -> str:
        """The token of the `tea` login for this host, so `tea login add` is the only step a seat needs."""
        base = os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config"
        path = Path(base) / "tea/config.yml"
        if not path.is_file():
            return ""
        import yaml

        for login in (yaml.safe_load(path.read_text()) or {}).get("logins") or []:
            if forge_for(parse_url(f"{str(login.get('url', '')).rstrip('/')}/o/r")[0]) == self.conf:
                return str(login.get("token") or "")
        return ""

    def token(self) -> str:
        if self._token is None:
            ref = self.conf.get("token_file") or ""
            path = Path(ref).expanduser()
            if ref and not path.is_absolute():
                path = home() / ref
            if not ref or not path.is_file():
                self._token = self.tea_token()
                if self._token:
                    return self._token
                self._token = None
                raise Refused(f"not logged in to {self.host}: no token file ({ref or 'token_file is unset in forges.yaml'}) "
                              "and no tea login for it (tea login add)")
            key = self.conf.get("token_key") or "FORGEJO_TOKEN"
            text = path.read_text().strip()
            m = re.search(rf"^\s*(?:export\s+)?{re.escape(key)}=['\"]?([^'\"\s]+)", text, re.M)
            self._token = m.group(1) if m else (text if text and "=" not in text and "\n" not in text else "")
            if not self._token:
                raise Refused(f"not logged in to {self.host}: {ref} holds no {key}")
        return self._token

    def call(self, method: str, path: str, body=None, raw=False):
        req = urllib.request.Request(f"{self.web}/api/v1/{path.lstrip('/')}", method=method,
                                     data=None if body is None else json.dumps(body).encode())
        req.add_header("Authorization", f"token {self.token()}")
        req.add_header("Content-Type", "application/json")
        req.add_header("Accept", "application/json")
        req.add_header("User-Agent", "ymir-forge-road/1")  # a proxy in front of a forge may refuse the default one
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                data = r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            msg = e.read().decode("utf-8", "replace")[:300]
            raise Refused(f"HTTP {e.code}: {msg or e.reason} ({method} {path})") from None
        except (urllib.error.URLError, OSError) as e:
            raise Refused(f"error connecting to {self.host}: {getattr(e, 'reason', e)}") from None
        if raw:
            return data
        return json.loads(data) if data.strip() else None

    def pages(self, path: str, limit: int = 1000, keep=None) -> list:
        out, page, sep = [], 1, "&" if "?" in path else "?"
        while len(out) < limit:
            got = self.call("GET", f"{path}{sep}limit=50&page={page}") or []
            out += [x for x in got if keep is None or keep(x)]
            if len(got) < 50:
                break
            page += 1
        return out[:limit]

    @property
    def base(self) -> str:
        if not self.slug:
            raise Refused(f"no repository named for {self.host}")
        return f"repos/{self.slug}"


# ── gh's shapes ─────────────────────────────────────────────────────────────
def author(u) -> dict:
    return {"login": (u or {}).get("login") or ""}


def checks(f: Forge, sha: str) -> list:
    states = {"success": "SUCCESS", "failure": "FAILURE", "error": "ERROR", "pending": "PENDING", "warning": "FAILURE"}
    # Forgejo lists every status ever set; gh's rollup holds one per context, the newest
    newest = {}
    for s in sorted(f.pages(f"{f.base}/statuses/{sha}") if sha else [],
                    key=lambda s: (str(s.get("created_at") or ""), int(s.get("id") or 0))):
        newest[s.get("context") or "?"] = s
    out = []
    for s in newest.values():
        out.append({"__typename": "StatusContext", "context": s.get("context") or "?",
                    "state": states.get(str(s.get("status") or s.get("state") or "").lower(), "PENDING"),
                    "startedAt": s.get("created_at") or "", "targetUrl": s.get("target_url") or "",
                    "description": s.get("description") or ""})
    return out


def pr_state(p: dict) -> str:
    return "MERGED" if p.get("merged") else str(p.get("state") or "open").upper()


def is_draft(p: dict) -> bool:
    return bool(p.get("draft")) or str(p.get("title") or "").upper().startswith(("WIP:", "[WIP]"))


def comments(f: Forge, n) -> list:
    return [{"author": author(c.get("user")), "body": c.get("body") or "", "createdAt": c.get("created_at"),
             "url": c.get("html_url")} for c in f.call("GET", f"{f.base}/issues/{n}/comments") or []]


def mergeable(p: dict) -> str:
    if pr_state(p) != "OPEN":
        return "UNKNOWN"
    return {True: "MERGEABLE", False: "CONFLICTING"}.get(p.get("mergeable"), "UNKNOWN")


def merge_status(p: dict) -> str:
    if is_draft(p):
        return "DRAFT"
    return {"MERGEABLE": "CLEAN", "CONFLICTING": "DIRTY", "UNKNOWN": "UNKNOWN"}[mergeable(p)]


def head(p, k):
    return ((p.get(k) or {}).get("repo") or {}).get("full_name")


PR_FIELDS = {
    "number": lambda f, p: p["number"],
    "title": lambda f, p: p.get("title") or "",
    "body": lambda f, p: p.get("body") or "",
    "url": lambda f, p: p.get("html_url") or f"{f.web}/{f.slug}/pulls/{p['number']}",
    "state": lambda f, p: pr_state(p),
    "isDraft": lambda f, p: is_draft(p),
    "headRefName": lambda f, p: (p.get("head") or {}).get("ref") or "",
    "headRefOid": lambda f, p: (p.get("head") or {}).get("sha") or "",
    "baseRefName": lambda f, p: (p.get("base") or {}).get("ref") or "",
    "baseRefOid": lambda f, p: (p.get("base") or {}).get("sha") or "",
    "isCrossRepository": lambda f, p: head(p, "head") != head(p, "base"),
    "author": lambda f, p: author(p.get("user")),
    "mergeable": lambda f, p: mergeable(p),
    "mergeStateStatus": lambda f, p: merge_status(p),
    "mergeCommit": lambda f, p: {"oid": p.get("merge_commit_sha")} if p.get("merged") else None,
    "labels": lambda f, p: [{"name": x.get("name")} for x in p.get("labels") or []],
    "createdAt": lambda f, p: p.get("created_at"),
    "updatedAt": lambda f, p: p.get("updated_at"),
    "statusCheckRollup": lambda f, p: checks(f, (p.get("head") or {}).get("sha")),
    "comments": lambda f, p: comments(f, p["number"]),
    "files": lambda f, p: [{"path": x.get("filename"), "additions": x.get("additions"), "deletions": x.get("deletions")}
                           for x in f.pages(f"{f.base}/pulls/{p['number']}/files")],
    "commits": lambda f, p: [commit(c) for c in f.pages(f"{f.base}/pulls/{p['number']}/commits")],
}


def commit(c: dict) -> dict:
    msg = (c.get("commit") or {}).get("message") or ""
    who = (c.get("commit") or {}).get("author") or {}
    first, _, rest = msg.partition("\n")
    return {"oid": c.get("sha"), "messageHeadline": first, "messageBody": rest.strip(),
            "authors": [{"name": who.get("name"), "email": who.get("email"), "login": author(c.get("author"))["login"]}]}


def shape(f: Forge, item: dict, fields: str, table: dict) -> dict:
    out = {}
    for name in fields.split(","):
        if name not in table:
            raise Refused(f"unknown JSON field for {f.host}: {name}")
        out[name] = table[name](f, item)
    return out


def emit(data, jq: str | None) -> None:
    text = json.dumps(data, ensure_ascii=False)
    if not jq:
        print(text)
        return
    # gh prints a string raw, anything else as compact JSON, and a null as nothing
    r = subprocess.run(["jq", "-r", "-c", f'({jq}) | if . == null then "" else . end'], input=text, text=True,
                       capture_output=True)
    sys.stdout.write(r.stdout)
    if r.returncode:
        raise Refused(f"jq: {r.stderr.strip()}")


# ── flags ───────────────────────────────────────────────────────────────────
ALIASES = {"-R": "--repo", "-q": "--jq", "-t": "--title", "-b": "--body", "-F": "--body-file", "-B": "--base",
           "-H": "--head", "-s": "--state", "-L": "--limit", "-d": "--draft", "-A": "--author", "-l": "--label"}
BOOLS = {"--draft", "--fill", "--merge", "--squash", "--rebase", "--delete-branch", "--approve",
         "--request-changes", "--comment", "--undo", "--name-only"}


def flags(args: list[str], aliases: dict) -> tuple[list[str], dict]:
    pos, opt, i = [], {}, 0
    while i < len(args):
        a = args[i]
        eq = None
        if a.startswith("--") and "=" in a:
            a, eq = a.split("=", 1)
        a = aliases.get(a, a)
        if a.startswith("-") and len(a) > 1:
            if eq is not None:
                opt[a] = eq
            elif a in BOOLS:
                opt[a] = True
            elif i + 1 < len(args):
                i += 1
                opt[a] = args[i]
            else:
                raise Refused(f"flag needs a value: {a}")
        else:
            pos.append(a)
        i += 1
    return pos, opt


def body_of(opt: dict) -> str | None:
    if "--body" in opt:
        return opt["--body"]
    path = opt.get("--body-file")
    if path is None:
        return None
    return sys.stdin.read() if path == "-" else Path(path).read_text()


# ── pr ──────────────────────────────────────────────────────────────────────
def pr_list(f: Forge, opt: dict) -> list:
    state = str(opt.get("--state", "open")).lower()
    api = {"open": "open", "closed": "closed", "merged": "closed", "all": "all"}[state]
    me = None
    if opt.get("--author"):
        me = opt["--author"]
        if me == "@me":
            me = f.call("GET", "user")["login"]

    def keep(p):
        return ((state != "merged" or p.get("merged"))
                and (me is None or author(p.get("user"))["login"].lower() == me.lower())
                and ("--head" not in opt or (p.get("head") or {}).get("ref") == opt["--head"])
                and ("--base" not in opt or (p.get("base") or {}).get("ref") == opt["--base"]))

    return f.pages(f"{f.base}/pulls?state={api}&sort=recentupdate", int(opt.get("--limit", 30)), keep)


def current_branch() -> str:
    branch = git("symbolic-ref", "--quiet", "--short", "HEAD")
    if not branch:
        raise Refused("no pull request named and HEAD is on no branch")
    return branch


def find_pr(f: Forge, ref: str | None) -> dict:
    if ref:
        m = re.search(r"/pulls?/(\d+)", ref)
        number = m.group(1) if m else (ref.lstrip("#") if ref.lstrip("#").isdigit() else None)
        if number:
            return f.call("GET", f"{f.base}/pulls/{number}")
    branch = ref or current_branch()
    found = pr_list(f, {"--head": branch, "--state": "all", "--limit": "1"})
    if not found:
        raise Refused(f'no pull requests found for branch "{branch}"')
    return found[0]


def checks_table(rows: list) -> int:
    if not rows:
        print("no checks reported", file=sys.stderr)
        return 1
    words = {"SUCCESS": "pass", "PENDING": "pending", "FAILURE": "fail", "ERROR": "fail"}
    seen = set()
    for c in rows:
        seen.add(words[c["state"]])
        print(f"{c['context']}\t{words[c['state']]}\t0\t{c['targetUrl']}")
    return 1 if "fail" in seen else 8 if "pending" in seen else 0


def cmd_pr(f: Forge, verb: str, args: list[str]) -> int:
    pos, opt = flags(args, ALIASES | ({"-d": "--delete-branch", "-s": "--squash", "-m": "--merge", "-r": "--rebase"}
                                      if verb == "merge" else {}) | ({"-a": "--approve", "-r": "--request-changes",
                                                                      "-c": "--comment"} if verb == "review" else {}))
    ref = pos[0] if pos else None
    jq = opt.get("--jq")
    if verb == "list":
        rows = pr_list(f, opt)
        if "--json" in opt:
            emit([shape(f, p, opt["--json"], PR_FIELDS) for p in rows], jq)
        else:
            for p in rows:
                print(f"{p['number']}\t{p.get('title')}\t{(p.get('head') or {}).get('ref')}\t{pr_state(p)}")
        return 0
    if verb == "create":
        return pr_create(f, opt)
    p = find_pr(f, ref)
    n = p["number"]
    url = PR_FIELDS["url"](f, p)
    if verb == "view":
        if "--json" in opt:
            emit(shape(f, p, opt["--json"], PR_FIELDS), jq)
        else:
            print(f"title:\t{p.get('title')}\nstate:\t{pr_state(p)}\nauthor:\t{author(p.get('user'))['login']}\n"
                  f"number:\t{n}\nurl:\t{url}\n--\n{p.get('body') or ''}")
    elif verb == "checks":
        return checks_table(checks(f, (p.get("head") or {}).get("sha")))
    elif verb == "diff":
        if "--name-only" in opt:
            print("\n".join(x["path"] for x in PR_FIELDS["files"](f, p)))
        else:
            sys.stdout.write(f.call("GET", f"{f.base}/pulls/{n}.diff", raw=True))
    elif verb == "comment":
        text = body_of(opt)
        if not text:
            raise Refused("a comment needs --body or --body-file")
        print(f.call("POST", f"{f.base}/issues/{n}/comments", {"body": text}).get("html_url", url))
    elif verb == "review":
        event = ("APPROVED" if "--approve" in opt else "REQUEST_CHANGES" if "--request-changes" in opt else "COMMENT")
        f.call("POST", f"{f.base}/pulls/{n}/reviews", {"event": event, "body": body_of(opt) or ""})
    elif verb == "edit":
        patch = {}
        if body_of(opt) is not None:
            patch["body"] = body_of(opt)
        for flag, key in (("--title", "title"), ("--base", "base")):
            if flag in opt:
                patch[key] = opt[flag]
        if not patch:
            raise Refused("pr edit on this forge takes --title, --body, --body-file and --base")
        f.call("PATCH", f"{f.base}/pulls/{n}", patch)
        print(url)
    elif verb in ("close", "reopen"):
        f.call("PATCH", f"{f.base}/pulls/{n}", {"state": "closed" if verb == "close" else "open"})
    elif verb == "merge":
        how = [k for k in ("merge", "squash", "rebase") if f"--{k}" in opt]
        if len(how) != 1:
            raise Refused("pr merge needs exactly one of --merge, --squash, --rebase")
        # a message is always written: the forge's own default carries every co-author trailer
        ask = {"Do": how[0], "MergeTitleField": opt.get("--subject") or f"{p.get('title')} (#{n})",
               "MergeMessageField": body_of(opt) or p.get("title") or "",
               "delete_branch_after_merge": "--delete-branch" in opt}
        if "--match-head-commit" in opt:
            ask["head_commit_id"] = opt["--match-head-commit"]
        f.call("POST", f"{f.base}/pulls/{n}/merge", ask)
    else:
        raise Refused(f"`gh pr {verb}` is not carried to {f.host}")
    return 0


def pr_create(f: Forge, opt: dict) -> int:
    branch = opt.get("--head") or current_branch()
    base = opt.get("--base") or f.call("GET", f.base)["default_branch"]
    title, body = opt.get("--title"), body_of(opt)
    if "--fill" in opt:
        title = title or git("log", "-1", "--format=%s", branch)
        body = body if body is not None else git("log", "-1", "--format=%b", branch)
    if not title:
        raise Refused("pr create needs --title (or --fill)")
    if "--draft" in opt:
        title = f"WIP: {title}"
    made = f.call("POST", f"{f.base}/pulls", {"head": branch, "base": base, "title": title, "body": body or ""})
    print(PR_FIELDS["url"](f, made))
    return 0


# ── repo · issue · auth · api ───────────────────────────────────────────────
def permission(r: dict) -> str:
    p = r.get("permissions") or {}
    return "ADMIN" if p.get("admin") else "WRITE" if p.get("push") else "READ"


REPO_FIELDS = {
    "nameWithOwner": lambda f, r: r.get("full_name"),
    "viewerPermission": lambda f, r: permission(r),
    "visibility": lambda f, r: "PRIVATE" if r.get("private") else "PUBLIC",
    "isArchived": lambda f, r: bool(r.get("archived")),
    "hasIssuesEnabled": lambda f, r: bool(r.get("has_issues")),
    "defaultBranchRef": lambda f, r: {"name": r.get("default_branch")},
    "url": lambda f, r: r.get("html_url"),
}

ISSUE_FIELDS = {
    "number": lambda f, i: i["number"],
    "title": lambda f, i: i.get("title") or "",
    "body": lambda f, i: i.get("body") or "",
    "url": lambda f, i: i.get("html_url"),
    "state": lambda f, i: str(i.get("state") or "").upper(),
    "labels": lambda f, i: [{"name": x.get("name")} for x in i.get("labels") or []],
    "createdAt": lambda f, i: i.get("created_at"),
    "author": lambda f, i: author(i.get("user")),
    "comments": lambda f, i: comments(f, i["number"]),
}


def cmd_issue(f: Forge, verb: str, args: list[str]) -> int:
    pos, opt = flags(args, ALIASES)
    if verb == "list":
        state = opt.get("--state", "open")
        rows = f.pages(f"{f.base}/issues?type=issues&state={state}", int(opt.get("--limit", 30)))
        emit([shape(f, i, opt.get("--json", "number,title,state"), ISSUE_FIELDS) for i in rows], opt.get("--jq"))
        return 0
    if verb == "create":
        made = f.call("POST", f"{f.base}/issues", {"title": opt.get("--title"), "body": body_of(opt) or ""})
        print(made.get("html_url"))
        return 0
    if not pos:
        raise Refused(f"issue {verb} needs a number")
    n = re.sub(r".*/|#", "", pos[0])
    if verb == "view":
        emit(shape(f, f.call("GET", f"{f.base}/issues/{n}"), opt.get("--json", "number,title,state,body"), ISSUE_FIELDS),
             opt.get("--jq"))
    elif verb == "comment":
        print(f.call("POST", f"{f.base}/issues/{n}/comments", {"body": body_of(opt)}).get("html_url"))
    elif verb == "close":
        f.call("PATCH", f"{f.base}/issues/{n}", {"state": "closed"})
    else:
        raise Refused(f"`gh issue {verb}` is not carried to {f.host}")
    return 0


def cmd_api(f: Forge, args: list[str]) -> int:
    method, path, jq, data, i = None, None, None, {}, 0
    while i < len(args):
        a = args[i]
        nxt = args[i + 1] if i + 1 < len(args) else ""
        if a in ("-X", "--method"):
            method, i = nxt.upper(), i + 1
        elif a in ("-q", "--jq"):
            jq, i = nxt, i + 1
        elif a in ("-f", "-F", "--field", "--raw-field"):
            key, _, val = nxt.partition("=")
            if a in ("-F", "--field") and val.startswith("@"):
                val = sys.stdin.read() if val == "@-" else Path(val[1:]).read_text()
            data[key], i = val, i + 1
        elif a == "--input":
            data = json.loads(sys.stdin.read() if nxt == "-" else Path(nxt).read_text())
            i += 1
        elif a in ("-H", "--header", "-R", "--repo"):
            i += 1
        elif not a.startswith("-") and path is None:
            path = a
        i += 1
    if not path:
        raise Refused("api needs a path")
    if path == "graphql":
        return 0  # no GraphQL on this forge: the caller reads an empty answer, never an invented one
    path = path.lstrip("/")
    if "{owner}" in path or "{repo}" in path:
        owner, _, repo = f.slug.partition("/")
        path = path.replace("{owner}", owner).replace("{repo}", repo)
    method = method or ("POST" if data else "GET")
    path, _, query = path.partition("?")
    params = dict(urllib.parse.parse_qsl(query))
    path = re.sub(r"^(repos/[^/]+/[^/]+)/commits/([^/]+)/statuses$", r"\1/statuses/\2", path)
    if re.search(r"/pulls/\d+/merge$", path) and method == "PUT":
        method = "POST"
        data = {"Do": data.get("merge_method", "merge"), "head_commit_id": data.get("sha", "")}
    base = params.pop("base", None)  # the forge's pull list has no base filter: it is applied here
    params.pop("per_page", None)
    if params:
        path += "?" + urllib.parse.urlencode(params)
    if method == "GET" and re.search(r"(/pulls|/statuses/[^/?]+|/comments)(\?|$)", path):
        got = f.pages(path, keep=None if base is None else lambda p: (p.get("base") or {}).get("ref") == base)
    else:
        got = f.call(method, path, data or None)
    emit(got, jq)
    return 0


def run(f: Forge, args: list[str]) -> int:
    args = list(args)
    # -R may stand before the subcommand, or between `pr` and its verb
    words, rest, i = [], [], 0
    while i < len(args):
        if len(words) < 2 and args[i] in ("-R", "--repo"):
            rest += args[i:i + 2]
            i += 2
            continue
        (words if len(words) < 2 and not args[i].startswith("-") else rest).append(args[i])
        i += 1
    group, verb = (words + ["", ""])[:2]
    if group == "api":
        return cmd_api(f, args[args.index("api") + 1:])
    if group == "pr":
        return cmd_pr(f, verb, rest)
    if group == "issue":
        return cmd_issue(f, verb, rest)
    if group == "auth" and verb == "status":
        print(f"{f.host}: logged in as {f.call('GET', 'user')['login']}")
        return 0
    if group == "repo" and verb == "view":
        _, opt = flags(rest, ALIASES)
        r = f.call("GET", f.base)
        if "--json" in opt:
            emit(shape(f, r, opt["--json"], REPO_FIELDS), opt.get("--jq"))
        else:
            print(f"{r.get('full_name')}\t{r.get('description') or ''}")
        return 0
    if group == "alias":
        return 0
    raise Refused(f"`gh {group} {verb}` is not carried to {f.host}")


def real_gh() -> str:
    given = os.environ.pop("YMIR_GH_REAL", "")
    if given and os.access(given, os.X_OK):
        return given
    for d in os.environ.get("PATH", "").split(os.pathsep):
        cand = Path(d or ".") / "gh"
        if cand.is_file() and os.access(cand, os.X_OK):
            real = str(cand.resolve())
            if "/bin/forge/road/" not in real and "/forge/smith-" not in real:
                return str(cand)
    raise Refused("no gh on PATH — install the GitHub CLI, then retry")


def credential(action: str) -> int:
    """git's credential helper: a forge's token, read by path, for that forge's host only; never stored."""
    asked = dict(line.split("=", 1) for line in sys.stdin.read().splitlines() if "=" in line)
    conf = forge_for(asked.get("host", "").split(":")[0])
    if action != "get" or not conf or asked.get("protocol") != "https":
        return 0
    print(f"username={conf.get('git_user') or 'token'}\npassword={Forge(conf, '').token()}")
    return 0


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0 if argv else 2
    verb, args = argv[0], argv[1:]
    try:
        if verb == "credential":
            return credential(args[0] if args else "")
        host, slug = resolve(args) if forges() else ("", "")
        conf = forge_for(host)
        if verb == "which":
            if not conf:
                return 1
            print(conf["host"])
            return 0
        if verb != "gh":
            print(f"forge_road: unknown command {verb}", file=sys.stderr)
            return 2
        if not conf:
            real = real_gh()
            os.execv(real, [real, *args])
        return run(Forge(conf, slug), args)
    except Refused as e:
        print(f"forge-road: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
