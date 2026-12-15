#!/usr/bin/env python3
"""test_merge_tier.py — merge-tier.py skips generated registers and reads deletions by status (plan 443).

Cases: a new file, a deleted file, a deletion-only line removal, and a generated-only PR (P-0177,
P-0180). Also drives the GitHub path through a fake `gh` so the status/changeType field is proved.

  python3 bin/forge/tests/test_merge_tier.py
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DOOR = ROOT / "bin/forge/merge-tier.py"
tmp = Path(tempfile.mkdtemp(prefix="merge-tier-"))
env = dict(os.environ, YMIR_WORK_CONFIG=str(tmp / "dispatch.json"), YMIR_HOME=str(tmp))
(tmp / "dispatch.json").write_text('{"merge":{"t0":"auto","t1":"off"}}')

fail = 0


def ok(name, cond, detail=""):
    global fail
    if cond:
        print("ok - " + name)
    else:
        fail += 1
        print("not ok - " + name + (" :: " + detail if detail else ""), file=sys.stderr)


def run(*args, extra_env=None):
    r = subprocess.run([sys.executable, str(DOOR), *args], capture_output=True, text=True,
                       env=dict(env, **(extra_env or {})))
    return r.stdout.strip().split("\t")


# new file: a new document is T0; a new code file is T1
t = run("--files", "docs/features/new-page.md")
ok("a new document is T0", t[0] == "T0" and t[2] == "merge", str(t))
t = run("--files", "bin/new-door.sh")
ok("a new ordinary code file is T1", t[0] == "T1" and t[2] == "wait", str(t))

# deleted file: status removed / --deleted is T2, whatever its path
t = run("--files", "--deleted", "src/ymir_runtime/harness.py")
ok("a deleted file is T2 with 'deletes'", t[0] == "T2" and "deletes" in t[1], str(t))

# deletions-only change: lines removed from a file that stays is ordinary code, not a deletion
t = run("--files", "src/ymir_runtime/harness.py")
ok("a lines-only removal that keeps the file is T1, not 'deletes'", t[0] == "T1" and "deletes" not in t[1], str(t))

# generated-only: a generated gate index is no longer a gate-tier change
t = run("--files", "bin/gates/INDEX.md")
ok("a generated-only PR is not T2 and merges at T0", t[0] == "T0" and t[2] == "merge", str(t))
t = run("--files", "docs/features/a.md", "bin/gates/INDEX.md", ".agents/assets/agents/capabilities/gates.md")
ok("a generated register alongside docs is T0", t[0] == "T0", str(t))

# GitHub path through a fake gh: changeType/status decides deletion, never line counts
shim = tmp / "bin"
shim.mkdir()
fake = shim / "gh"
fake.write_text("""#!/usr/bin/env bash
[ "$1" = "pr" ] || exit 1
cat "$FAKE_PR_FILES"
""")
fake.chmod(0o755)
env["PATH"] = str(shim) + ":" + env.get("PATH", "")
cases = [
    ("modified file with 0 additions and deletions", [
        {"path": "src/ymir_runtime/harness.py", "additions": 0, "deletions": 12, "changeType": "MODIFIED"}
    ], "T1", "not-deletes"),
    ("deleted file", [
        {"path": "src/ymir_runtime/harness.py", "additions": 0, "deletions": 12, "changeType": "DELETED"}
    ], "T2", "deletes"),
    ("removed status", [
        {"path": "src/ymir_runtime/harness.py", "additions": 0, "deletions": 12, "status": "removed"}
    ], "T2", "deletes"),
    ("generated-only PR", [
        {"path": "bin/gates/INDEX.md", "additions": 4, "deletions": 4, "changeType": "MODIFIED"}
    ], "T0", ""),
]
for name, files, want_tier, want_reason in cases:
    fix = tmp / "pr.json"
    fix.write_text(json.dumps({"files": files}))
    r = subprocess.run([sys.executable, str(DOOR), "7", "--repo", "acme/widget"], capture_output=True, text=True,
                       env=dict(env, FAKE_PR_FILES=str(fix)))
    row = r.stdout.strip().split("\t")
    reason_ok = True
    if want_reason == "not-deletes":
        reason_ok = "deletes" not in row[1]
    elif want_reason:
        reason_ok = want_reason in row[1]
    good = bool(row) and row[0] == want_tier and reason_ok
    ok("gh: " + name + " -> " + want_tier, good, str(row) + " " + r.stderr)

if fail:
    print("test_merge_tier.py: FAILED", file=sys.stderr)
    sys.exit(1)
print("test_merge_tier.py: all passed")
