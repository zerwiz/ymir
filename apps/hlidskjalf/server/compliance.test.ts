// compliance.test.ts — the Reviews/Checks compliance read is cached once, not per poll (plan 448, P-0169).
//   node --test apps/hlidskjalf/server/compliance.test.ts
import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { createComplianceReader, COMPLIANCE_TTL_MS, COMPLIANCE_TIMEOUT_S } from './compliance.ts';

const JSON_OUT = JSON.stringify({
  checks: [
    { id: 'config', status: 'PASS', detail: 'clean' },
    { id: 'hoard', status: 'PASS', detail: 'clean' },
  ],
});

describe('the compliance reader', () => {
  test('one run answers every caller inside the window', async () => {
    let calls = 0;
    let t = 1_000_000;
    const read = createComplianceReader(async () => {
      calls += 1;
      return JSON_OUT;
    }, COMPLIANCE_TTL_MS, () => t);
    const first = await read();
    const second = await read();
    assert.equal(calls, 1);
    assert.equal(first.length, 2);
    assert.deepEqual(second, first);
    t += COMPLIANCE_TTL_MS + 1;
    await read();
    assert.equal(calls, 2);
  });

  test('concurrent polls share one in-flight pass', async () => {
    let calls = 0;
    let release: (value: string) => void = () => {};
    const pending = new Promise<string>((resolve) => {
      release = resolve;
    });
    const read = createComplianceReader(async () => {
      calls += 1;
      return pending;
    });
    const a = read();
    const b = read();
    release(JSON_OUT);
    const [ra, rb] = await Promise.all([a, b]);
    assert.equal(calls, 1);
    assert.equal(ra.length, 2);
    assert.deepEqual(rb, ra);
  });

  test('a broken answer is empty rows, not a crash', async () => {
    const read = createComplianceReader(async () => 'not json');
    assert.deepEqual(await read(), []);
  });

  test('the cache covers five minutes and the check gets the time it needs', () => {
    assert.ok(COMPLIANCE_TTL_MS >= 5 * 60_000);
    assert.ok(COMPLIANCE_TIMEOUT_S >= 60);
  });
});
