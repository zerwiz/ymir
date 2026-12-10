/**
 * helm-guard — the helm may not take the wrong road (plan 343).
 *
 * A thin adapter: pi's `tool_call` for bash, write and edit goes to bin/gates/checks/helm_guard.py,
 * which reads the one rule table (helm-guard.rules.json). Claude Code's PreToolUse hook runs the same
 * file, so the two harnesses cannot disagree. Exit 2 blocks the call with the guard's own words.
 *
 * It starts nothing in the factory (RULES/13 §6) and never blocks on its own failure.
 */

import { spawnSync } from "node:child_process";
import { existsSync, realpathSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

function findGuard(): string {
  let dir = dirname(realpathSync(fileURLToPath(import.meta.url)));
  while (dir !== dirname(dir)) {
    const guard = join(dir, "bin", "gates", "checks", "helm_guard.py");
    if (existsSync(guard)) return guard;
    dir = dirname(dir);
  }
  return "";
}

export default function helmGuard(pi: any) {
  const guard = findGuard();

  pi.on("tool_call", async (event: any, ctx: any) => {
    const input = event?.input ?? {};
    let subject: string[];
    if (event.toolName === "bash") subject = ["--command", String(input.command ?? "")];
    else if (event.toolName === "write" || event.toolName === "edit") subject = ["--write", String(input.path ?? "")];
    else return {};
    if (!guard || !subject[1]) return {};

    const run = spawnSync(
      "python3",
      [guard, ...subject, "--cwd", ctx?.cwd || process.cwd(), "--session-pid", String(process.pid)],
      { encoding: "utf8", timeout: 30000 },
    );
    const said = (run.stderr || "").trim();
    if (run.status === 2) return { block: true, reason: said || "refused by the helm guard" };
    if (said) ctx?.ui?.notify?.(said, "warning");
    return {};
  });
}
