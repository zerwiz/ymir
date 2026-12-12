import { useCallback, useEffect, useState } from 'react';
import { houseGet, housePost, shippedLine, type HouseTab } from './api';
import { InlineConfirm } from './Confirm';

interface PiPkg {
  source: string;
  name: string;
  path: string;
  scope: string;
  required: boolean;
}

interface Item {
  id: string;
  kind: 'pi-package' | 'skill-pack';
  source: string;
  what: string;
  upstream?: string;
  license?: string;
  installed: boolean;
  required: boolean;
}

interface CheckRow {
  label: string;
  verdict: string;
  ok: boolean;
}

interface PluginsView {
  pi: { answered: boolean; error: string | null; packages: PiPkg[]; required: string[]; missing: string[] };
  extensions: { tree: string; items: { name: string; file: string; dir: boolean; what: string }[]; check: { at: string; ok: boolean; rows: CheckRow[] } | null };
  packs: { name: string; url: string; commit: string; license: string; synced: string; skills: number | null }[];
  marketplace: Item[];
}

type Answer = { ok?: boolean; error?: string; [k: string]: unknown };

/** The Plugins room: what pi carries, what Ymir ships, what can be added. */
function PluginsRoom() {
  const [view, setView] = useState<PluginsView | null>(null);
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState('');
  const [note, setNote] = useState('');
  const [source, setSource] = useState('');
  const [rows, setRows] = useState<CheckRow[] | null>(null);

  const load = useCallback(async () => {
    try {
      const v = await houseGet<PluginsView>('/plugins');
      setView(v);
      if (v.extensions.check) setRows(v.extensions.check.rows);
      setErr('');
    } catch (e) {
      setErr(`The plugins did not load: ${(e as Error).message}`);
    }
  }, []);
  useEffect(() => { void load(); }, [load]);

  async function act(label: string, path: string, b: unknown, done: (a: Answer) => string) {
    setBusy(label);
    setNote('');
    try {
      const a = await housePost<Answer>(path, b);
      setNote(a.ok === false || a.error ? `${label} refused: ${a.error ?? 'no reason given'}` : done(a));
      const c = a.check as { rows?: CheckRow[] } | undefined;
      if (c?.rows) setRows(c.rows);
      await load();
    } finally {
      setBusy('');
    }
  }

  const install = (kind: Item['kind'], src: string, label: string) =>
    act(label, '/plugins/install', { kind, source: src }, (a) =>
      kind === 'skill-pack'
        ? `Installed the pack ${String(a.name)} · ${String(a.skills)} skills · ${shippedLine(a.shipped as never)}`
        : `Installed ${src} through pi · the one-home check ${(a.check as { ok?: boolean })?.ok ? 'passed' : 'found faults — see below'}`);

  const remove = (src: string, label: string) =>
    act(label, '/plugins/remove', { kind: 'pi-package', source: src }, () => `Removed ${src} from pi. New sessions no longer load it.`);

  const failed = rows?.filter((r) => !r.ok) ?? [];

  return (
    <div className="house-room">
      {err ? <p className="house-error" role="alert">{err}</p> : null}
      {note ? <p className="house-note" role="status">{note}</p> : null}

      <section className="panel">
        <div className="panel-head">
          <div className="panel-title">Marketplace</div>
          <span className="muted">public items, installed by pi’s own road or the vendor road</span>
        </div>
        <div className="panel-body house-cards">
          {(view?.marketplace ?? []).map((i) => (
            <article key={i.id} className="house-card">
              <header className="row">
                <span className="mono grow">{i.id}</span>
                <span className="house-tag">{i.kind === 'pi-package' ? 'pi package' : 'skill pack'}</span>
              </header>
              <p>{i.what}</p>
              <p className="mono muted house-path">{i.source}{i.license ? ` · ${i.license}` : ''}</p>
              <div className="row house-actions">
                {i.installed ? (
                  <span className={`house-tag ${i.required ? 'house-tag-home' : 'house-tag-ok'}`}>
                    {i.required ? 'installed · required by Ymir' : 'installed'}
                  </span>
                ) : (
                  <button className="btn btn-primary" disabled={!!busy} onClick={() => install(i.kind, i.source, `Install ${i.id}`)}>
                    {busy === `Install ${i.id}` ? 'Installing…' : `Install ${i.id}`}
                  </button>
                )}
                {i.upstream ? (
                  <a className="btn" href={i.upstream} target="_blank" rel="noreferrer noopener">Open {i.id}’s upstream</a>
                ) : null}
              </div>
            </article>
          ))}
          {view && view.marketplace.length === 0 ? <p className="muted">The marketplace list (registry/marketplace.yaml) could not be read.</p> : null}
        </div>
      </section>

      <div className="gate-grid cols-2 house-cols">
        <section className="panel">
          <div className="panel-head">
            <div className="panel-title">pi packages on this seat</div>
          </div>
          <div className="panel-body col">
            {view && !view.pi.answered ? <p className="house-error">pi did not answer: {view.pi.error}</p> : null}
            {view?.pi.missing.length ? (
              <p className="house-error">Required by Ymir and not installed: {view.pi.missing.join(', ')}</p>
            ) : null}
            <ul className="house-list-plain">
              {(view?.pi.packages ?? []).map((p) => (
                <li key={p.source} className="row">
                  <span className="mono grow truncate" title={p.path}>{p.source}</span>
                  {p.required ? (
                    <span className="house-tag house-tag-home">required by Ymir</span>
                  ) : (
                    <InlineConfirm
                      danger
                      disabled={!!busy}
                      label={`Remove ${p.name}`}
                      question={`pi stops loading ${p.name} in new sessions. Sessions open now keep it until they end.`}
                      confirm={`Remove ${p.name} from pi`}
                      busyLabel="Removing…"
                      onConfirm={() => remove(p.source, `Remove ${p.name}`)}
                    />
                  )}
                </li>
              ))}
              {view && view.pi.answered && view.pi.packages.length === 0 ? <li className="muted">pi carries no packages.</li> : null}
            </ul>
            <label className="field">
              <span className="eyebrow">Install any pi package — npm:&lt;name&gt;, git:&lt;repo&gt; or a GitHub URL</span>
              <input value={source} placeholder="npm:some-pi-package" aria-describedby="house-plugin-source-hint" onChange={(e) => setSource(e.target.value)} />
            </label>
            <p id="house-plugin-source-hint" className="house-hint">
              The forms pi takes: npm:&lt;name&gt;, npm:&lt;name&gt;@&lt;version&gt;, git:&lt;repo&gt; or https://github.com/&lt;owner&gt;/&lt;repo&gt;.
            </p>
            <div className="row house-actions">
              <button
                className="btn btn-primary"
                disabled={!!busy || !source.trim()}
                onClick={() => install('pi-package', source.trim(), 'Install the package')}
              >
                {busy === 'Install the package' ? 'Installing…' : 'Install the package through pi'}
              </button>
            </div>
          </div>
        </section>

        <section className="panel">
          <div className="panel-head">
            <div className="panel-title">Ymir’s own extensions</div>
            <span className="house-tag">ship with Ymir · read-only</span>
          </div>
          <div className="panel-body col">
            <p className="mono muted house-path">{view?.extensions.tree ?? ''}</p>
            <ul className="house-list-plain">
              {(view?.extensions.items ?? []).map((x) => (
                <li key={x.file}>
                  <span className="mono">{x.name}</span>
                  {x.what ? <span className="muted"> — {x.what}</span> : null}
                </li>
              ))}
            </ul>
            <div className="row house-actions">
              <button className="btn" disabled={!!busy} onClick={() => act('Check the one home', '/plugins/check', {}, (a) => (a.ok ? 'pi loads every extension once, from one home.' : 'The one-home check found faults — see below.'))}>
                {busy === 'Check the one home' ? 'Checking (about a minute)…' : 'Check that pi loads them once'}
              </button>
            </div>
            {rows ? (
              <ul className="house-checks">
                {(failed.length ? failed : rows).slice(0, 30).map((r, i) => (
                  <li key={i} className={r.ok ? 'house-ok' : 'house-bad'}>
                    <span className="mono">{r.ok ? 'pass' : 'FAIL'}</span> {r.label} — {r.verdict.replace(/^(PASS|FAIL)\s*/, '')}
                  </li>
                ))}
                {failed.length ? <li className="muted">{rows.length - failed.length} other checks passed.</li> : null}
              </ul>
            ) : (
              <p className="muted">Not checked yet on this gate.</p>
            )}
          </div>
        </section>
      </div>

      <section className="panel">
        <div className="panel-head">
          <div className="panel-title">Skill packs</div>
          <span className="muted">synced with their upstream; retire one in the Skills room</span>
        </div>
        <div className="panel-body">
          <ul className="house-list-plain">
            {(view?.packs ?? []).map((p) => (
              <li key={p.name} className="row">
                <span className="mono grow">{p.name}</span>
                <span className="mono muted">{p.commit || 'not synced'} · {p.skills ?? 'not counted'} skills · {p.license || 'licence not recorded'}</span>
              </li>
            ))}
            {view && view.packs.length === 0 ? <li className="muted">No skill pack is installed.</li> : null}
          </ul>
        </div>
      </section>
    </div>
  );
}

export const tab: HouseTab = { id: 'plugins', label: 'Plugins', glyph: 'ᛈ', order: 30, Component: PluginsRoom };
