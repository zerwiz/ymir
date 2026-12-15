// rest.test.ts — the window rests when nobody is looking (plan 428 phase 2).
//   bun test tests/rest.test.ts
import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { beatDue, IDLE_MS, restState } from '../src/services/rest';

const read = (p: string) => readFileSync(join(import.meta.dir, p), 'utf8');

describe('when the window rests', () => {
  test('seen and recently touched: awake', () => {
    expect(restState({ hidden: false, focused: true, idleMs: 0 })).toEqual({ hidden: false, away: false, rest: false });
  });
  test('seen but untouched: decoration rests, data keeps its pace', () => {
    expect(restState({ hidden: false, focused: true, idleMs: IDLE_MS })).toEqual({ hidden: false, away: false, rest: true });
  });
  test('unfocused or hidden: away and resting', () => {
    expect(restState({ hidden: false, focused: false, idleMs: 0 }).away).toBe(true);
    expect(restState({ hidden: true, focused: true, idleMs: 0 }).rest).toBe(true);
  });
  test('a poll runs at its pace when seen, six times slower when away, never when hidden', () => {
    const seen = { hidden: false, away: false, rest: false };
    const away = { hidden: false, away: true, rest: true };
    expect(beatDue(seen, 5000, 5000)).toBe(true);
    expect(beatDue(away, 5000, 5000)).toBe(false);
    expect(beatDue(away, 30_000, 5000)).toBe(true);
    expect(beatDue({ hidden: true, away: true, rest: true }, 600_000, 5000)).toBe(false);
  });
});

describe('everything that repaints or polls asks the watch', () => {
  test('the endless animations and the hearth rest', () => {
    const css = read('../src/styles/global.css');
    for (const cls of ['.fleet-edge', '.live-dot', '.ember', '.dots i']) expect(css).toContain(`[data-ymir-rest] ${cls}`);
    // the hearth the app really loads, by the path its own component imports
    const hearth = read('../src/components/EmberBackground.tsx').match(/from '(.*ember\.js)'/)![1];
    expect(read(`../src/components/${hearth}`)).toContain('data-ymir-rest');
  });
  test('no standing poll runs on a bare setInterval', () => {
    for (const f of ['app/App.tsx', 'components/Ward.tsx', 'components/FleetViews.tsx', 'components/SoakHealth.tsx',
      'gates/Cron.tsx', 'gates/Projects.tsx', 'gates/Runtime.tsx']) {
      expect(read(`../src/${f}`)).not.toContain('setInterval(');
    }
  });
});
