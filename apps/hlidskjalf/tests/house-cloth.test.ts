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
];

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
