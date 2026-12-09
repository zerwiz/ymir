// The pure half of the Skrymir code viewer: everything that turns a file's text
// into numbered lines. No React, no DOM, so it is tested on its own
// (tests/code-text.test.ts) and the component stays a thin renderer.

export type CodeKind = 'json' | 'jsonl' | 'text';

export interface CodeDoc {
  kind: CodeKind;
  /** The lines to show, tabs already expanded. */
  lines: string[];
  /** One label per line: a line number, or '' for a continuation line. */
  gutter: string[];
  /** One quiet line above the text: a parse failure or a size guard. */
  notice?: string;
}

/** Above this many bytes the file is shown in part. */
export const MAX_BYTES = 2 * 1024 * 1024;
/** Above this many lines the file is shown in part, even when it is small in bytes. */
export const MAX_LINES = 20_000;
/** How much is shown once a guard has tripped. */
export const SHOWN_LINES = 5_000;
/** Tab stop width. */
export const TAB = 4;

/** The viewer that fits a file name. */
export function kindOf(name: string): CodeKind {
  if (/\.(jsonl|ndjson)$/i.test(name)) return 'jsonl';
  if (/\.json$/i.test(name)) return 'json';
  return 'text';
}

/** Split on \n, \r\n or \r; a trailing newline does not make an empty last line. */
export function splitLines(text: string): string[] {
  if (text === '') return [''];
  const lines = text.split(/\r\n|\r|\n/);
  if (lines.length > 1 && lines[lines.length - 1] === '') lines.pop();
  return lines;
}

/** Expand tabs to the next multiple of `width` columns, so indentation lines up. */
export function expandTabs(line: string, width = TAB): string {
  if (!line.includes('\t')) return line;
  let out = '';
  for (const ch of line) {
    if (ch === '\t') out += ' '.repeat(width - (out.length % width));
    else out += ch;
  }
  return out;
}

/**
 * Re-indent JSON text with 2 spaces, WITHOUT parsing it into values: every string
 * and number keeps its literal text (a JSON.parse round-trip would turn
 * 12345678901234567890 into 12345678901234567000 and 1.50 into 1.5). Returns null
 * when the text is not valid JSON.
 */
export function prettyJson(text: string, indent = 2): string | null {
  try {
    JSON.parse(text);
  } catch {
    return null;
  }
  const pad = (n: number) => ' '.repeat(n * indent);
  let out = '';
  let depth = 0;
  let i = 0;
  const n = text.length;
  while (i < n) {
    const ch = text[i];
    if (ch === '"') {
      let j = i + 1;
      while (j < n && text[j] !== '"') j += text[j] === '\\' ? 2 : 1;
      out += text.slice(i, j + 1);
      i = j + 1;
      continue;
    }
    if (ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r') {
      i++;
      continue;
    }
    if (ch === '{' || ch === '[') {
      // An empty object or array stays on one line: {} and [].
      let j = i + 1;
      while (j < n && /\s/.test(text[j])) j++;
      const close = ch === '{' ? '}' : ']';
      if (text[j] === close) {
        out += ch + close;
        i = j + 1;
        continue;
      }
      depth++;
      out += ch + '\n' + pad(depth);
      i++;
      continue;
    }
    if (ch === '}' || ch === ']') {
      depth--;
      out += '\n' + pad(depth) + ch;
      i++;
      continue;
    }
    if (ch === ',') {
      out += ',\n' + pad(depth);
      i++;
      continue;
    }
    if (ch === ':') {
      out += ': ';
      i++;
      continue;
    }
    // A number, true, false or null: copied as written.
    let j = i;
    while (j < n && !/[\s,:{}[\]"]/.test(text[j])) j++;
    out += text.slice(i, j);
    i = j;
  }
  return out;
}

function numbered(lines: string[]): string[] {
  return lines.map((_, i) => String(i + 1));
}

/** The size guard: the text to format and the notice to show, or the whole text. */
export function guard(text: string): { text: string; notice?: string } {
  const bytes = new TextEncoder().encode(text).length;
  if (bytes <= MAX_BYTES) {
    // Count newlines without building an array for a small file.
    let count = 1;
    for (let i = 0; i < text.length && count <= MAX_LINES; i++) if (text.charCodeAt(i) === 10) count++;
    if (count <= MAX_LINES) return { text };
  }
  const head = splitLines(text).slice(0, SHOWN_LINES).join('\n');
  const mb = (bytes / (1024 * 1024)).toFixed(1);
  return {
    text: head,
    notice: `large file (${mb} MB) — showing the first ${SHOWN_LINES.toLocaleString('en-US')} lines`,
  };
}

/** Turn a file's text into numbered lines for the viewer. */
export function formatCode(text: string, kind: CodeKind): CodeDoc {
  const g = guard(text);
  const guarded = g.notice !== undefined;
  const notes: string[] = g.notice ? [g.notice] : [];

  if (kind === 'json' && !guarded) {
    const pretty = prettyJson(g.text);
    if (pretty !== null) {
      const lines = splitLines(pretty).map((l) => expandTabs(l));
      return cap({ kind, lines, gutter: numbered(lines) }, notes, guarded);
    }
    if (g.text.trim() !== '') notes.push('not valid JSON — shown as written');
  }

  if (kind === 'jsonl') {
    const lines: string[] = [];
    const gutter: string[] = [];
    let bad = 0;
    splitLines(g.text).forEach((raw, i) => {
      const pretty = raw.trim() === '' ? null : prettyJson(raw);
      if (pretty === null && raw.trim() !== '') bad++;
      const part = pretty === null ? [raw] : splitLines(pretty);
      part.forEach((l, k) => {
        lines.push(expandTabs(l));
        gutter.push(k === 0 ? String(i + 1) : '');
      });
    });
    if (bad) notes.push(`${bad} line${bad === 1 ? '' : 's'} not valid JSON — shown as written`);
    return cap({ kind, lines, gutter }, notes, guarded);
  }

  const lines = splitLines(g.text).map((l) => expandTabs(l));
  return cap({ kind, lines, gutter: numbered(lines) }, notes, guarded);
}

// Pretty-printing grows a file; the shown lines are capped after it too, so the
// pane never builds more than SHOWN_LINES rows of text from a guarded file.
function cap(doc: CodeDoc, notes: string[], guarded: boolean): CodeDoc {
  const total = doc.lines.length;
  if ((guarded || total > MAX_LINES) && total > SHOWN_LINES) {
    doc.lines = doc.lines.slice(0, SHOWN_LINES);
    doc.gutter = doc.gutter.slice(0, SHOWN_LINES);
    if (!guarded) {
      notes.unshift(
        `long view (${total.toLocaleString('en-US')} lines) — showing the first ${SHOWN_LINES.toLocaleString('en-US')}`,
      );
    }
  }
  if (notes.length) doc.notice = notes.join(' · ');
  return doc;
}
