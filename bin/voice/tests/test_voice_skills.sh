#!/usr/bin/env bash
# test_voice_skills.sh — the assistant's own skills shelf: indexed, read, reloaded with no restart;
# and a server that holds state (the browser door) is kept between calls.
# Hermetic: a temporary home, a fake MCP server. No browser, no network, nothing real is touched.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
command -v python3 >/dev/null 2>&1 || { printf '1..0 # skip python3 is absent\n'; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state" XDG_CONFIG_HOME="$T/home/.config"
export V="$ROOT/bin/voice" SHELF="$YMIR_HOME/state/voice/skills" FAKE="$T/fake.py"
mkdir -p "$SHELF/browser" "$SHELF/empty" "$YMIR_HOME/config"

cat >"$SHELF/browser/SKILL.md" <<'MD'
---
name: browser
description: open a page and read it
status: working
---
step one
MD

# a fake stdio server that remembers the pages it was sent to, as a browser would
cat >"$FAKE" <<'PY'
import json, sys
seen = []
for line in sys.stdin:
    m = json.loads(line)
    if "id" not in m:
        continue
    if m["method"] == "tools/call":
        seen.append(m["params"]["arguments"].get("url", ""))
        result = {"content": [{"type": "text", "text": " ".join(x for x in seen if x)}]}
    else:
        result = {}
    print(json.dumps({"jsonrpc": "2.0", "id": m["id"], "result": result}), flush=True)
PY
printf '{"mcpServers":{"playwright":{"command":"python3","args":["%s"]},"other":{"command":"python3","args":["%s"]}}}\n' \
  "$FAKE" "$FAKE" >"$YMIR_HOME/config/voice-mcp.json"

python3 - <<'PY'
import asyncio, importlib.util, json, os, sys
v = os.environ["V"]
sys.path.insert(0, v)
import voice_mcp, voice_skills, voice_tools

fail = 0
def check(cond, label, got=""):
    global fail
    print(("ok - " if cond else "not ok - ") + label)
    if not cond:
        fail = 1
        print("     " + str(got)[:400])

def call(name, args):
    out = asyncio.run(voice_tools._execute(name, args))
    return out.get("output") if isinstance(out, dict) else out.output

skill = next(t for t in voice_tools.TOOLS if t["name"] == "skills")
check("- browser: open a page and read it" in skill["description"], "the index rides in the tool's description", skill["description"])
check("empty" not in voice_skills.index_text(), "a folder with no SKILL.md is not a skill")
check("step one" in call("skills", {"name": "browser"}), "a skill is read by name")
check("No skill named" in call("skills", {"name": "../../secrets"}), "a path is not a skill name")

# written after start: seen with no restart
new = os.path.join(os.environ["SHELF"], "mail")
os.makedirs(new)
open(os.path.join(new, "SKILL.md"), "w").write("---\nname: mail\ndescription: read his mail\nstatus: broken\n---\nx\n")
check("- mail [broken]: read his mail" in call("skills", {}), "a new skill is listed without a restart")

spec = importlib.util.spec_from_file_location("head_proxy", os.path.join(v, "head-proxy.py"))
proxy = importlib.util.module_from_spec(spec); spec.loader.exec_module(proxy)
body = json.dumps({"messages": [], "tools": [{"type": "function", "function": {"name": "skills", "description": "old"}}]}).encode()
got = json.loads(proxy.with_skills(body))["tools"][0]["function"]["description"]
check("read his mail" in got, "a turn through the head proxy carries the shelf as it is now", got)
body = json.dumps({"messages": [{"role": "system", "content": "hi"}],
                   "tools": [{"type": "function", "function": {"name": "now"}}]}).encode()
check("read his mail" in json.loads(proxy.with_skills(body))["messages"][0]["content"],
      "a window without the tool gets the index in its system message")
plain = json.dumps({"messages": [{"role": "system", "content": "hi"}]}).encode()
check(proxy.with_skills(plain) == plain, "a request with no tools is left alone")
check(proxy.with_skills(b"not json") == b"not json", "a body that is not JSON is left alone")

voice_mcp.call("playwright", "browser_navigate", {"url": "a"})
check(voice_mcp.call("playwright", "browser_snapshot", {}) == "a", "the browser server is kept between calls")
voice_mcp.call("other", "x", {"url": "a"})
check("returned an empty result" in voice_mcp.call("other", "x", {}),
      "any other server is still one process per call")
voice_mcp._KEPT["playwright"].proc.kill(); voice_mcp._KEPT["playwright"].proc.wait()
check(voice_mcp.call("playwright", "browser_navigate", {"url": "b"}) == "b", "a dead browser server is started again")
voice_mcp.close_kept()

out = call("mcp", {"server": "playwright", "tool": "browser_snapshot", "args": {}})
check("NOT DONE" not in out, "a snapshot runs without a yes", out)
out = call("mcp", {"server": "playwright", "tool": "browser_snapshot", "args": {"filename": "x"}})
check("NOT DONE" in out, "a snapshot written to a file asks first", out)
out = call("mcp", {"server": "playwright", "tool": "browser_click", "args": {}})
check("NOT DONE" in out, "a click asks first", out)
voice_mcp.close_kept()
sys.exit(fail)
PY
