#!/usr/bin/env bash
# test_fleet_doors_deps.sh — every package a deployed fleet door imports is declared in the one manifest that
# fleet-ensure installs into ~/.fleet (tools/tickets-mcp/package.json), so `npm ci` there never wipes a door's module.
#
# WHY (2026-12-12): Ratatoskr (`packages/a2a/ratatoskr/server.ts`) imports `@a2a-js/sdk`, which no package.json in
# the repository ever declared. It ran on the heart from a hand install; when fleet-ensure ran `npm ci` from the doors'
# lockfile, npm emptied node_modules first, and ratatoskr.service died on `Cannot find module '@a2a-js/sdk'`.
# The door list is READ from fleet-ensure.sh's own copy rows, so a door added there is judged here with no edit.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
python3 - "$ROOT" <<'PY'
import json, os, re, sys
root = sys.argv[1]
ensure = open(os.path.join(root, "bin/fleet/fleet-ensure.sh")).read()
body = ensure[ensure.index("materialize_tools()"):]
body = body[:body.index("; do")]
rows = re.findall(r'"([^":]+):[^"]+"', body)
manifest = json.load(open(os.path.join(root, "tools/tickets-mcp/package.json")))
declared = set(manifest.get("dependencies", {}))
lock = json.load(open(os.path.join(root, "tools/tickets-mcp/package-lock.json")))
locked = {k[len("node_modules/"):] for k in lock.get("packages", {}) if k.startswith("node_modules/")}
files = []
for src in rows:
    p = os.path.join(root, src)
    if os.path.isdir(p):
        for d, _, fs in os.walk(p):
            files += [os.path.join(d, f) for f in fs if f.endswith((".ts", ".mjs", ".js"))]
    elif p.endswith((".ts", ".mjs", ".js")) and os.path.exists(p):
        files.append(p)
imp = re.compile(r'''(?:from\s+|import\s*\(\s*|require\(\s*)["']([^"'./][^"']*)["']''')
fail = 0
seen = 0
for f in sorted(files):
    for spec in imp.findall(open(f, encoding="utf-8", errors="replace").read()):
        if spec.startswith(("node:", "bun:")) or spec == "bun":
            continue
        parts = spec.split("/")
        pkg = "/".join(parts[:2]) if spec.startswith("@") else parts[0]
        seen += 1
        rel = os.path.relpath(f, root)
        if pkg not in declared:
            print(f"FAIL {rel} imports {pkg}, which tools/tickets-mcp/package.json does not declare"); fail = 1
        elif pkg not in locked:
            print(f"FAIL {pkg} is declared but not in tools/tickets-mcp/package-lock.json (npm ci would refuse)"); fail = 1
print(f"{'FAIL' if fail else 'ok  '} {len(files)} deployed door file(s), {seen} package import(s) judged against the fleet manifest")
sys.exit(fail)
PY
