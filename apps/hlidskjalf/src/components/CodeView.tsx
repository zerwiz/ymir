import { useMemo } from 'react';
import { formatCode, kindOf } from './codeText';

/**
 * A file as numbered lines: a gutter that is not part of the selection, no wrap,
 * horizontal scroll. The gutter and the text are two <pre> blocks of the same
 * line height, so a file of thousands of lines is two text nodes, not thousands
 * of React rows. All shaping is in ./codeText (pure, tested).
 */
export function CodeView({ name, source }: { name: string; source: string }) {
  const doc = useMemo(() => formatCode(source, kindOf(name)), [name, source]);
  return (
    <div className="code-view" data-kind={doc.kind}>
      {doc.notice ? <div className="code-notice">{doc.notice}</div> : null}
      <div className="code-body">
        <pre className="code-gutter" aria-hidden="true">
          {doc.gutter.join('\n')}
        </pre>
        <pre className="code-text">{doc.lines.join('\n')}</pre>
      </div>
    </div>
  );
}
