"""One MCP tool call over streamable HTTP, to the record doors (skuld, the well)."""

from __future__ import annotations

import json
import urllib.request
from typing import Mapping

from .common import ScanError, fleet, seat_name, user_home

PORTS = {"well": ("YMIR_MCP_WELL_PORT", 8317), "skuld": ("YMIR_MCP_TICKETS_PORT", 8320)}


def door(name: str, env: Mapping[str, str]) -> str:
    """env → this seat's MCP wiring → the heart named by the fleet registry."""
    override = env.get(f"YMIR_RECORD_{name.upper()}_URL")
    if override:
        return override
    for file in ("mcp-adapter.json", "mcp.json"):
        try:
            wired = json.loads((user_home(env) / ".pi" / "agent" / file).read_text(encoding="utf-8"))
            return wired["mcpServers"][name]["url"]
        except (OSError, ValueError, KeyError, TypeError):
            continue
    registry = fleet(env)
    heart = registry.get("heart", "")
    host = "127.0.0.1" if heart == seat_name(env) else registry.get("hosts", {}).get(heart, {}).get("tailnet")
    variable, default = PORTS[name]
    return f"http://{host or '127.0.0.1'}:{env.get(variable) or default}/mcp"


def call(url: str, tool: str, arguments: dict) -> str:
    session = ""

    def post(body: dict) -> dict:
        nonlocal session
        headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
        if session:
            headers["Mcp-Session-Id"] = session
        request = urllib.request.Request(url, json.dumps({"jsonrpc": "2.0", **body}).encode(), headers)
        with urllib.request.urlopen(request, timeout=60) as response:
            session = response.headers.get("mcp-session-id") or session
            text = response.read().decode()
        if "id" not in body:
            return {}
        data = [line[5:] for line in text.splitlines() if line.startswith("data:")]
        return json.loads(data[-1] if data else text)

    try:
        post({"id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "ymir-sessions", "version": "1"}}})
        post({"method": "notifications/initialized"})
        answer = post({"id": 2, "method": "tools/call", "params": {"name": tool, "arguments": arguments}})
    except (OSError, ValueError) as error:
        raise ScanError(f"the record door at {url} did not answer {tool}: {error}") from error
    result = answer.get("result") or {}
    text = "\n".join(c.get("text", "") for c in result.get("content", []))
    if "error" in answer or result.get("isError"):
        raise ScanError(f"{tool} was refused: {text or answer.get('error')}")
    return text
