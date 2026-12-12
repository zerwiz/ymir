#!/usr/bin/env python3
"""lean_mcp.py — a stdlib MCP server over stdio, with the part of FastMCP's API that Ymir's doors use.

WHY (plan 409 §5, 2026-12-12). Every agent session starts its own `ymir-mcp.py` over stdio, and the MCP SDK's
import alone holds 62 MB (665 modules: pydantic models for the whole protocol, the HTTP client, the web server).
Measured on a dev seat: 24 sessions, 24 doors, 1.7 GB. The door itself needs none of that: it answers a handful of
JSON-RPC methods on stdin and stdout. This module does that with the standard library, in about 12 MB.

What it serves (MCP, newline-delimited JSON-RPC 2.0 over stdio):
  initialize · ping · tools/list · tools/call · prompts/list · prompts/get · resources/list · resources/read ·
  resources/templates/list · logging/setLevel; notifications are read and dropped.

The API, a subset of `mcp.server.fastmcp` so a door moves by changing its import:
  FastMCP(name) · @mcp.tool() · mcp.add_prompt(Prompt.from_function(fn, name=, description=)) ·
  mcp.add_resource(FunctionResource(uri=, name=, description=, mime_type=, fn=)) · mcp.run() ·
  mcp._tool_manager.list_tools() · await mcp.list_prompts() · await mcp.list_resources()

A tool's input schema comes from its signature (str, int, float, bool, list[...], Optional[...], Path), its
description from its docstring, and a string argument is coerced to the declared int, float or bool, as the SDK's
lax validation does. A tool call runs on its own thread, so a long call never stops a ping. Anything a tool prints
goes to stderr: stdout carries the protocol only.
"""

from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("lean_mcp.py — a stdlib MCP server over stdio, with the part of FastMCP's API that Ymir's doors use.")
    raise SystemExit(0)

import inspect
import json
import os
import sys
import threading
import typing
from pathlib import Path

PROTOCOLS = ("2025-06-18", "2025-03-26", "2024-11-05")


def _schema_of(hint) -> dict:
    """A JSON schema for one parameter's type hint; an unknown type is left open."""
    origin = typing.get_origin(hint)
    args = typing.get_args(hint)
    if hint is inspect.Parameter.empty or hint is typing.Any:
        return {}
    if origin in (typing.Union, getattr(__import__("types"), "UnionType", None)):
        inner = [a for a in args if a is not type(None)]
        parts = [_schema_of(a) for a in inner] + ([{"type": "null"}] if len(inner) < len(args) else [])
        return parts[0] if len(parts) == 1 else {"anyOf": parts}
    if hint is str or hint is Path:
        return {"type": "string"}
    if hint is bool:
        return {"type": "boolean"}
    if hint is int:
        return {"type": "integer"}
    if hint is float:
        return {"type": "number"}
    if origin in (list, tuple, set) or hint in (list, tuple, set):
        return {"type": "array", "items": _schema_of(args[0]) if args else {}}
    if origin is dict or hint is dict:
        return {"type": "object"}
    return {}


def _coerce(value, hint):
    """A string where an int, float or bool was declared is converted, as the SDK's lax validation does."""
    if not isinstance(value, str):
        return value
    target = hint
    if typing.get_origin(hint) in (typing.Union, getattr(__import__("types"), "UnionType", None)):
        inner = [a for a in typing.get_args(hint) if a is not type(None)]
        target = inner[0] if len(inner) == 1 else hint
    try:
        if target is bool:
            low = value.strip().lower()
            if low in ("true", "1", "yes", "on"):
                return True
            if low in ("false", "0", "no", "off"):
                return False
        elif target is int:
            return int(value.strip())
        elif target is float:
            return float(value.strip())
        elif target is Path:
            return Path(value)
    except ValueError:
        pass
    return value


class Tool:
    def __init__(self, fn, name: str | None = None, description: str | None = None):
        self.fn, self.name = fn, name or fn.__name__
        self.description = description if description is not None else inspect.cleandoc(fn.__doc__ or "")
        try:
            self.hints = typing.get_type_hints(fn)
        except Exception:  # noqa: BLE001  (an unresolvable hint leaves that parameter open)
            self.hints = {}
        self.params = inspect.signature(fn).parameters
        props, required = {}, []
        for pname, p in self.params.items():
            if p.kind in (p.VAR_POSITIONAL, p.VAR_KEYWORD):
                continue
            prop = {"title": pname.replace("_", " ").title(), **_schema_of(self.hints.get(pname, p.annotation))}
            if p.default is p.empty:
                required.append(pname)
            elif isinstance(p.default, (str, int, float, bool, type(None), list, dict)):
                prop["default"] = p.default
            props[pname] = prop
        self.input_schema = {"type": "object", "title": f"{self.name}Arguments", "properties": props}
        if required:
            self.input_schema["required"] = required

    def describe(self) -> dict:
        return {"name": self.name, "description": self.description, "inputSchema": self.input_schema}

    def call(self, arguments: dict):
        unknown = [k for k in arguments if k not in self.params]
        if unknown and not any(p.kind == p.VAR_KEYWORD for p in self.params.values()):
            raise TypeError(f"unexpected argument(s): {', '.join(sorted(unknown))}")
        missing = [k for k, p in self.params.items()
                   if p.default is p.empty and p.kind not in (p.VAR_POSITIONAL, p.VAR_KEYWORD) and k not in arguments]
        if missing:
            raise TypeError(f"missing required argument(s): {', '.join(missing)}")
        kwargs = {k: _coerce(v, self.hints.get(k)) for k, v in arguments.items()}
        return self.fn(**kwargs)


class _ToolManager:
    def __init__(self):
        self.tools: dict[str, Tool] = {}

    def list_tools(self) -> list[Tool]:
        return list(self.tools.values())


class Prompt:
    def __init__(self, fn, name: str, description: str = ""):
        self.fn, self.name, self.description = fn, name, description

    @classmethod
    def from_function(cls, fn, name: str | None = None, description: str | None = None) -> "Prompt":
        return cls(fn, name or fn.__name__, description if description is not None else inspect.cleandoc(fn.__doc__ or ""))


class FunctionResource:
    def __init__(self, uri: str, name: str | None = None, description: str = "", mime_type: str = "text/plain",
                 fn=None, **_ignored):
        self.uri, self.name, self.description, self.mime_type, self.fn = str(uri), name or str(uri), description, mime_type, fn


def _text(value) -> str:
    if isinstance(value, str):
        return value
    if isinstance(value, (dict, list, tuple, int, float, bool)) or value is None:
        return json.dumps(value, ensure_ascii=False, indent=2, default=str)
    return str(value)


class FastMCP:
    """The FastMCP subset Ymir's doors use, served over stdio with the standard library."""

    def __init__(self, name: str, instructions: str | None = None, **_ignored):
        self.name, self.instructions = name, instructions
        self._tool_manager = _ToolManager()
        self._prompts: dict[str, Prompt] = {}
        self._resources: dict[str, FunctionResource] = {}
        self._out = None
        self._out_lock = threading.Lock()

    # -- registration ----------------------------------------------------------------------------------------------
    def tool(self, name: str | None = None, description: str | None = None, **_ignored):
        def register(fn):
            t = Tool(fn, name, description)
            self._tool_manager.tools[t.name] = t
            return fn
        return register

    def add_prompt(self, prompt: Prompt) -> None:
        self._prompts[prompt.name] = prompt

    def add_resource(self, resource: FunctionResource) -> None:
        self._resources[resource.uri] = resource

    async def list_prompts(self) -> list[Prompt]:
        return list(self._prompts.values())

    async def list_resources(self) -> list[FunctionResource]:
        return list(self._resources.values())

    # -- the protocol ----------------------------------------------------------------------------------------------
    def handle(self, msg: dict) -> dict | None:
        """One request in, one response out (None for a notification). Never raises."""
        method, rid, params = msg.get("method"), msg.get("id"), msg.get("params") or {}
        if rid is None:
            return None                                   # a notification: initialized, cancelled, progress …
        try:
            result = self._answer(method, params)
        except _RpcError as exc:
            return {"jsonrpc": "2.0", "id": rid, "error": {"code": exc.code, "message": str(exc)}}
        except Exception as exc:  # noqa: BLE001  (a fault answers the caller; it never takes the door down)
            return {"jsonrpc": "2.0", "id": rid, "error": {"code": -32603, "message": f"{type(exc).__name__}: {exc}"}}
        return {"jsonrpc": "2.0", "id": rid, "result": result}

    def _answer(self, method: str, params: dict) -> dict:
        if method == "initialize":
            asked = params.get("protocolVersion")
            out = {"protocolVersion": asked if asked in PROTOCOLS else PROTOCOLS[0],
                   "capabilities": {"tools": {"listChanged": False}, "prompts": {"listChanged": False},
                                    "resources": {"subscribe": False, "listChanged": False}, "logging": {}},
                   "serverInfo": {"name": self.name, "version": "lean-1"}}
            if self.instructions:
                out["instructions"] = self.instructions
            return out
        if method in ("ping", "logging/setLevel"):
            return {}
        if method == "tools/list":
            return {"tools": [t.describe() for t in self._tool_manager.list_tools()]}
        if method == "tools/call":
            tool = self._tool_manager.tools.get(params.get("name", ""))
            if tool is None:
                return {"content": [{"type": "text", "text": f"Unknown tool: {params.get('name')}"}], "isError": True}
            try:
                value = tool.call(params.get("arguments") or {})
            except Exception as exc:  # noqa: BLE001
                return {"content": [{"type": "text", "text": f"Error executing tool {tool.name}: {exc}"}], "isError": True}
            return {"content": [{"type": "text", "text": _text(value)}], "isError": False}
        if method == "prompts/list":
            return {"prompts": [{"name": p.name, "description": p.description, "arguments": []} for p in self._prompts.values()]}
        if method == "prompts/get":
            p = self._prompts.get(params.get("name", ""))
            if p is None:
                raise _RpcError(-32602, f"Unknown prompt: {params.get('name')}")
            return {"description": p.description,
                    "messages": [{"role": "user", "content": {"type": "text", "text": _text(p.fn())}}]}
        if method == "resources/list":
            return {"resources": [{"uri": r.uri, "name": r.name, "description": r.description, "mimeType": r.mime_type}
                                  for r in self._resources.values()]}
        if method == "resources/templates/list":
            return {"resourceTemplates": []}
        if method == "resources/read":
            r = self._resources.get(str(params.get("uri", "")))
            if r is None:
                raise _RpcError(-32602, f"Unknown resource: {params.get('uri')}")
            return {"contents": [{"uri": r.uri, "mimeType": r.mime_type, "text": _text(r.fn())}]}
        raise _RpcError(-32601, f"Method not found: {method}")

    # -- stdio -----------------------------------------------------------------------------------------------------
    def _send(self, reply: dict | list | None) -> None:
        if not reply:
            return
        line = (json.dumps(reply, ensure_ascii=False) + "\n").encode("utf-8")
        with self._out_lock:
            self._out.write(line)
            self._out.flush()

    def _serve_one(self, msg) -> None:
        if isinstance(msg, list):                          # a batch (protocol 2025-03-26)
            self._send([r for r in (self.handle(m) for m in msg if isinstance(m, dict)) if r] or None)
        elif isinstance(msg, dict):
            if msg.get("method") == "tools/call" and msg.get("id") is not None:
                threading.Thread(target=lambda: self._send(self.handle(msg)), daemon=True).start()
            else:
                self._send(self.handle(msg))

    def run(self, transport: str = "stdio") -> None:
        if transport != "stdio":
            raise SystemExit(f"lean_mcp: only stdio is served (asked: {transport})")
        # the protocol owns the real stdout; anything a tool prints goes to stderr
        self._out = os.fdopen(os.dup(sys.stdout.fileno()), "wb", buffering=0)
        sys.stdout = sys.stderr
        for raw in sys.stdin.buffer:
            raw = raw.strip()
            if not raw:
                continue
            try:
                msg = json.loads(raw)
            except ValueError as exc:
                self._send({"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": f"Parse error: {exc}"}})
                continue
            self._serve_one(msg)


class _RpcError(Exception):
    def __init__(self, code: int, message: str):
        super().__init__(message)
        self.code = code
