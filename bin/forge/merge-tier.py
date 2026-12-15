#!/usr/bin/env python3
"""merge-tier.py — which merge tier does a pull request fall in? (plan 365 phase 4, plan 338, plan 443)

  merge-tier.py <n> --repo owner/name        read the PR's files from GitHub
  merge-tier.py --files a.md b.md [--deleted x]   classify a list (tests)

Prints `T0|T1|T2<TAB>reason<TAB>act` where act is `merge` (arm the merge) or `wait` (the Allfather seals).
  T0  documents and fix notes only, a lock-file bump, or generated registers only   merges by itself once the judge approves and checks are green
  T1  ordinary code and tests                                    merges by itself ONLY when config merge.t1 is "auto" (default off)
  T2  rules, config, gates, secrets, identity, releases, deletions  always waits for the Allfather
The switches live in the one dispatch config (`ymir work`), never here.

Generated registers (plan 443) are built at release and never committed by a PR, so they never
decide the tier: bin/**/INDEX.md, the woven READMEs and capability registers are skipped. A
deletion is a file whose GitHub status is removed (or changeType DELETED), never a file that
merely has 0 additions and some deletions — removing lines from a file that stays is ordinary code.
"""
# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('merge-tier.py — which merge tier does a pull request fall in?')
    raise SystemExit(0)
import json
import os
import re
import subprocess
import sys

T2 = [r"^RULES/", r"^\.agents/config/", r"^\.agents/migrations/", r"^bin/gates/", r"^\.github/", r"(^|/)\.env", r"secret",
      r"^AGENTS\.md$", r"^CLAUDE\.md$", r"^package\.json$", r"^bin/engine/release", r"^bin/engine/npm", r"^hodd/", r"identity"]
T0 = [r"^docs/.*\.md$", r"^package-lock\.json$", r"^[^/]+\.md$"]
GENERATED = [r"^FEATURES\.md$", r"^bin/README\.md$", r"^bin/INDEX\.md$", r"^bin/[^/]+/INDEX\.md$",
             r"^\.agents/backend/README\.md$", r"^\.agents/assets/agents/capabilities\.md$",
             r"^\.agents/assets/agents/capabilities/[^/]+\.md$", r"^bin/\.agents/assets/agents/capabilities\.md$"]


def is_generated(path):
    return any(re.search(pat, path) for pat in GENERATED)


def tier(files, deleted=()):
    # Generated registers are built at release and never committed by a PR; skip them before
    # any T2 path rule so a generated bin/gates/INDEX.md cannot demand the Allfather's seal.
    gens = [f for f in list(files) + list(deleted) if is_generated(f)]
    files = [f for f in files if not is_generated(f)]
    deleted = [f for f in deleted if not is_generated(f)]
    if gens and not files and not deleted:
        return "T0", "generated registers only — built at release, never a gate tier"
    for f in list(files) + list(deleted):
        for pat in T2:
            if re.search(pat, f, re.I):
                return "T2", f"{f} is a rule, config, gate, secret, identity or release path"
    if deleted:
        return "T2", f"deletes {deleted[0]}"
    if files and all(any(re.search(p, f) for p in T0) for f in files):
        return "T0", "documents, fix notes or a lock file only"
    if not files:
        return "T0", "no files to classify"
    return "T1", "ordinary code or tests"


def _home():
    # the one resolver (src/ymir_runtime/paths.py): YMIR_HOME, then the recorded choice, then the one default
    import sys as _sys
    from pathlib import Path as _Path
    _src = str(_Path(__file__).resolve().parents[2] / "src")
    if _src not in _sys.path:
        _sys.path.insert(0, _src)
    from ymir_runtime.paths import ymir_home as _ymir_home
    return str(_ymir_home(os.environ))


def switches():
    cfg = {}
    for p in (os.environ.get("YMIR_WORK_CONFIG"), os.path.join(_home(), "hodd", "config", "eindri-dispatch.json")):
        if p and os.path.exists(p):
            try:
                cfg = json.load(open(p)).get("merge", {})
            except Exception:
                pass
            break
    return {"t0": "auto", "t1": "off", **cfg}


def main(a):
    if "--files" in a:
        i = a.index("--files")
        dels = a[a.index("--deleted") + 1:] if "--deleted" in a else []
        files = [x for x in a[i + 1:] if x != "--deleted" and x not in dels]
    else:
        n = a[0]
        repo = a[a.index("--repo") + 1] if "--repo" in a else ""
        r = subprocess.run(["gh", "pr", "view", n, *(["--repo", repo] if repo else []), "--json", "files"], capture_output=True, text=True)
        try:
            fl = json.loads(r.stdout)["files"]
        except Exception:
            print("T2\tcould not read the PR's files\twait")
            return 0
        # A deletion is the file's own status (GitHub `status: removed` / `changeType: DELETED`),
        # never additions == 0 — removing lines from a file that stays is a MODIFIED file (P-0180).
        files, dels = [], []
        for f in fl:
            p = f["path"]
            st = str(f.get("status") or f.get("changeType") or "").lower()
            if st in ("removed", "deleted"):
                dels.append(p)
            else:
                files.append(p)
    t, why = tier(files, dels)
    sw = switches()
    act = "wait" if t == "T2" or (t == "T0" and sw["t0"] != "auto") or (t == "T1" and sw["t1"] != "auto") else "merge"
    print(f"{t}\t{why}\t{act}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
