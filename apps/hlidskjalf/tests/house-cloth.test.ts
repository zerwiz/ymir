/* The House gate wears the house cloth (docs/design.md, midgard/design-system/tokens.css): no colour and no
 * font at a call site, only tokens, and no emoji in a label. Every file of the gate is read — the tabs are
 * found by directory, so a tab a later branch adds is judged here without a line changing. */
import { describe, expect, test } from 'bun:test';
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

const APP = join(import.meta.dir, '..');
const FILES = [
  'src/gates/House.tsx',
  'src/styles/house.css',
  ...readdirSync(join(APP, 'src/gates/house')).map((f) => `src/gates/house/${f}`),
];

const RULES: [string, RegExp][] = [
  ['a hex colour', /#[0-9a-fA-F]{3,8}\b(?![\w-])/],
  ['an rgb()/hsl() colour', /\b(?:rgba?|hsla?)\(/],
  ['a named colour in a colour property', /\b(?:color|background|border(?:-color)?|fill|stroke)\s*:\s*(?:white|black|red|green|blue|gray|grey|orange|yellow)\b/],
  ['a font family that is not a token', /font-family\s*:(?!\s*var\(--ymir-font-)/],
  ['a fontFamily in a style object', /fontFamily\s*:/],
  ['an emoji', /\p{Extended_Pictographic}/u],
  // the design steward's review (plan 259 §15.15): no modal, no type under the cloth's smallest step, no stripe
  ['a browser confirm, alert or prompt (draw an inline confirm)', /\bwindow\.(confirm|alert|prompt)\s*\(/],
  ['a font size in px (use the --ymir-s-* steps)', /font-size\s*:\s*\d+(\.\d+)?px/],
  ['a one-sided accent stripe (use a full border)', /border-(left|right)\s*:\s*[2-9]px|inset\s+[2-9]px\s+0\s+0/],
  ['a role the keyboard cannot drive (listbox/option without arrow keys)', /role="(listbox|option)"/],
];

describe('the House stylesheet parses', () => {
  // A merge once dropped a closing brace: every rule after it was swallowed into a phone-only @media block, so the
  // window looked fine on a phone and lost its styles on a desk. Count the braces outside comments and strings.
  test('every { has its }', () => {
    const css = readFileSync(join(APP, 'src/styles/house.css'), 'utf8').replace(/\/\*[\s\S]*?\*\//g, '').replace(/'[^'\n]*'|"[^"\n]*"/g, '');
    let depth = 0;
    let lowest = 0;
    for (const ch of css) {
      if (ch === '{') depth++;
      if (ch === '}') depth--;
      lowest = Math.min(lowest, depth);
    }
    expect({ depth, lowest }).toEqual({ depth: 0, lowest: 0 });
  });
});

describe('the House gate wears the house cloth', () => {
  for (const f of FILES) {
    test(f, () => {
      const text = readFileSync(join(APP, f), 'utf8')
        // a comment may name a rule; only code is judged
        .replace(/\/\*[\s\S]*?\*\//g, '')
        .replace(/^\s*\/\/.*$/gm, '');
      const found = RULES.filter(([, re]) => re.test(text)).map(([what]) => what);
      expect(found).toEqual([]);
    });
  }
});
