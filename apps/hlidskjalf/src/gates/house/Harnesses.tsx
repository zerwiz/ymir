import { useCallback, useEffect, useState } from 'react';
import { houseGet, housePost, type HouseTab } from './api';
import { InlineConfirm } from './Confirm';

interface Row {
  name: string;
  label: string;
  road: 'mise' | 'npm' | 'self' | 'absent';
  path: string;
  version: string;
  newest: string;
  update: string;
}

interface Seat {
  seat: string;
  self: boolean;
  answer: { harnesses?: Row[]; error?: string };
}

interface HarnessesView {
  reading: boolean;
  at: string | null;
  error: string | null;
  seats: Seat[];
  updates: Record<string, { at: string; ok: boolean; said: string[] }>;
}

type Answer = { ok?: boolean; error?: string; said?: string[] };

const ROAD_WORDS: Record<Row['road'], string> = {
  mise: 'mise',
  npm: 'npm',
  self: 'its own updater',
  absent: 'not installed',
};

/** Behind only when both versions are known; unknown is said, never guessed. */
function standing(r: Row): { word: string; tone: string } {
  if (r.road === 'absent') return { word: 'not installed', tone: 'unset' };
  if (!r.version) return { word: 'version not known', tone: 'unset' };
  if (!r.newest) return { word: 'newest not known', tone: 'unset' };
  return r.version === r.newest ? { word: 'up to date', tone: 'ok' } : { word: `${r.newest} is out`, tone: 'warn' };
}

/** The Harnesses room: every harness CLI on every seat, and its update. */
function HarnessesRoom() {
  const [view, setView] = useState<HarnessesView | null>(null);
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState('');
  const [note, setNote] = useState('');

  const load = useCallback(async () => {
    try {
      const v = await houseGet<HarnessesView>('/harnesses');
      setView(v);
      setErr('');
      return v;
    } catch (e) {
      setErr(`The harnesses did not load: ${(e as Error).message}`);
      return null;
    }
  }, []);

  useEffect(() => {
    let live = true;
    const tick = async () => {
      const v = await load();
      if (live && v && (v.reading || !v.at)) window.setTimeout(tick, 4000);
    };
    void tick();
    return () => { live = false; };
  }, [load]);

  async function update(seat: string, r: Row) {
    const key = `${seat}/${r.name}`;
    setBusy(key);
    setNote('');
    try {
      const a = await housePost<Answer>('/harnesses/update', { harness: r.name, seat });
      setNote(a.ok === false
        ? `The update of ${r.label} on ${seat} failed: ${a.error ?? 'no reason given'}. The version it had is still there.`
        : `Updated ${r.label} on ${seat}: ${(a.said ?? []).slice(-1)[0] ?? 'done'}.`);
      await load();
    } finally {
      setBusy('');
    }
  }

  async function refresh() {
    setBusy('refresh');
    try {
      await housePost('/harnesses/refresh', {});
      await load();
    } finally {
      setBusy('');
    }
  }

  return (
    <div className="house-room">
      {err ? <p className="house-error" role="alert">{err}</p> : null}
      {note ? <p className="house-note" role="status">{note}</p> : null}
      <div className="house-bar">
        <span className="muted">
          {view?.at ? `read ${new Date(view.at).toLocaleTimeString()}` : 'reading every seat over the fleet’s road…'}
          {view?.error ? ` · ${view.error}` : ''}
        </span>
        <span className="grow" />
        <button className="btn" disabled={!!busy || view?.reading} onClick={refresh}>
          {busy === 'refresh' || view?.reading ? 'Reading…' : 'Read every seat again'}
        </button>
      </div>

      {(view?.seats ?? []).map((s) => (
        <section key={s.seat} className="panel">
          <div className="panel-head">
            <div className="panel-title">{s.seat}{s.self ? ' (this seat)' : ''}</div>
            <span className={`house-tag house-tag-${s.answer.error ? 'bad' : 'ok'}`}>{s.answer.error ? 'did not answer' : 'answered'}</span>
          </div>
          <div className="panel-body flush">
            {s.answer.error ? (
              <p className="house-pad">{s.answer.error}</p>
            ) : (
              <table className="data-table house-surfaces">
                <thead>
                  <tr>
                    <th>Harness</th>
                    <th>Road</th>
                    <th>Version</th>
                    <th>Newest</th>
                    <th>Standing</th>
                    <th>Action</th>
                  </tr>
                </thead>
                <tbody>
                  {(s.answer.harnesses ?? []).map((r) => {
                    const st = standing(r);
                    const key = `${s.seat}/${r.name}`;
                    const last = view?.updates[key];
                    return (
                      <tr key={r.name}>
                        <td data-label="Harness">{r.label}</td>
                        <td data-label="Road" className="mono muted">{ROAD_WORDS[r.road]}</td>
                        <td data-label="Version" className="mono">{r.version || <span className="muted">not known</span>}</td>
                        <td data-label="Newest" className="mono">{r.newest || <span className="muted">not known</span>}</td>
                        <td data-label="Standing">
                          <span className={`house-tag house-tag-${st.tone}`}>{st.word}</span>
                          {last ? <div className={`house-small ${last.ok ? 'muted' : ''}`}>{last.ok ? 'last update ran' : 'last update failed'}: {last.said.slice(-1)[0]}</div> : null}
                        </td>
                        <td data-label="Action">
                          {r.road !== 'absent' && r.update ? (
                            <InlineConfirm
                              disabled={!!busy && busy !== key}
                              label={`Update ${r.label} on ${s.seat}`}
                              question={<>On {s.seat} this runs <code className="mono">{r.update}</code> ({ROAD_WORDS[r.road]}). The new version is read back when it is done.</>}
                              confirm={`Update ${r.label} on ${s.seat}`}
                              keep="Keep the current version"
                              busyLabel={`Updating ${r.label} on ${s.seat}…`}
                              onConfirm={() => update(s.seat, r)}
                            />
                          ) : (
                            <span className="muted">—</span>
                          )}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            )}
          </div>
        </section>
      ))}
      {view && view.at && view.seats.length === 0 ? <p className="muted">No seat answered.</p> : null}
    </div>
  );
}

export const tab: HouseTab = { id: 'harnesses', label: 'Harnesses', glyph: 'ᚺ', order: 50, Component: HarnessesRoom };
