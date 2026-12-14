"""`score` — julia, through the vendored jev client, gives every unscored failure a cause and a risk.

julia is a local decision model on the CPU or GPU of the operator's own rail: one forward pass, no paid
API. Its door is `JEV_LOCAL_URL` (…/v1/systemone), its key `JEV_LOCAL_API_KEY`, else the rail's
`LLAMA_SWAP_API_KEY`. All three: env, else hoard, so a machine without its own rail names another's once.
"""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from typing import Callable, Mapping

from .common import CODE_ROOT, ScanError, environment, secret, user_home
from .store import Store

# julia matches the words of an error, so each description quotes what the error says. Measured 2026-12-10 on
# nine synthetic cases: this wording 7/9, prose descriptions 1/9. It reads "No such file" as `environment`.
CAUSES = {
    "wrong_path": "No such file or directory",
    "wrong_usage": "unrecognized argument or syntax error",
    "stale_edit": "text to replace was not found in the file",
    "environment": "command not found, permission denied or network error",
    "timeout": "the command timed out",
    "guard_refusal": "refused or blocked by a guard",
    "check_failed": "a test failed",
    "harmless_probe": "no output, exit code 1",
}
# A weak signal: julia's risk answer did not track real harm in the same measurement. Shown, never acted on.
RISKS = ["trivial", "annoying", "dangerous"]
SCRIPT = CODE_ROOT / "tools" / "jev" / "score-failures.ts"


def typescript_runtime(env: Mapping[str, str]) -> str:
    """The jev client is TypeScript. Some distro builds of Node cannot load it; bun can."""
    node = shutil.which("node", path=env.get("PATH"))
    if node:
        probe = subprocess.run([node, "-p", "Boolean(process.features.typescript)"], env=dict(env),
                               capture_output=True, text=True, timeout=30, check=False)
        if probe.stdout.strip() == "true":
            return node
    bun = shutil.which("bun", path=env.get("PATH")) or shutil.which("bun", path=str(user_home(env) / ".bun" / "bin"))
    if bun:
        return bun
    raise ScanError("the jev client needs a Node that runs TypeScript (22.18+ with type stripping) or bun")


def jev_scorer(env: Mapping[str, str]) -> Callable[[list[dict]], list[dict]]:
    def run(items: list[dict]) -> list[dict]:
        runtime = typescript_runtime(env)
        child = {**env, "JEV_BACKEND": env.get("JEV_BACKEND") or "local"}
        if child["JEV_BACKEND"] == "local":
            url = secret(env, "JEV_LOCAL_URL")
            if url:
                child["JEV_LOCAL_URL"] = url
            key = secret(env, "JEV_LOCAL_API_KEY") or secret(env, "LLAMA_SWAP_API_KEY")
            if key:
                child["JEV_LOCAL_API_KEY"] = key
        request = json.dumps({"causes": CAUSES, "risks": RISKS, "items": items})
        try:
            done = subprocess.run([runtime, str(SCRIPT)], input=request, env=child, capture_output=True,
                                  text=True, timeout=1800, check=False)
        except subprocess.TimeoutExpired as error:
            raise ScanError(f"julia did not answer within {int(error.timeout)} seconds") from error
        verdicts = [json.loads(line) for line in done.stdout.splitlines() if line.startswith("{")]
        if done.returncode != 0 and not verdicts:
            # The thrown error's own line, not the source line the runtime prints above the stack.
            errors = [line.strip() for line in done.stderr.splitlines() if re.match(r"\s*(\w*Error|error):", line)]
            raise ScanError(f"julia did not answer: {(errors or [done.stderr.strip()])[0][:300]}. "
                            "Set JEV_LOCAL_URL to a rail that serves julia-1.")
        return verdicts

    return run


def score(db: Store, env: Mapping[str, str] | None = None, limit: int = 500,
          scorer: Callable[[list[dict]], list[dict]] | None = None) -> dict:
    db.migrate()
    rows = db.query(f"""SELECT f.seat, f.sid, f.event_id, e.tool, e.scripts, f.error_kind, f.excerpt
        FROM agent_sessions.failure f JOIN agent_sessions.event e USING (seat, sid, event_id)
        WHERE f.scored_at IS NULL ORDER BY e.ts DESC NULLS LAST LIMIT {int(limit)}""")
    if not rows:
        return {"scored": 0}
    items = [{"key": json.dumps([r["seat"], r["sid"], r["event_id"]]), "tool": r["tool"], "scripts": r["scripts"],
              "error_kind": r["error_kind"], "excerpt": r["excerpt"]} for r in rows]
    verdicts = (scorer or jev_scorer(environment(env)))(items)
    updates = []
    for verdict in verdicts:
        seat, sid, event_id = json.loads(verdict["key"])
        updates.append({"seat": seat, "sid": sid, "event_id": event_id, "cause_class": verdict["cause_class"],
                        "risk": verdict["risk"], "confidence": verdict.get("confidence")})
    if updates:
        db.run(f"""UPDATE agent_sessions.failure f
SET cause_class = x.cause_class, risk = x.risk, confidence = x.confidence, scored_at = now()
FROM jsonb_to_recordset({db.literal(updates)})
  AS x(seat text, sid text, event_id text, cause_class text, risk real, confidence real)
WHERE (f.seat, f.sid, f.event_id) = (x.seat, x.sid, x.event_id);""")
    return {"scored": len(updates), "asked": len(items)}
