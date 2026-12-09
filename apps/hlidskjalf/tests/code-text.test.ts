import { describe, expect, test } from 'bun:test';
import {
  MAX_BYTES,
  MAX_LINES,
  SHOWN_LINES,
  expandTabs,
  formatCode,
  guard,
  kindOf,
  prettyJson,
  splitLines,
} from '../src/components/codeText.ts';

describe('kindOf', () => {
  test('picks the viewer from the extension', () => {
    expect(kindOf('model-chain.json')).toBe('json');
    expect(kindOf('LEDGER.JSONL')).toBe('jsonl');
    expect(kindOf('events.ndjson')).toBe('jsonl');
    expect(kindOf('fleet.yaml')).toBe('text');
    expect(kindOf('notes')).toBe('text');
  });
});

describe('splitLines', () => {
  test('splits every line ending and drops one trailing newline', () => {
    expect(splitLines('a\nb\r\nc\rd\n')).toEqual(['a', 'b', 'c', 'd']);
    expect(splitLines('a\n\n')).toEqual(['a', '']);
    expect(splitLines('')).toEqual(['']);
    expect(splitLines('one')).toEqual(['one']);
  });
});

describe('expandTabs', () => {
  test('expands to the next tab stop', () => {
    expect(expandTabs('\tx')).toBe('    x');
    expect(expandTabs('ab\tx')).toBe('ab  x');
    expect(expandTabs('abcd\tx')).toBe('abcd    x');
    expect(expandTabs('no tabs')).toBe('no tabs');
  });
});

describe('prettyJson', () => {
  test('re-indents with two spaces', () => {
    expect(prettyJson('{"a":1,"b":[1,2],"c":{}}')).toBe(
      '{\n  "a": 1,\n  "b": [\n    1,\n    2\n  ],\n  "c": {}\n}',
    );
  });
  test('keeps number literals exactly as written', () => {
    const out = prettyJson('{"big":12345678901234567890,"f":1.50,"e":1E+3,"n":-0}');
    expect(out).toContain('"big": 12345678901234567890');
    expect(out).toContain('"f": 1.50');
    expect(out).toContain('"e": 1E+3');
    expect(out).toContain('"n": -0');
  });
  test('leaves punctuation and escapes inside strings alone', () => {
    const out = prettyJson('{"s":"a, b: {c} [d] \\"q\\" \\\\"}');
    expect(out).toBe('{\n  "s": "a, b: {c} [d] \\"q\\" \\\\"\n}');
  });
  test('empty containers stay on one line, even with space inside', () => {
    expect(prettyJson('[ ]')).toBe('[]');
    expect(prettyJson('{"a":[ ],"b":{ }}')).toBe('{\n  "a": [],\n  "b": {}\n}');
  });
  test('scalars and invalid text', () => {
    expect(prettyJson(' 42 ')).toBe('42');
    expect(prettyJson('{"a":')).toBeNull();
    expect(prettyJson('{a:1}')).toBeNull();
  });
});

describe('formatCode', () => {
  test('json: numbered pretty lines', () => {
    const doc = formatCode('{"a":1,"b":2}', 'json');
    expect(doc.lines).toEqual(['{', '  "a": 1,', '  "b": 2', '}']);
    expect(doc.gutter).toEqual(['1', '2', '3', '4']);
    expect(doc.notice).toBeUndefined();
  });
  test('json that does not parse: one quiet notice and the raw text', () => {
    const doc = formatCode('{"a": 1,\n', 'json');
    expect(doc.notice).toBe('not valid JSON — shown as written');
    expect(doc.lines).toEqual(['{"a": 1,']);
  });
  test('jsonl: one numbered record per source line, continuations unnumbered', () => {
    const doc = formatCode('{"a":1}\nnot json\n\n[2]\n', 'jsonl');
    expect(doc.lines).toEqual(['{', '  "a": 1', '}', 'not json', '', '[', '  2', ']']);
    expect(doc.gutter).toEqual(['1', '', '', '2', '3', '4', '', '']);
    expect(doc.notice).toBe('1 line not valid JSON — shown as written');
  });
  test('text: tabs expanded, every line numbered', () => {
    const doc = formatCode('a:\n\tb: 1\n', 'text');
    expect(doc.lines).toEqual(['a:', '    b: 1']);
    expect(doc.gutter).toEqual(['1', '2']);
  });
  test('a 2-line file has exactly 2 rows', () => {
    expect(formatCode('one\ntwo\n', 'text').lines.length).toBe(2);
  });
});

describe('size guard', () => {
  test('a small file passes whole', () => {
    expect(guard('a\nb').notice).toBeUndefined();
  });
  test('over the byte limit: a notice and the first lines only', () => {
    const line = 'x'.repeat(399);
    const text = Array.from({ length: Math.ceil(MAX_BYTES / 400) + 10 }, () => line).join('\n');
    const doc = formatCode(text, 'text');
    expect(doc.notice).toContain('large file');
    expect(doc.lines.length).toBe(SHOWN_LINES);
    expect(doc.gutter.at(-1)).toBe(String(SHOWN_LINES));
  });
  test('over the line limit while small in bytes: guarded too', () => {
    const text = Array.from({ length: MAX_LINES + 5 }, (_, i) => String(i)).join('\n');
    const doc = formatCode(text, 'text');
    expect(doc.lines.length).toBe(SHOWN_LINES);
    expect(doc.notice).toContain('showing the first 5,000 lines');
  });
  test('a guarded json is shown raw, never half-parsed', () => {
    const text = '[\n' + Array.from({ length: MAX_LINES + 5 }, () => '1,').join('\n') + '\n1]';
    const doc = formatCode(text, 'json');
    expect(doc.lines.length).toBe(SHOWN_LINES);
    expect(doc.notice).toContain('large file');
    expect(doc.notice).not.toContain('not valid JSON');
  });
  test('pretty-printing that grows past the line limit is capped', () => {
    const rec = JSON.stringify({ a: 1, b: 2, c: 3, d: 4 });
    const text = Array.from({ length: 4_000 }, () => rec).join('\n');
    const doc = formatCode(text, 'jsonl');
    expect(doc.lines.length).toBe(SHOWN_LINES);
    expect(doc.notice).toContain('long view (24,000 lines)');
  });
});
