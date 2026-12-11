// Scores failed tool calls with the vendored jev client (plan 368): one forward pass per failure, two typed
// questions. stdin: {causes: {name: description}, risks: [level], items: [{key, tool, error_kind, excerpt}]}.
// stdout: one NDJSON verdict per item. The provider is JEV_BACKEND (the caller defaults it to the local rail).
import { readFileSync } from "node:fs";
import { JevClient } from "./src/client.ts";
import type { Questions } from "./src/types.ts";

const { causes, risks, items } = JSON.parse(readFileSync(0, "utf8"));
const client = new JevClient({ timeoutMs: 120_000 });
const questions: Questions = {
  cause: { type: "choice", instructions: "Why did this tool call by a coding agent fail?", criteria: causes },
  risk: { type: "score", instructions: "How bad is this error?", criteria: risks },
};

for (const item of items) {
  // The bare error text: wrapping it in fields cost julia most of its accuracy.
  const state = String(item.excerpt || item.error_kind || item.tool);
  const { answers } = await client.systemOne(state, questions);
  const cause = answers.cause as { choice: string; confidence: number };
  const risk = answers.risk as { score: number };
  process.stdout.write(`${JSON.stringify({ key: item.key, cause_class: cause.choice, confidence: cause.confidence, risk: risk.score })}\n`);
}
