#!/usr/bin/env node
// Drives the vendored session-scan library over many files in one process and keeps only what the
// scanner stores. stdin: a JSON array of session files. stdout: NDJSON, each line tagged with the
// file's index; every file ends with {i, done} or {i, error}. usage: read.mjs <unpacked package dir>
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const { scanSession } = await import(pathToFileURL(join(process.argv[2], "dist/src/index.js")).href);
const files = JSON.parse(readFileSync(0, "utf8"));
const out = (row) => new Promise((done) => {
  if (process.stdout.write(`${JSON.stringify(row)}\n`)) done();
  else process.stdout.once("drain", done);
});

// ── What session-scan 0.1.0 misses: current Codex runs a script (`exec`) whose shell commands sit inside the
// code, and answers in content blocks that say "Script failed" instead of an exit code.
const CODEX_BLOCKS = '[{"type":"input_text","text":"Script ';
const CODEX_COMMAND = /exec_command\(\s*\{\s*["']?cmd["']?\s*:\s*("(?:[^"\\]|\\.)*")/g;

function codexCommands(code) {
  return [...String(code ?? "").matchAll(CODEX_COMMAND)].flatMap((m) => {
    try { return [JSON.parse(m[1])]; } catch { return []; }
  });
}

function codexResult(content) {
  if (!content.startsWith(CODEX_BLOCKS)) return null;
  let blocks;
  try { blocks = JSON.parse(content); } catch { return null; }
  const text = blocks.map((b) => String(b?.text ?? "")).join("\n");
  const failed = text.startsWith("Script failed") || /"exit_code":\s*[1-9]/.test(text);
  return { failed, text };
}

// The call's arguments as a short hash: the breaker asks only whether two calls are the same one.
const sig = (value) => createHash("sha1").update(JSON.stringify(value) ?? "").digest("hex");

function slim(e) {
  if (e.type === "session_start") return { type: e.type, id: e.id, timestamp: e.timestamp, cwd: e.cwd, model: e.model };
  if (e.type === "assistant_message") {
    const calls = (e.toolCalls ?? []).map((c) => {
      const a = c.arguments ?? {};
      const command = a.command ?? a.cmd;
      const inside = c.name === "exec" ? codexCommands(a.raw) : [];
      if (inside.length) return { id: c.id, name: "shell", command: inside.join("\n"), sig: sig(a) };
      return { id: c.id, name: c.name, command: Array.isArray(command) ? command.join(" ") : command, sig: sig(a) };
    });
    return calls.length || e.usage ? { type: e.type, model: e.model, usage: e.usage, toolCalls: calls } : null;
  }
  if (e.type === "tool_result") {
    const codex = codexResult(String(e.content ?? ""));
    const failed = e.isError === true || codex?.failed === true;
    return {
      type: e.type, id: e.id, timestamp: e.timestamp, toolCallId: e.toolCallId, toolName: e.toolName,
      isError: failed, exitCode: e.exitCode,
      // Only a failure's text is ever looked at; the end of a long output holds the error.
      content: failed ? String(codex?.text ?? e.content ?? "").slice(-2000) : undefined,
    };
  }
  return null;
}

for (let i = 0; i < files.length; i++) {
  try {
    for await (const event of scanSession(files[i])) {
      const row = slim(event);
      if (row) await out({ i, event: row });
    }
    await out({ i, done: true });
  } catch (error) {
    await out({ i, error: String(error?.message ?? error).slice(0, 200) });
  }
}
