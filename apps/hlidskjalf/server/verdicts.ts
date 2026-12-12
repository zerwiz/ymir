/* ---- Forseti's verdict on a pull request, read from the judge's own record (plan 406 §3.8) ----------------------
 *
 * The judge writes ONE file per PR under <state>/eindri-reports/ (bin/forge/review-verdict.sh and the review spine).
 * Two names are in use, and both are read here, never a third:
 *   pr-<owner>--<repo>-<n>-review.md   the review spine (eindri-review-spawn.sh), lower-cased: names the repository
 *   pr-<n>-review.md                   the older seat (review-seat.sh): the number alone, so it is trusted for a
 *                                      repository only when its text names that repository, or when the repository
 *                                      is the gate's own and the file names no other
 * The verdict inside is read the same three ways the judges have written it:
 *   verdict[1]{result,count,list,seal}:  then a TOON row whose first cell is the result
 *   a line `verdict: APPROVE` (bold or not)
 *   a first line that IS the result (PASS, REFUSE, NEEDS-REWORK)
 * A file with none of these is `unread` (shown, never guessed); a review that ended with no verdict says `none`.
 * Nothing here is cached and nothing is written: Glitnir's board memoises the whole answer.
 */
import { readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';

export type Verdict = {
  result: string; // APPROVE · PASS · NEEDS-REWORK · REFUSE · none · unread
  items?: number; // the rework items the judge counted, when it did
  head?: string; // the head the judge judged, as written (7 to 40 hex)
  stale: boolean; // the PR's head has moved past the judged head
  at: string; // when the file was last written (ISO)
  file: string; // the file's name under eindri-reports/
};

const RESULTS = ['NEEDS-REWORK', 'APPROVE', 'PASS', 'REFUSE', 'REWORK', 'HOLD'];
const RESULT_RE = new RegExp(`\\b(${RESULTS.join('|')})\\b`);

export function parseVerdict(text: string): { result: string; items?: number; head?: string } {
  const lines = text.split('\n');
  let result = '';
  let items: number | undefined;
  const toon = lines.findIndex((l) => /^\s*verdict\[1\]\{result/.test(l));
  if (toon >= 0) {
    const cells = [...(lines[toon + 1] ?? '').matchAll(/"((?:[^"\\]|\\.)*)"/g)].map((m) => m[1]);
    if (cells[0]) result = cells[0].toUpperCase();
    const n = Number.parseInt(cells[1] ?? '', 10);
    if (Number.isFinite(n)) items = n;
  }
  if (!result) {
    const line = lines.find((l) => /^[\s#*>-]*verdict\s*\**\s*[:—-]/i.test(l));
    const m = line ? RESULT_RE.exec(line.toUpperCase()) : null;
    if (m) result = m[1];
  }
  if (!result) {
    const first = lines.find((l) => l.trim()) ?? '';
    const m = /^[\s#*]*(NEEDS-REWORK|PASS|REFUSE|APPROVE)\b/.exec(first.toUpperCase());
    if (m) result = m[1];
    else if (/ENDED WITHOUT A VERDICT|no verdict/i.test(first)) result = 'none';
  }
  const h = /\bhead[^0-9a-f\n]{0,12}([0-9a-f]{7,40})\b/i.exec(text);
  return { result: result || 'unread', items, head: h?.[1] };
}

/** The verdict file for one PR, or null when the judge has written none for it. */
export function verdictFor(reportsDir: string, repo: string, n: number, head: string, ownRepo = ''): Verdict | null {
  const [owner, name] = repo.toLowerCase().split('/');
  if (!owner || !name || !Number.isInteger(n) || n <= 0) return null;
  const named = `pr-${owner}--${name}-${n}-review.md`;
  const bare = `pr-${n}-review.md`;
  for (const file of [named, bare]) {
    let text: string;
    let at: string;
    try {
      const path = join(reportsDir, file);
      text = readFileSync(path, 'utf8');
      at = statSync(path).mtime.toISOString();
    } catch {
      continue;
    }
    if (file === bare) {
      const low = text.toLowerCase();
      const first = (text.split('\n').find((l) => l.trim()) ?? '').toLowerCase();
      const namesIt = low.includes(`${owner}/${name}`) || new RegExp(`\\b${name.replace(/[^a-z0-9]/g, '.')}\\b`).test(first);
      const namesOther = [...first.matchAll(/\b([a-z0-9_.-]+)\/([a-z0-9_.-]+)\b/g)].some((m) => `${m[1]}/${m[2]}` !== `${owner}/${name}`);
      if (!namesIt && !(ownRepo.toLowerCase() === `${owner}/${name}` && !namesOther)) continue;
    }
    const v = parseVerdict(text);
    const stale = Boolean(v.head && head && !head.toLowerCase().startsWith(v.head.toLowerCase()));
    return { ...v, stale, at, file };
  }
  return null;
}
