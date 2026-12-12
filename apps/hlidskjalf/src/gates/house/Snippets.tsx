import { useCallback, useEffect, useMemo, useState } from 'react';
import { houseGet, housePost, shippedLine, type HouseTab } from './api';
import { InlineConfirm } from './Confirm';

interface Snippet {
  id: string;
  place: string;
  title: string;
  tags: string[];
  author: string;
  updated: string;
  retired: boolean;
  body: string;
}

interface SnippetsView {
  places: string[];
  snippets: Snippet[];
}

type Answer = { ok?: boolean; error?: string; id?: string; [k: string]: unknown };

const EMPTY = { id: '', place: 'mine', title: '', tags: '', body: '' };

function placeWord(p: string) {
  return p === 'mine' ? 'Mine only' : p;
}

/** The Snippets room: saved prompts, shared with the team of a Gimlé place. */
function SnippetsRoom() {
  const [view, setView] = useState<SnippetsView | null>(null);
  const [err, setErr] = useState('');
  const [place, setPlace] = useState('all');
  const [showRetired, setShowRetired] = useState(false);
  const [q, setQ] = useState('');
  const [draft, setDraft] = useState(EMPTY);
  const [busy, setBusy] = useState('');
  const [note, setNote] = useState('');

  const load = useCallback(async () => {
    try {
      setView(await houseGet<SnippetsView>('/snippets'));
      setErr('');
    } catch (e) {
      setErr(`The snippets did not load: ${(e as Error).message}`);
    }
  }, []);
  useEffect(() => { void load(); }, [load]);

  const shown = useMemo(() => {
    const words = q.toLowerCase().split(/\s+/).filter(Boolean);
    return (view?.snippets ?? []).filter((s) =>
      (showRetired ? s.retired : !s.retired) &&
      (place === 'all' || s.place === place) &&
      words.every((w) => `${s.title} ${s.body} ${s.tags.join(' ')}`.toLowerCase().includes(w)));
  }, [view, place, q, showRetired]);

  const counts = useMemo(() => {
    const c: Record<string, number> = {};
    for (const s of view?.snippets ?? []) if (!s.retired) c[s.place] = (c[s.place] ?? 0) + 1;
    return c;
  }, [view]);

  async function act(label: string, path: string, b: unknown, done: (a: Answer) => string) {
    setBusy(label);
    setNote('');
    try {
      const a = await housePost<Answer>(path, b);
      setNote(a.ok === false || a.error ? `${label} refused: ${a.error ?? 'no reason given'}` : done(a));
      await load();
      return a;
    } finally {
      setBusy('');
    }
  }

  async function copy(s: Snippet) {
    try {
      await navigator.clipboard.writeText(s.body);
      setNote(`Copied “${s.title}” — paste it into any chat.`);
    } catch {
      setNote('The browser refused the clipboard; select the text and copy it by hand.');
    }
  }

  const editing = Boolean(draft.id);

  return (
    <div className="house-room">
      {err ? <p className="house-error" role="alert">{err}</p> : null}
      {note ? <p className="house-note" role="status">{note}</p> : null}

      <div className="forge-layout">
        <section className="panel">
          <div className="panel-head">
            <div className="panel-title">{editing ? 'Edit the snippet' : 'Save a snippet'}</div>
          </div>
          <div className="panel-body col">
            <fieldset className="house-radios" disabled={editing}>
              <legend className="eyebrow">Shared with{editing ? ' — an edit keeps its place' : ''}</legend>
              {!view ? <p className="muted">Reading the places…</p> : null}
              {(view?.places ?? []).map((p) => (
                <label key={p} className="house-radio">
                  <input type="radio" name="house-snippet-place" value={p} checked={draft.place === p} onChange={() => setDraft({ ...draft, place: p })} />
                  <span>{placeWord(p)}</span>
                </label>
              ))}
            </fieldset>
            <label className="field">
              <span className="eyebrow">Title</span>
              <input value={draft.title} placeholder="Review a pull request" onChange={(e) => setDraft({ ...draft, title: e.target.value })} />
            </label>
            <label className="field">
              <span className="eyebrow">Tags, separated by commas</span>
              <input value={draft.tags} placeholder="review, pr" onChange={(e) => setDraft({ ...draft, tags: e.target.value })} />
            </label>
            <label className="field">
              <span className="eyebrow">The prompt</span>
              <textarea className="prompt-editor house-editor" value={draft.body} onChange={(e) => setDraft({ ...draft, body: e.target.value })} />
            </label>
            <div className="row house-actions">
              <button
                className="btn btn-primary"
                disabled={!!busy || !draft.title.trim() || !draft.body.trim()}
                onClick={() => act('Save the snippet', '/snippets/save', { id: draft.id || undefined, place: draft.place, title: draft.title, tags: draft.tags, body: draft.body }, (a) => {
                  setDraft(EMPTY);
                  return `Saved ${String(a.id)} · ${shippedLine(a.shipped as never)}`;
                })}
              >
                {busy === 'Save the snippet' ? 'Saving…' : editing ? 'Save my edits' : `Save the snippet for ${placeWord(draft.place)}`}
              </button>
              {editing || draft.title || draft.body ? <button className="btn" onClick={() => setDraft(EMPTY)}>Clear the form</button> : null}
            </div>
          </div>
        </section>

        <section className="panel">
          <div className="panel-head">
            <div className="panel-title">{showRetired ? 'Retired snippets' : 'Snippets'}</div>
            <button className="btn" aria-pressed={showRetired} onClick={() => setShowRetired((v) => !v)}>
              {showRetired ? 'Show the snippets in use' : 'Show the retired ones'}
            </button>
          </div>
          <div className="panel-body col">
            <input className="house-search" value={q} placeholder="Find a snippet by word" aria-label="Find a snippet" onChange={(e) => setQ(e.target.value)} />
            <div className="chips" role="group" aria-label="Place">
              {!view ? (
                <span className="chip" aria-live="polite">all places · reading…</span>
              ) : (
                ['all', ...view.places].map((p) => (
                  <button key={p} className="chip" aria-pressed={place === p} onClick={() => setPlace(p)}>
                    {p === 'all' ? 'all places' : placeWord(p)} {p === 'all' ? '' : counts[p] ?? 0}
                  </button>
                ))
              )}
            </div>
            <ul className="house-list-plain">
              {shown.map((s) => (
                <li key={s.id} className="house-card">
                  <header className="row">
                    <span className="grow">{s.title}</span>
                    <span className="house-tag">{placeWord(s.place)}</span>
                  </header>
                  <pre className="house-pre">{s.body}</pre>
                  <p className="mono muted house-small">
                    {s.tags.length ? `${s.tags.join(' · ')} · ` : ''}by {s.author || 'not recorded'} · {s.updated ? new Date(s.updated).toLocaleString() : 'date not recorded'}
                  </p>
                  <div className="row house-actions">
                    {s.retired ? (
                      <button className="btn" disabled={!!busy} onClick={() => act('Restore the snippet', '/snippets/restore', { id: s.id }, () => `Restored “${s.title}”.`)}>
                        Restore “{s.title}”
                      </button>
                    ) : (
                      <>
                        <button className="btn btn-primary" onClick={() => copy(s)}>Copy “{s.title}”</button>
                        <button className="btn" onClick={() => setDraft({ id: s.id, place: s.place, title: s.title, tags: s.tags.join(', '), body: s.body })}>
                          Edit “{s.title}”
                        </button>
                        <InlineConfirm
                          danger
                          disabled={!!busy}
                          label={`Retire “${s.title}”`}
                          question={`“${s.title}” leaves the list. It stays in the home, and Restore brings it back.`}
                          confirm={`Retire “${s.title}”`}
                          busyLabel="Retiring…"
                          onConfirm={() => act('Retire the snippet', '/snippets/retire', { id: s.id }, () => `Retired “${s.title}”.`)}
                        />
                      </>
                    )}
                  </div>
                </li>
              ))}
              {view && shown.length === 0 ? <li className="muted">{showRetired ? 'No snippet is retired.' : 'No snippet here yet — save one on the left.'}</li> : null}
            </ul>
          </div>
        </section>
      </div>
    </div>
  );
}

export const tab: HouseTab = { id: 'snippets', label: 'Snippets', glyph: 'ᛋ', order: 60, Component: SnippetsRoom };
