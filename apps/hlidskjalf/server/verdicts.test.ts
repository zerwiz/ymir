import { describe, expect, test } from 'bun:test';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { parseVerdict, verdictFor } from './verdicts.ts';

/* The three shapes the judges have written, and the two file names, on a planted reports folder. */

const HEAD = 'e74bbcf23ebd9446441e1d2b54c6a57d57c7a862';

function reports(files: Record<string, string>): string {
  const dir = mkdtempSync(join(tmpdir(), 'verdicts-'));
  for (const [name, text] of Object.entries(files)) writeFileSync(join(dir, name), text);
  return dir;
}

describe('parseVerdict', () => {
  test('reads the TOON row: result and the count of rework items', () => {
    const v = parseVerdict('# Forseti\n\nverdict[1]{result,count,list,seal}:\n  "NEEDS-REWORK","3","1) a","holds seal"\n');
    expect(v.result).toBe('NEEDS-REWORK');
    expect(v.items).toBe(3);
  });
  test('reads a `verdict:` line, bold or not', () => {
    expect(parseVerdict('# PR 1\n\n**Verdict:** APPROVE — seal-ready\n').result).toBe('APPROVE');
    expect(parseVerdict('# PR 1\nverdict: NEEDS-REWORK. Two items.\n').result).toBe('NEEDS-REWORK');
  });
  test('reads a first line that is the result', () => {
    expect(parseVerdict('REFUSE\nthe gate is red\n').result).toBe('REFUSE');
  });
  test('a review that ended with no verdict says none; an unreadable one says unread', () => {
    expect(parseVerdict('# pr-x-review — REVIEW ENDED WITHOUT A VERDICT\n').result).toBe('none');
    expect(parseVerdict('# notes\nsomething else\n').result).toBe('unread');
  });
  test('finds the judged head', () => {
    expect(parseVerdict(`Branch x, head \`${HEAD}\`\nverdict: APPROVE\n`).head).toBe(HEAD);
  });
});

describe('verdictFor', () => {
  test('the named file wins, and a moved head is stale', () => {
    const dir = reports({
      'pr-zerwiz--ymir-999-review.md': `# Forseti — PR #999\nhead \`e74bbcf23\`\nverdict: APPROVE\n`,
      'pr-999-review.md': 'REFUSE\n',
    });
    const v = verdictFor(dir, 'zerwiz/ymir', 999, HEAD, 'zerwiz/ymir');
    expect(v?.result).toBe('APPROVE');
    expect(v?.file).toBe('pr-zerwiz--ymir-999-review.md');
    expect(v?.stale).toBe(false);
    expect(verdictFor(dir, 'zerwiz/ymir', 999, 'ffff' + HEAD.slice(4), 'zerwiz/ymir')?.stale).toBe(true);
  });
  test('the repository name is lower-cased, as the spine writes it', () => {
    const dir = reports({ 'pr-zerwiz--growthagent-88-review.md': 'verdict: NEEDS-REWORK\n' });
    expect(verdictFor(dir, 'zerwiz/GrowthAgent', 88, HEAD)?.result).toBe('NEEDS-REWORK');
  });
  test('a bare-number file belongs to the repository it names, never to another with the same number', () => {
    const dir = reports({ 'pr-18-review.md': "# Forseti's verdict — gimle PR #18\nverdict: APPROVE\n" });
    expect(verdictFor(dir, 'zerwiz/gimle', 18, HEAD, 'zerwiz/ymir')?.result).toBe('APPROVE');
    expect(verdictFor(dir, 'zerwiz/odrerir', 18, HEAD, 'zerwiz/ymir')).toBeNull();
  });
  test("a bare-number file that names no repository is the gate's own repository's", () => {
    const dir = reports({ 'pr-860-review.md': '# PR 860 review\nverdict: APPROVE\n' });
    expect(verdictFor(dir, 'zerwiz/ymir', 860, HEAD, 'zerwiz/ymir')?.result).toBe('APPROVE');
    expect(verdictFor(dir, 'zerwiz/smidja', 860, HEAD, 'zerwiz/ymir')).toBeNull();
  });
  test('no file is no verdict', () => {
    expect(verdictFor(reports({}), 'zerwiz/ymir', 1, HEAD)).toBeNull();
  });
});
