import { useCallback, useEffect, useRef, useState } from 'react';
import { houseGet, housePost, shippedLine, type HouseTab } from './api';

interface FileView {
  path: string;
  exists: boolean;
  body: string;
  updated: string | null;
}

interface Surface {
  file: string;
  target: string;
  state: 'seat' | 'other' | 'absent' | 'no-harness';
  harness: string;
}

interface CheckLine {
  ok: boolean;
  line: string;
}

interface InstructionsView {
  seat: { host: string; name: string | null };
  files: { all: FileView; seat: FileView };
  surfaces: Surface[];
  surfacesError: string | null;
  renders: { agents: { path: string; body: string }; claude: { path: string; body: string } };
  core: { path: string; body: string; why: string };
  check: { at: string; ok: boolean; lines: CheckLine[] } | null;
}

type Answer = { ok?: boolean; error?: string; [k: string]: unknown };

const STATE_WORDS: Record<Surface['state'], { word: string; tone: string }> = {
  seat: { word: 'reads this seat’s render', tone: 'ok' },
  other: { word: 'reads something else', tone: 'warn' },
  absent: { word: 'harness here, file missing', tone: 'bad' },
  'no-harness': { word: 'harness not installed', tone: 'unset' },
};

/** The Instructions room: what every agent loads, and the operator's own instructions inside it. */
function InstructionsRoom() {
  const [view, setView] = useState<InstructionsView | null>(null);
  const [err, setErr] = useState('');
  const [scope, setScope] = useState<'all' | 'seat'>('all');
  const [draft, setDraft] = useState('');
  const [busy, setBusy] = useState('');
  const [note, setNote] = useState('');
  const [checkLines, setCheckLines] = useState<CheckLine[]>([]);

  const load = useCallback(async () => {
    try {
      const v = await houseGet<InstructionsView>('/instructions');
      setView(v);
      setErr('');
      return v;
    } catch (e) {
      setErr(`The instructions did not load: ${(e as Error).message}`);
      return null;
    }
  }, []);

  useEffect(() => {
    void load().then((v) => { if (v) setDraft(v.files.all.body); });
  }, [load]);

  const file = view ? view.files[scope] : null;
  const dirty = file ? draft !== file.body : false;

  // Leaving a file with unsaved edits asks inline (no modal): *Leave without saving* or *Keep editing*.
  const [leaving, setLeaving] = useState<'all' | 'seat' | null>(null);
  const leaveRef = useRef<HTMLButtonElement>(null);
  useEffect(() => { if (leaving) leaveRef.current?.focus(); }, [leaving]);

  function go(s: 'all' | 'seat') {
    setLeaving(null);
    setScope(s);
    setDraft(view?.files[s].body ?? '');
  }

  function choose(s: 'all' | 'seat') {
    if (s === scope) return;
    if (dirty) setLeaving(s);
    else go(s);
  }

  async function save() {
    setBusy('save');
    setNote('');
    try {
      const a = await housePost<Answer>('/instructions/save', { scope, body: draft });
      const lines = ((a.check as { lines?: CheckLine[] } | undefined)?.lines) ?? [];
      setCheckLines(lines);
      if (a.ok === false) setNote(`Not saved: ${a.error ?? 'refused'}`);
      else setNote(`Saved and rendered into every harness · the check passed · ${shippedLine(a.shipped as never)}`);
      const v = await load();
      if (v && a.ok !== false) setDraft(v.files[scope].body);
    } finally {
      setBusy('');
    }
  }

  async function runCheck() {
    setBusy('check');
    try {
      const a = await housePost<Answer & { lines?: CheckLine[] }>('/instructions/check', {});
      setCheckLines(a.lines ?? []);
      setNote(a.ok ? 'Every harness reads this seat’s render, and the render carries every law.' : 'The check found a fault — see the lines below.');
    } finally {
      setBusy('');
    }
  }

  return (
    <div className="house-room">
      {err ? <p className="house-error" role="alert">{err}</p> : null}
      {note ? <p className="house-note" role="status">{note}</p> : null}

      <section className="panel">
        <div className="panel-head">
          <div className="panel-title">What every agent loads on {view?.seat.host ?? 'this seat'}</div>
          <span className="house-tag">{view ? (view.seat.name ? `the seat answers as ${view.seat.name}` : 'the seat has no name in the roster') : 'reading…'}</span>
        </div>
        <div className="panel-body flush">
          {view?.surfacesError ? <p className="house-error">{view.surfacesError}</p> : null}
          <table className="data-table house-surfaces">
            <thead>
              <tr>
                <th>Harness</th>
                <th>File it reads</th>
                <th>Resolves to</th>
                <th>State</th>
              </tr>
            </thead>
            <tbody>
              {(view?.surfaces ?? []).map((s) => (
                <tr key={s.file}>
                  <td data-label="Harness">{s.harness}</td>
                  <td data-label="File it reads" className="mono">{s.file}</td>
                  <td data-label="Resolves to" className="mono muted">{s.target || '—'}</td>
                  <td data-label="State"><span className={`house-tag house-tag-${STATE_WORDS[s.state].tone}`}>{STATE_WORDS[s.state].word}</span></td>
                </tr>
              ))}
            </tbody>
          </table>
          <p className="muted house-pad">
            The render is the seat’s header, then the shared contract (the core), then your own instructions below.
          </p>
        </div>
      </section>

      <div className="gate-grid cols-2 house-cols">
        <section className="panel">
          <div className="panel-head">
            <div className="panel-title">Your own instructions</div>
            <div className="stream-tabs" role="group" aria-label="Which file">
              <button className="stream-tab" aria-pressed={scope === 'all'} onClick={() => choose('all')}>For every seat</button>
              <button className="stream-tab" aria-pressed={scope === 'seat'} onClick={() => choose('seat')}>
                For {view?.seat.host ?? 'this seat'} only
              </button>
            </div>
          </div>
          <div className="panel-body col">
            {leaving ? (
              <div className="house-confirm" role="group" aria-label="Unsaved edits" onKeyDown={(e) => { if (e.key === 'Escape') setLeaving(null); }}>
                <p className="house-confirm-question">
                  Your edits to this file are not saved. Leave them and open the file {leaving === 'all' ? 'for every seat' : `for ${view?.seat.host ?? 'this seat'} only`}?
                </p>
                <div className="row house-actions">
                  <button ref={leaveRef} className="btn house-danger" onClick={() => go(leaving)}>Leave without saving</button>
                  <button className="btn" onClick={() => setLeaving(null)}>Keep editing</button>
                </div>
              </div>
            ) : null}
            <p className="mono muted house-path">
              {file ? `${file.path}${file.exists ? '' : ' (not written yet)'}` : ''}
            </p>
            <label className="field">
              <span className="eyebrow">{scope === 'all' ? 'Every agent on every seat loads this' : 'Only the agents on this seat load this'}</span>
              <textarea
                className="prompt-editor house-editor"
                value={draft}
                spellCheck
                aria-describedby="house-instructions-hint"
                onChange={(e) => setDraft(e.target.value)}
              />
            </label>
            <p id="house-instructions-hint" className="house-hint">
              Plain sentences every agent should follow — for example: Answer in Swedish when I write in Swedish.
            </p>
            <div className="row house-actions">
              <button className="btn btn-primary" disabled={!dirty || !!busy} onClick={save}>
                {busy === 'save' ? 'Rendering…' : 'Save and render into every harness'}
              </button>
              <button className="btn" disabled={!dirty || !!busy} onClick={() => setDraft(file?.body ?? '')}>Undo my edits</button>
              <button className="btn" disabled={!!busy} onClick={runCheck}>
                {busy === 'check' ? 'Checking…' : 'Check every harness'}
              </button>
            </div>
            {checkLines.length ? (
              <ul className="house-checks">
                {checkLines.map((l, i) => (
                  <li key={i} className={l.ok ? 'house-ok' : 'house-bad'}>
                    <span className="mono">{l.ok ? 'pass' : 'FAIL'}</span> {l.line.replace(/ ✓$/, '')}
                  </li>
                ))}
              </ul>
            ) : null}
          </div>
        </section>

        <section className="panel">
          <div className="panel-head">
            <div className="panel-title">The render every harness reads</div>
          </div>
          <div className="panel-body col">
            <p className="mono muted house-path">{view?.renders.agents.path ?? ''}</p>
            <pre className="house-pre house-render">{view?.renders.agents.body ?? ''}</pre>
            <details>
              <summary className="muted">The shared contract (the core) — read-only, it changes by pull request</summary>
              <p className="mono muted house-path">{view?.core.path || 'the core path could not be read from the Claude render'}</p>
              <pre className="house-pre house-render">{view?.core.body ?? ''}</pre>
            </details>
            <details>
              <summary className="muted">Claude Code’s render (it imports the core)</summary>
              <pre className="house-pre house-render">{view?.renders.claude.body ?? ''}</pre>
            </details>
          </div>
        </section>
      </div>
    </div>
  );
}

export const tab: HouseTab = { id: 'instructions', label: 'Instructions', glyph: 'ᚨ', order: 20, Component: InstructionsRoom };
