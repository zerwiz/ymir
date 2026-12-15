// compliance.ts — the one cached reading of the compliance gate (plan 448, P-0169).
//
// The Reviews board and the Checks panel both read `compliance-check.sh --json`, and a page
// poll used to start the guard again for each caller: after a pin flip the gate was seen
// running secret-guard hundreds of times in a burst. One reader holds one answer for five
// minutes, shares an in-flight pass between concurrent callers, and allows the check the
// time it actually needs (120 s) instead of killing it at 12 s.

export const COMPLIANCE_TTL_MS = 5 * 60_000;
export const COMPLIANCE_TIMEOUT_S = 120;

export type ComplianceRunner = () => Promise<string>;

export function createComplianceReader(
  run: ComplianceRunner,
  ttlMs: number = COMPLIANCE_TTL_MS,
  now: () => number = Date.now,
): () => Promise<unknown[]> {
  let kept: { at: number; rows: unknown[] } | null = null;
  let inflight: Promise<unknown[]> | null = null;

  return async function read(): Promise<unknown[]> {
    if (kept && now() - kept.at < ttlMs) return kept.rows;
    if (inflight) return inflight;
    inflight = run()
      .then((out) => {
        let rows: unknown[] = [];
        try {
          rows = (JSON.parse(out) as { checks?: unknown[] }).checks ?? [];
        } catch {
          rows = [];
        }
        kept = { at: now(), rows };
        inflight = null;
        return rows;
      })
      .catch((e) => {
        inflight = null;
        throw e;
      });
    return inflight;
  };
}
