#!/usr/bin/env python3
"""test_lean_mcp — Ymir's MCP door serves its tools, prompts and resources over stdio without the MCP SDK, inside
its budget (plan 409 §5, 2026-12-12).

Measured on a dev seat: 24 agent sessions each ran their own `ymir-mcp.py`, 71 MB apiece with the SDK (1.7 GB). With
`lean_mcp.py`, 27 MB. This proves, against the real door:
  1. the handshake, tools/list with a schema per tool, a call, a string coerced to the declared int, a missing
     argument answered as a tool error, an unknown tool, an unknown method, prompts and resources, a batch;
  2. a tool that prints never corrupts the protocol (stdout belongs to the protocol);
  3. a long call never stops a ping;
  4. the door holds at most 40 MB after the handshake (YMIR_MCP_BUDGET_MB), and never imports the SDK.
Where the SDK is installed, the same door under YMIR_MCP_SDK=1 lists the same tools with the same schemas."""
import json
import os
import subprocess
import sys
import tempfile
import textwrap
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DOOR = ROOT / "bin" / "mcp" / "ymir-mcp.py"
BUDGET_MB = int(os.environ.get("YMIR_MCP_BUDGET_MB", "40"))
fails = []


def check(name, ok, got=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f" — got {str(got)[:300]!r}"))
    if not ok:
        fails.append(name)


class Session:
    def __init__(self, argv, env=None):
        self.p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                  env=dict(os.environ, **(env or {})))
        self.n = 0

    def send(self, msg):
        self.p.stdin.write((json.dumps(msg) + "\n").encode())
        self.p.stdin.flush()

    def read(self):
        return json.loads(self.p.stdout.readline())

    def call(self, method, params=None):
        self.n += 1
        self.send({"jsonrpc": "2.0", "id": self.n, "method": method, **({"params": params} if params is not None else {})})
        while True:
            r = self.read()
            if r.get("id") == self.n:
                return r

    def init(self):
        r = self.call("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                     "clientInfo": {"name": "test", "version": "1"}})
        self.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        return r

    def rss_mb(self):
        return int([l for l in open(f"/proc/{self.p.pid}/status") if l.startswith("VmRSS")][0].split()[1]) // 1024

    def close(self):
        self.p.kill()
        self.p.wait()


# ── 1 and 4: the real door ────────────────────────────────────────────────────────────────────────────────────────
s = Session([sys.executable, str(DOOR)], {"YMIR_MCP_SDK": ""})
init = s.init()
check("the handshake answers the asked protocol", init.get("result", {}).get("protocolVersion") == "2025-06-18", init)
check("the door names itself ymir", init.get("result", {}).get("serverInfo", {}).get("name") == "ymir", init)
time.sleep(0.3)
rss = s.rss_mb()
check(f"the door holds {rss} MB, inside {BUDGET_MB} MB", rss <= BUDGET_MB, rss)
mods = subprocess.run([sys.executable, "-c", textwrap.dedent(f"""
    import runpy, sys
    sys.argv = [{str(DOOR)!r}]
    try:
        runpy.run_path({str(DOOR)!r}, run_name="ymir_mcp_probe")
    except SystemExit:
        pass
    print(any(m == "mcp" or m.startswith(("mcp.", "pydantic")) for m in sys.modules))""")],
    capture_output=True, text=True, env=dict(os.environ, YMIR_MCP_SDK="")).stdout.strip().splitlines()
check("the door never imports the MCP SDK or pydantic", mods[-1:] == ["False"], mods)
tools = {t["name"]: t for t in s.call("tools/list")["result"]["tools"]}
check("tools/list serves the door's tools", len(tools) >= 40 and "ymir_where" in tools, len(tools))
check("every tool has a description and an object schema",
      all(t["description"] and t["inputSchema"].get("type") == "object" for t in tools.values()),
      [n for n, t in tools.items() if not t["description"]])
rule = tools.get("ymir_rule", {}).get("inputSchema", {})
check("a required string argument is typed and required",
      rule.get("properties", {}).get("topic", {}).get("type") == "string" and rule.get("required") == ["topic"], rule)
struct = tools.get("ymir_structure", {}).get("inputSchema", {}).get("properties", {}).get("depth", {})
check("an int argument with a default carries both", struct.get("type") == "integer" and struct.get("default") == 2, struct)
where = s.call("tools/call", {"name": "ymir_where", "arguments": {}})["result"]
check("a call answers with text", not where["isError"] and "repo" in where["content"][0]["text"], where)
depth = s.call("tools/call", {"name": "ymir_structure", "arguments": {"depth": "1"}})["result"]
check("a string is coerced to the declared int", not depth["isError"], depth)
bad = s.call("tools/call", {"name": "ymir_rule", "arguments": {}})["result"]
check("a missing argument is a tool error, not a crash", bad["isError"] and "topic" in bad["content"][0]["text"], bad)
nope = s.call("tools/call", {"name": "no_such_door", "arguments": {}})["result"]
check("an unknown tool is a tool error", nope["isError"], nope)
check("an unknown method is a JSON-RPC error", s.call("no/such").get("error", {}).get("code") == -32601)
prompts = s.call("prompts/list")["result"]["prompts"]
resources = s.call("resources/list")["result"]["resources"]
check("prompts and resources are listed", isinstance(prompts, list) and isinstance(resources, list))
if prompts:
    got = s.call("prompts/get", {"name": prompts[0]["name"]})["result"]
    check("a prompt reads back as a user message", got["messages"][0]["role"] == "user", got)
if resources:
    got = s.call("resources/read", {"uri": resources[0]["uri"]})["result"]
    check("a resource reads back", got["contents"][0]["uri"] == resources[0]["uri"], got)
s.send([{"jsonrpc": "2.0", "id": 900, "method": "ping"}, {"jsonrpc": "2.0", "id": 901, "method": "ping"}])
batch = s.read()
check("a batch is answered as a batch", isinstance(batch, list) and sorted(r["id"] for r in batch) == [900, 901], batch)
s.close()

# ── 2 and 3: a printing tool, a slow tool ─────────────────────────────────────────────────────────────────────────
with tempfile.TemporaryDirectory() as t:
    door = Path(t) / "door.py"
    door.write_text(textwrap.dedent(f"""
        import sys, time
        sys.path.insert(0, {str(ROOT / 'bin' / 'mcp')!r})
        from lean_mcp import FastMCP
        mcp = FastMCP("t")
        @mcp.tool()
        def loud(word: str) -> str:
            "Prints, then answers."
            print("noise on stdout")
            return word
        @mcp.tool()
        def slow(seconds: float = 2.0) -> str:
            "Sleeps."
            time.sleep(seconds)
            return "awake"
        mcp.run()
        """))
    s = Session([sys.executable, str(door)])
    s.init()
    got = s.call("tools/call", {"name": "loud", "arguments": {"word": "hi"}})
    check("a tool that prints never corrupts the protocol", got.get("result", {}).get("content", [{}])[0].get("text") == "hi", got)
    s.n += 1
    slow_id = s.n
    s.send({"jsonrpc": "2.0", "id": slow_id, "method": "tools/call", "params": {"name": "slow", "arguments": {"seconds": "2"}}})
    t0 = time.monotonic()
    s.n += 1
    s.send({"jsonrpc": "2.0", "id": s.n, "method": "ping"})
    first = s.read()
    check("a ping is answered while a long call runs", first.get("id") == s.n and time.monotonic() - t0 < 1.5, first)
    second = s.read()
    check("the long call answers after", second.get("id") == slow_id and second["result"]["content"][0]["text"] == "awake", second)
    s.close()

# ── the SDK, where it is installed: the same tools, the same schemas ──────────────────────────────────────────────
has_sdk = subprocess.run([sys.executable, "-c", "import mcp.server.fastmcp"], capture_output=True).returncode == 0
if not has_sdk:
    print("ok   # SKIP the SDK comparison: the MCP SDK is not installed here")
else:
    s = Session([sys.executable, str(DOOR)], {"YMIR_MCP_SDK": "1"})
    s.init()
    sdk = {t["name"]: t for t in s.call("tools/list")["result"]["tools"]}
    s.close()
    check("the SDK and the lean door list the same tools", set(sdk) == set(tools), set(sdk) ^ set(tools))
    shape = lambda sch: (sch.get("required"), {k: (v.get("type"), v.get("default")) for k, v in sch.get("properties", {}).items()})
    differ = [n for n in sdk if n in tools and shape(sdk[n]["inputSchema"]) != shape(tools[n]["inputSchema"])]
    check("every tool's arguments, types and defaults match the SDK's", not differ, differ)

print(f"test_lean_mcp: {'PASS' if not fails else 'FAIL ' + ', '.join(fails)}")
sys.exit(1 if fails else 0)
