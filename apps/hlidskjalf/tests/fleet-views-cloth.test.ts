// fleet-views-cloth.test.ts — the fleet views wear the house cloth (docs/design.md, midgard/design-system/tokens.css):
// no colour or font is written at a call site, every colour is a --ymir token, no emoji is an icon, every button
// is a 44 px target with a verb in its label, and an unread value is drawn as "unmeasured", never 0.
//   bun test tests/fleet-views-cloth.test.ts
import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const SRC = readFileSync(join(import.meta.dir, '../src/components/FleetViews.tsx'), 'utf8');

describe('the fleet views wear the house cloth', () => {
  test('no hard-coded colour: no hex, rgb, hsl or named colour value', () => {
    expect(SRC.match(/#[0-9a-fA-F]{3,8}\b/g) ?? []).toEqual([]);
    expect(SRC.match(/\b(rgba?|hsla?)\(/g) ?? []).toEqual([]);
    const named = SRC.match(/(?:color|background|borderColor)\s*:\s*'(?!var\(--ymir-|inherit')[^']*'/g) ?? [];
    expect(named).toEqual([]);
  });

  test('every colour is a house token', () => {
    const uses = SRC.match(/var\(--[a-z0-9-]+\)/g) ?? [];
    expect(uses.length).toBeGreaterThan(0);
    for (const u of uses) expect(u.startsWith('var(--ymir-')).toBe(true);
  });

  test('no font is set at a call site', () => {
    expect(SRC.match(/fontFamily|font-family/g) ?? []).toEqual([]);
  });

  test('no emoji as an icon', () => {
    expect(SRC.match(/\p{Extended_Pictographic}/gu) ?? []).toEqual([]);
  });

  test('every button is a 44 px target and says what it does', () => {
    const buttons = SRC.split('<button').slice(1).map((b) => b.split('</button>')[0]);
    expect(buttons.length).toBeGreaterThan(0);
    for (const b of buttons) {
      expect(b).toContain('minHeight: 44');
      expect(b).toMatch(/'(Show|Hide) this run\\'s log'/);
    }
  });

  test('a sleeping seat is muted with its why, never drawn with the ok mark', () => {
    const cell = SRC.split('function RoadCell')[1].split('\n}\n')[0];
    expect(cell).toContain(`road.kind === 'asleep' ? <span className="muted">— asleep</span>`);
    expect(cell).toContain(`road.kind === 'none' || road.kind === 'asleep') && road.why`);
    expect(SRC).toContain('<RoadCell road={s.road} declared={s.declared} />');
  });

  test('an unread value is drawn as unmeasured, never as 0', () => {
    expect(SRC).toContain("const UN = 'unmeasured'");
    expect(SRC.match(/(\?\?|\|\|)\s*0\b/g) ?? []).toEqual([]);
  });
});
