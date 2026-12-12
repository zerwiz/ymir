import { useCallback, useEffect, useMemo, useState } from 'react';
import { houseGet, housePost, shippedLine, type HouseTab } from './api';
import { InlineConfirm } from './Confirm';

interface Skill {
  name: string;
  shelf: string;
  pack: string;
  path: string;
  description: string;
  owner: 'ships' | 'home' | 'machine' | 'readonly';
  editable: boolean;
  present: boolean;
}

interface SkillsView {
  index: { path: string; generated: string; total: number; check: { at: string; ok: boolean; said: string } | null };
  shelves: { id: string; root: string; count: number; present: boolean }[];
  skills: Skill[];
  retired: string[];
}

interface OneSkill {
  shelf: string;
  path: string;
  file: string;
  real: string;
  link: boolean;
  owner: Skill['owner'];
  editable: boolean;
  why: string;
  body: string;
  files: string[];
  vendor: string[];
  error?: string;
}

type Answer = { ok?: boolean; error?: string; [k: string]: unknown };

const OWNER_WORDS: Record<Skill['owner'], string> = {
  ships: 'ships with Ymir · read-only here',
  home: 'your home · saved and shipped',
  machine: 'this machine only',
  readonly: 'another user’s · read-only',
};

/** The Skills room: every skill on every shelf, from the one index. */
function SkillsRoom() {
  const [view, setView] = useState<SkillsView | null>(null);
  const [err, setErr] = useState('');
  const [q, setQ] = useState('');
  const [shelf, setShelf] = useState('all');
  const [sel, setSel] = useState<{ shelf: string; path: string } | null>(null);
  const [one, setOne] = useState<OneSkill | null>(null);
  const [draft, setDraft] = useState('');
  const [busy, setBusy] = useState('');
  const [note, setNote] = useState('');
  const [installing, setInstalling] = useState(false);
  const [packUrl, setPackUrl] = useState('');
  const [newName, setNewName] = useState('');
  const [newDesc, setNewDesc] = useState('');

  const load = useCallback(async () => {
    try {
      setView(await houseGet<SkillsView>('/skills'));
      setErr('');
    } catch (e) {
      setErr(`The skills did not load: ${(e as Error).message}`);
    }
  }, []);
  useEffect(() => { void load(); }, [load]);

  useEffect(() => {
    if (!sel) { setOne(null); return; }
    let live = true;
    void houseGet<OneSkill>(`/skills/one?shelf=${encodeURIComponent(sel.shelf)}&path=${encodeURIComponent(sel.path)}`)
      .then((o) => { if (live) { setOne(o); setDraft(o.body ?? ''); } })
      .catch((e) => { if (live) setOne({ error: (e as Error).message } as OneSkill); });
    return () => { live = false; };
  }, [sel]);

  const shown = useMemo(() => {
    const words = q.toLowerCase().split(/\s+/).filter(Boolean);
    return (view?.skills ?? []).filter((s) =>
      (shelf === 'all' || s.shelf === shelf) &&
      words.every((w) => `${s.name} ${s.description} ${s.pack}`.toLowerCase().includes(w)));
  }, [view, q, shelf]);

  async function act(label: string, path: string, body: unknown, after?: (a: Answer) => void) {
    setBusy(label);
    setNote('');
    try {
      const a = await housePost<Answer>(path, body);
      if (a.ok === false || a.error) setNote(`${label} refused: ${a.error ?? 'no reason given'}`);
      else after?.(a);
      await load();
    } catch (e) {
      setNote(`${label} failed: ${(e as Error).message}`);
    } finally {
      setBusy('');
    }
  }

  const dirty = one && !one.error && draft !== one.body;
  const check = view?.index.check;

  return (
    <div className="house-room">
      <div className="house-bar">
        <span className="mono muted" title={view?.index.path}>
          {view ? `${view.index.total} skills · index written ${view.index.generated || 'never'}` : 'reading the index…'}
          {check ? ` · last check ${check.ok ? 'fresh' : 'STALE'} (${new Date(check.at).toLocaleTimeString()})` : ''}
        </span>
        <span className="grow" />
        <button className="btn" disabled={!!busy} onClick={() => act('Check the index', '/skills/check', {}, (a) => setNote(String(a.said ?? '')))}>
          {busy === 'Check the index' ? 'Checking…' : 'Check the index'}
        </button>
        <button className="btn" disabled={!!busy} onClick={() => act('Rewrite the index', '/skills/reindex', {}, () => setNote('The index is written again.'))}>
          {busy === 'Rewrite the index' ? 'Writing…' : 'Rewrite the index'}
        </button>
        <button className="btn btn-primary" onClick={() => setInstalling((v) => !v)} aria-pressed={installing}>
          Install a skill
        </button>
      </div>
      {err ? <p className="house-error" role="alert">{err}</p> : null}
      {note ? <p className="house-note" role="status">{note}</p> : null}

      {installing ? (
        <section className="panel house-install">
          <div className="panel-head"><div className="panel-title">Install</div></div>
          <div className="panel-body col">
            <div className="form-grid">
              <label className="field">
                <span className="eyebrow">A skill pack, from its git URL (kept current by its sync)</span>
                <input value={packUrl} placeholder="https://github.com/owner/repo" onChange={(e) => setPackUrl(e.target.value)} />
              </label>
              <div className="row house-actions">
                <button
                  className="btn btn-primary"
                  disabled={!!busy || !packUrl.trim()}
                  onClick={() => act('Install the pack', '/skills/install', { url: packUrl.trim() }, (a) => {
                    setNote(`Installed ${String(a.name)} @ ${String(a.commit).slice(0, 12)} · ${String(a.skills)} skills · ${shippedLine(a.shipped as never)}`);
                    setPackUrl('');
                  })}
                >
                  {busy === 'Install the pack' ? 'Syncing…' : 'Install the pack'}
                </button>
              </div>
            </div>
            <div className="form-grid">
              <label className="field">
                <span className="eyebrow">Or write a new skill on your home shelf — its name</span>
                <input value={newName} placeholder="my-craft" onChange={(e) => setNewName(e.target.value)} />
              </label>
              <label className="field">
                <span className="eyebrow">What it does and when to use it (the finder reads this)</span>
                <input value={newDesc} placeholder="Use when …" onChange={(e) => setNewDesc(e.target.value)} />
              </label>
            </div>
            <div className="row house-actions">
              <button
                className="btn btn-primary"
                disabled={!!busy || !newName.trim() || !newDesc.trim()}
                onClick={() => act('Create the skill', '/skills/install', { name: newName.trim(), description: newDesc.trim() }, (a) => {
                  setNote(`Created ${String(a.name)} on the home shelf · ${shippedLine(a.shipped as never)}`);
                  setSel({ shelf: 'home', path: String(a.path) });
                  setNewName('');
                  setNewDesc('');
                })}
              >
                {busy === 'Create the skill' ? 'Creating…' : 'Create the skill'}
              </button>
            </div>
          </div>
        </section>
      ) : null}

      <div className="forge-layout">
        <section className="panel">
          <div className="panel-head">
            <div className="panel-title">Shelves</div>
          </div>
          <div className="panel-body col">
            <input className="house-search" value={q} placeholder="Find a skill by word" onChange={(e) => setQ(e.target.value)} aria-label="Find a skill" />
            <div className="chips" role="group" aria-label="Shelf">
              {!view ? (
                <span className="chip" aria-live="polite">all · reading…</span>
              ) : (
                [{ id: 'all', count: view.skills.length, present: true }, ...view.shelves].map((s) => (
                  <button
                    key={s.id}
                    className="chip"
                    aria-pressed={shelf === s.id}
                    title={s.present ? undefined : 'this shelf does not exist on this machine'}
                    onClick={() => setShelf(s.id)}
                  >
                    {s.id} {s.present ? s.count : 'not set'}
                  </button>
                ))
              )}
            </div>
          </div>
          {/* A plain list of buttons, the chosen one marked aria-current: each is one tab stop, Enter opens it. */}
          <ul className="forge-list house-list house-skill-list" aria-label="Skills">
            {shown.map((s) => {
              const chosen = sel?.shelf === s.shelf && sel?.path === s.path;
              return (
                <li key={`${s.shelf}:${s.path}`}>
                  <button
                    className="forge-item forge-item-skill"
                    aria-current={chosen ? 'true' : undefined}
                    onClick={() => setSel({ shelf: s.shelf, path: s.path })}
                  >
                    <span className="forge-item-head">
                      <span className="mono grow truncate">{s.name}</span>
                      <span className={`house-tag house-tag-${s.owner}`}>{s.shelf}</span>
                    </span>
                    <span className="forge-item-desc truncate">{s.description}</span>
                  </button>
                </li>
              );
            })}
            {!view ? <li className="empty">Reading the index…</li> : null}
            {view && shown.length === 0 ? <li className="empty">No skill matches.</li> : null}
          </ul>
          {view?.retired?.length ? (
            <details className="panel-body house-retired">
              <summary>{view.retired.length} retired from the home shelf</summary>
              <ul>
                {view.retired.map((f) => (
                  <li key={f} className="row">
                    <span className="mono grow truncate">{f}</span>
                    <button
                      className="btn"
                      disabled={!!busy}
                      onClick={() => act('Restore the skill', '/skills/restore', { folder: f }, (a) => setNote(`Restored ${String(a.restored)} · ${shippedLine(a.shipped as never)}`))}
                    >
                      Restore {f.split('/').pop()}
                    </button>
                  </li>
                ))}
              </ul>
            </details>
          ) : null}
        </section>

        <section className="panel">
          {!one ? (
            <div className="panel-body"><div className="empty">Choose a skill to read it.</div></div>
          ) : one.error ? (
            <div className="panel-body"><p className="house-error">{one.error}</p></div>
          ) : (
            <>
              <div className="panel-head">
                <div className="panel-title mono">{one.path}</div>
                <span className={`house-tag house-tag-${one.owner}`}>{OWNER_WORDS[one.owner]}</span>
              </div>
              <div className="panel-body col">
                <p className="mono muted house-path" title={one.real}>
                  {one.real}{one.link ? ' (reached through a link)' : ''}
                </p>
                {one.why ? <p className="muted">{one.why}</p> : null}
                {one.vendor.length ? <pre className="house-pre">{one.vendor.join('\n')}</pre> : null}
                <label className="field">
                  <span className="eyebrow">SKILL.md</span>
                  <textarea
                    className="prompt-editor house-editor"
                    value={draft}
                    readOnly={!one.editable}
                    spellCheck={false}
                    onChange={(e) => setDraft(e.target.value)}
                  />
                </label>
                <div className="row house-actions">
                  {one.editable ? (
                    <button
                      className="btn btn-primary"
                      disabled={!dirty || !!busy}
                      onClick={() => act('Save the skill', '/skills/save', { shelf: one.shelf, path: one.path, body: draft }, (a) => {
                        const w = (a.warnings as string[] | undefined) ?? [];
                        setNote(`Saved · ${shippedLine(a.shipped as never)}${w.length ? ` · warning: ${w.join('; ')}` : ''}`);
                        setOne({ ...one, body: draft });
                      })}
                    >
                      {busy === 'Save the skill' ? 'Saving…' : 'Save the skill'}
                    </button>
                  ) : null}
                  {one.editable ? (
                    <button className="btn" disabled={!dirty} onClick={() => setDraft(one.body)}>Undo my edits</button>
                  ) : null}
                  {one.editable ? (
                    <InlineConfirm
                      danger
                      disabled={!!busy}
                      label={one.shelf === 'home' ? 'Retire this skill' : 'Move off this shelf'}
                      question={one.shelf === 'home'
                        ? `${one.path} leaves the index and every search. Its files stay in your home, and Restore brings it back.`
                        : `${one.path} is moved aside on this machine and kept, not deleted.`}
                      confirm={one.shelf === 'home' ? `Retire ${one.path.replace(/\/SKILL\.md$/, '')}` : `Move ${one.path.replace(/\/SKILL\.md$/, '')} aside`}
                      busyLabel={one.shelf === 'home' ? 'Retiring…' : 'Moving…'}
                      onConfirm={() => act('Remove the skill', '/skills/remove', { shelf: one.shelf, path: one.path }, (a) => {
                        setNote(a.retired
                          ? `Retired ${String(a.retired)} · the files stay · ${shippedLine(a.shipped as never)}`
                          : `Moved aside · kept at ${String(a.kept)} · ${shippedLine(a.shipped as never)}`);
                        setSel(null);
                      })}
                    />
                  ) : null}
                </div>
                <details>
                  <summary className="muted">{one.files.length} file{one.files.length === 1 ? '' : 's'} in this skill</summary>
                  <pre className="house-pre">{one.files.join('\n')}</pre>
                </details>
              </div>
            </>
          )}
        </section>
      </div>
    </div>
  );
}

export const tab: HouseTab = { id: 'skills', label: 'Skills', glyph: 'ᛊ', order: 10, Component: SkillsRoom };
