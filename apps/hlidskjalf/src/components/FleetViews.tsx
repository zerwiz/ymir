import { Fragment, useEffect, useState, type ReactNode } from 'react';
import {
  gateApi,
  type FleetView,
  type LoopJob,
  type LoopsView,
  type SeatGauge,
  type SeatRow,
  type WorkerRow,
  type WorkersView,
} from '../services/api';
import { restingInterval } from '../services/rest';

/*
 * The three views Landviði's apps read (plan 395 items 17-19, plan 406 §10.4), drawn small in the hall so the
 * hall and Landviði show the same truth. Each panel is a thin view over one gate route; the shapes are written
 * in docs/features/the-fleet-views.md. A value the house could not read is drawn as "unmeasured", never 0.
 * Read-only: no button here acts on a pane, a loop or a seat.
 */

const UN = 'unmeasured';

/** Poll one route; keep the last good answer, and say the error instead of an empty board. */
function useView<T>(read: () => Promise<T>, everyMs: number): { data: T | null; error: string; at: number } {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState('');
  const [at, setAt] = useState(0);
  useEffect(() => {
    let live = true;
    const go = () => {
      read()
        .then((v) => {
          if (!live) return;
          const e = (v as { error?: string } | null)?.error;
          if (e) setError(e);
          else {
            setData(v);
            setError('');
            setAt(Date.now());
          }
        })
        .catch((e: unknown) => live && setError(String(e).slice(0, 160)));
    };
    go();
    const stop = restingInterval(go, everyMs);
    return () => {
      live = false;
      stop();
    };
    // the reader is a module-level call; it never changes between renders
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [everyMs]);
  return { data, error, at };
}

/** live (read this poll) · cached (the last good answer, the reader did not answer now) · down (never answered). */
function Freshness({ at, error }: { at: number; error: string }) {
  if (!at) return error ? <span><Mark mark="✕" tone="var(--ymir-danger)" /> down — {error}</span> : <span>reading…</span>;
  const age = Math.round((Date.now() - at) / 1000);
  if (error) return <span style={{ color: 'var(--ymir-warn)' }}>cached · read {age} s ago · now: {error}</span>;
  return <span>live · read {age < 2 ? 'now' : `${age} s ago`}</span>;
}

function Panel({ glyph, title, note, children }: { glyph: string; title: string; note: ReactNode; children: ReactNode }) {
  return (
    <section className="panel">
      <div className="panel-head">
        <div className="panel-title">
          <span className="glyph" aria-hidden="true">{glyph}</span>
          {title}
        </div>
        <span className="mono muted" style={{ fontSize: 10 }}>{note}</span>
      </div>
      <div className="panel-body flush" style={{ overflowX: 'auto' }}>{children}</div>
    </section>
  );
}

/** The mark wears the tone (a graphic: 3:1 is its bar); the word beside it stays in bone, so it meets AA. */
function Mark({ mark, tone }: { mark: string; tone: string }) {
  return <span style={{ color: tone }} aria-hidden="true">{mark}</span>;
}

function Unread({ why }: { why?: string | null }) {
  return <span className="muted" style={{ whiteSpace: 'nowrap' }} title={why ?? ''}>{UN}</span>;
}

/** A state word with its mark and tone: never colour alone (the surface rule). */
const TONE: Record<string, [string, string]> = {
  working: ['ᛉ', 'var(--ymir-ok)'],
  idle: ['·', 'var(--ymir-info)'],
  blocked: ['✕', 'var(--ymir-warn)'],
  done: ['✓', 'var(--ymir-info)'],
  failed: ['✕', 'var(--ymir-danger)'],
  gone: ['—', 'var(--ymir-info)'],
  shell: ['—', 'var(--ymir-info)'],
};
function StateWord({ word }: { word: string | null }) {
  if (!word) return <span className="muted">—</span>;
  const [mark, tone] = TONE[word] ?? ['·', 'var(--ymir-info)'];
  return (
    <span style={{ whiteSpace: 'nowrap' }}>
      <Mark mark={mark} tone={tone} /> {word}
    </span>
  );
}

const ago = (iso: string | null) => {
  if (!iso) return '—';
  const s = Math.max(0, (Date.now() - Date.parse(iso)) / 1000);
  return s < 90 ? `${Math.round(s)} s ago` : s < 5400 ? `${Math.round(s / 60)} min ago` : s < 172800 ? `${Math.round(s / 3600)} h ago` : `${Math.round(s / 86400)} d ago`;
};
const until = (iso: string | null) => {
  if (!iso) return '—';
  const s = (Date.parse(iso) - Date.now()) / 1000;
  if (s <= 0) return 'now';
  return s < 5400 ? `in ${Math.round(s / 60)} min` : s < 172800 ? `in ${Math.round(s / 3600)} h` : `in ${Math.round(s / 86400)} d`;
};

/* ---- 1. the parallel-agents board ------------------------------------------------------------- */
export function WorkersPanel() {
  const { data, error, at } = useView<WorkersView>(() => gateApi.viewWorkers(48), 15_000);
  const rows: WorkerRow[] = data?.workers ?? [];
  const byId = new Map(rows.map((w) => [w.id, w]));
  const note = data
    ? <>{data.machine} · {data.counts.live_panes} live panes · {data.counts.open_errands} open errands · herdr {data.sources.herdr} · <Freshness at={at} error={error} /></>
    : <Freshness at={at} error={error} />;
  return (
    <Panel glyph="ᛗ" title="Workers · panes and errands" note={note}>
      {error && !data ? <div className="muted" style={{ padding: '8px 12px' }}>The board did not answer: {error}</div> : null}
      <table className="data-table" data-view="workers" style={{ minWidth: 760 }}>
        <thead>
          <tr>
            <th>Worker</th>
            <th>Pane</th>
            <th>Errand</th>
            <th>Last tool</th>
            <th>Branch · PR</th>
          </tr>
        </thead>
        <tbody>
          {(data?.groups ?? []).map((g) => (
            <Fragment key={g.machine + g.project}>
              <tr>
                <td colSpan={5} className="mono muted" style={{ fontSize: 11, paddingTop: 10 }}>
                  ᚦ {g.machine} · {g.project === UN ? 'project unmeasured' : g.project} · {g.ids.length}
                </td>
              </tr>
              {g.ids.map((id) => {
                const w = byId.get(id);
                if (!w) return null;
                return (
                  <tr key={id}>
                    <td style={{ maxWidth: 340 }}>
                      <div className="mono truncate" title={w.id ?? ''}>{w.id}</div>
                      <div className="muted truncate" style={{ fontSize: 11 }} title={w.task ?? ''}>
                        {w.harness}{w.model ? ` · ${w.model}` : ''}{w.task ? ` · ${w.task}` : ''}
                      </div>
                    </td>
                    <td className="mono" style={{ whiteSpace: 'nowrap' }}>
                      {w.pane ? <>{w.pane} <StateWord word={w.pane_state} /></> : <span className="muted">no pane</span>}
                    </td>
                    <td title={w.claim ?? ''}>{w.kind === 'errand' ? <StateWord word={w.status} /> : <span className="muted">no errand</span>}</td>
                    <td className="mono">
                      {w.tool === UN ? <Unread why="the agent's session file was not found" /> : w.tool ? <span title={w.tool_at ?? ''}>{w.tool} <span className="muted">{ago(w.tool_at)}</span></span> : <span className="muted">—</span>}
                    </td>
                    <td className="mono" style={{ maxWidth: 260 }}>
                      <div className="truncate" title={w.worktree ?? ''}>{w.branch === UN ? <Unread /> : w.branch ?? <span className="muted">—</span>}</div>
                      {w.pr ? (
                        w.pr.url ? (
                          <a href={w.pr.url} target="_blank" rel="noreferrer" style={{ display: 'inline-flex', alignItems: 'center', minHeight: 44 }}>
                            Open PR #{w.pr.number}
                          </a>
                        ) : <span>PR #{w.pr.number}</span>
                      ) : null}
                    </td>
                  </tr>
                );
              })}
            </Fragment>
          ))}
          {data && rows.length === 0 ? (
            <tr>
              <td colSpan={5} className="muted" style={{ padding: 12 }}>
                No agent pane stands and no errand ran in the last {data.since_hours} h on {data.machine}.
              </td>
            </tr>
          ) : null}
        </tbody>
      </table>
    </Panel>
  );
}

/* ---- 2. the review queue for Nornir and scheduled runs -------------------------------------------- */
const LOOP_ORDER: Record<string, number> = { FAILED: 0, LATE: 1, DOWN: 2, DARK: 3, UNREAD: 4, MOVED: 5, DUE: 6, IDLE: 7, RAN: 8, ELSEWHERE: 9 };
const LOOP_TONE: Record<string, [string, string]> = {
  FAILED: ['✕', 'var(--ymir-danger)'], LATE: ['✕', 'var(--ymir-danger)'], DOWN: ['✕', 'var(--ymir-danger)'], DARK: ['✕', 'var(--ymir-danger)'],
  UNREAD: ['?', 'var(--ymir-warn)'], MOVED: ['✓', 'var(--ymir-warn)'], DUE: ['—', 'var(--ymir-info)'], IDLE: ['·', 'var(--ymir-info)'],
  RAN: ['✓', 'var(--ymir-ok)'], ELSEWHERE: ['✓', 'var(--ymir-ok)'],
};

export function LoopsPanel() {
  const { data, error, at } = useView<LoopsView>(() => gateApi.viewLoops(), 60_000);
  const [open, setOpen] = useState<string>('');
  const jobs: LoopJob[] = [...(data?.jobs ?? [])].sort((a, b) => (LOOP_ORDER[a.status] ?? 9) - (LOOP_ORDER[b.status] ?? 9));
  const note = data ? <>{data.needs} need you · {jobs.length} jobs · judged on each job's own seat · <Freshness at={at} error={error} /></> : <Freshness at={at} error={error} />;
  return (
    <Panel glyph="ᛃ" title="Review queue · Nornir runs" note={note}>
      {error && !data ? <div className="muted" style={{ padding: '8px 12px' }}>The queue did not answer: {error}</div> : null}
      <table className="data-table" data-view="loops" style={{ minWidth: 760 }}>
        <thead>
          <tr>
            <th>Verdict</th>
            <th>Job</th>
            <th>Seat</th>
            <th>Last run · exit</th>
            <th>Next run</th>
          </tr>
        </thead>
        <tbody>
          {jobs.map((j, i) => {
            const key = `${j.owner}|${j.at}|${j.cmd}|${i}`;
            const [mark, tone] = LOOP_TONE[j.status] ?? ['·', 'var(--ymir-info)'];
            const hasTail = Boolean(j.log_tail && j.log_tail.length);
            return (
              <Fragment key={key}>
                <tr>
                  <td style={{ whiteSpace: 'nowrap' }} title={j.detail}>
                    <strong><Mark mark={mark} tone={tone} /> {j.status}</strong>
                  </td>
                  <td className="mono" style={{ maxWidth: 360 }}>
                    <div className="truncate" title={j.cmd}>{j.cmd}</div>
                    <div className="muted truncate" style={{ fontSize: 11 }} title={j.next || j.detail}>{j.at}{j.next ? ` · → ${j.next}` : ` · ${j.detail}`}</div>
                  </td>
                  <td className="mono">{j.owner}{j.ran_on ? <span className="muted"> → {j.ran_on}</span> : null}</td>
                  <td className="mono" style={{ whiteSpace: 'nowrap' }}>
                    {j.last_run ? ago(j.last_run) : <span className="muted">never</span>}
                    {' · '}
                    {j.exit_code === UN ? <Unread why="the owning seat's log does not say" /> : j.exit_code === null ? <span className="muted">—</span> : (
                      <span>{j.exit_code === 0 ? <Mark mark="✓" tone="var(--ymir-ok)" /> : <Mark mark="✕" tone="var(--ymir-danger)" />} exit {j.exit_code}</span>
                    )}
                    {hasTail ? (
                      <button
                        className="btn btn-sm"
                        style={{ marginLeft: 6, minHeight: 44, minWidth: 44 }}
                        aria-expanded={open === key}
                        onClick={() => setOpen(open === key ? '' : key)}
                      >
                        {open === key ? 'Hide this run\'s log' : 'Show this run\'s log'}
                      </button>
                    ) : j.last_run && j.log_where && (j.ran_on ?? j.owner) !== data?.self ? <span className="muted" title={j.log_where}> · log on {j.ran_on ?? j.owner}</span> : null}
                  </td>
                  <td className="mono" style={{ whiteSpace: 'nowrap' }} title={j.next_run ?? ''}>{j.next_run ? until(j.next_run) : <span className="muted">—</span>}</td>
                </tr>
                {open === key && hasTail ? (
                  <tr>
                    <td colSpan={5}>
                      <pre className="mono" style={{ margin: 0, fontSize: 11, whiteSpace: 'pre-wrap', maxHeight: 220, overflow: 'auto' }}>{(j.log_tail ?? []).join('\n')}</pre>
                    </td>
                  </tr>
                ) : null}
              </Fragment>
            );
          })}
        </tbody>
      </table>
    </Panel>
  );
}

/* ---- 3. the fleet registry --------------------------------------------------------------------- */
/** A seat's road. `asleep` (a seat that sleeps and did not answer) is muted: neither a fault nor a working road. */
export function RoadCell({ road, declared }: { road: SeatRow['road']; declared: boolean }) {
  return (
    <>
      <span style={{ whiteSpace: 'nowrap' }}>
        {road.kind === 'asleep' ? <span className="muted">— asleep</span>
          : road.kind === 'none'
            ? (declared ? <><Mark mark="✕" tone="var(--ymir-danger)" /> none</> : '— none')
            : <><Mark mark="✓" tone="var(--ymir-ok)" /> {road.kind}</>}
      </span>
      {(road.kind === 'none' || road.kind === 'asleep') && road.why ? <div className="muted" style={{ fontSize: 11 }}>{road.why}</div> : null}
    </>
  );
}

function Gauge({ g, why }: { g: SeatGauge | 'unmeasured'; why: string | null }) {
  if (g === UN) return <Unread why={why} />;
  const tone = g.tone === 'amber' ? 'var(--ymir-warn)' : 'inherit';
  return (
    <span style={{ color: tone }} title={g.detail}>
      {g.tone === 'red' ? <><Mark mark="✕" tone="var(--ymir-danger)" />{' '}</> : null}
      {g.pct === null ? g.detail : `${g.pct}%`}
    </span>
  );
}

export function SeatsPanel() {
  const { data, error, at } = useView<FleetView>(() => gateApi.viewFleet(true), 60_000);
  const seats: SeatRow[] = data?.seats ?? [];
  const note = data ? <>{data.counts.seats} seats · {data.counts.probed} answered now · {data.counts.no_road} declared with no road · <Freshness at={at} error={error} /></> : (error ? <Freshness at={at} error={error} /> : 'asking each seat over its road…');
  return (
    <Panel glyph="ᚱ" title="Fleet registry · every seat" note={note}>
      {error && !data ? <div className="muted" style={{ padding: '8px 12px' }}>The registry did not answer: {error}</div> : null}
      <table className="data-table" data-view="fleet" style={{ minWidth: 960 }}>
        <thead>
          <tr>
            <th>Seat</th>
            <th>Road</th>
            <th>Arm</th>
            <th>Pin · behind</th>
            <th>Memory and swap</th>
            <th>Workers</th>
            <th>Units down</th>
            <th>Canary</th>
          </tr>
        </thead>
        <tbody>
          {seats.map((s) => (
            <tr key={s.seat}>
              <td className="mono" style={{ whiteSpace: 'nowrap' }}>
                {s.seat}{s.this_machine ? <span className="muted"> (this)</span> : null}
                <div className="muted" style={{ fontSize: 11 }}>{s.roles.join(', ') || '—'}{s.state !== UN ? ` · ${s.state}` : ''}</div>
              </td>
              <td className="mono" title={s.road.why ?? ''} style={{ minWidth: 150, wordBreak: 'normal', overflowWrap: 'normal' }}>
                <RoadCell road={s.road} declared={s.declared} />
              </td>
              <td className="mono" style={{ whiteSpace: 'nowrap' }}>{s.arm === UN ? <Unread why={s.why} /> : s.arm.state === 'held' ? `${s.arm.holder}` : <span className="muted">vacant</span>}</td>
              <td className="mono" style={{ whiteSpace: 'nowrap' }} title={s.pin.behind_of}>
                {s.pin.commit === UN ? <Unread why={s.why} /> : s.pin.commit}
                {s.pin.commit !== UN ? (
                  <div style={{ color: typeof s.pin.behind === 'number' && s.pin.behind > 0 ? 'var(--ymir-warn)' : 'inherit' }}>
                    {s.pin.behind === UN ? <Unread why={s.pin.behind_of} /> : `${s.pin.behind} behind`}
                  </div>
                ) : null}
              </td>
              <td className="mono" style={{ whiteSpace: 'nowrap' }}>
                <div><span className="muted">mem </span><Gauge g={s.memory} why={s.memory_why} /></div>
                <div><span className="muted">swap </span><Gauge g={s.swap} why={s.memory_why} /></div>
              </td>
              <td className="mono num">{s.workers === UN ? <Unread why={s.why} /> : `${s.workers.live}${s.workers.blocked ? ` · ${s.workers.blocked} blocked` : ''}`}</td>
              <td className="mono num" title={s.units_down === UN ? s.units_why ?? '' : s.units_down.source}>
                {s.units_down === UN ? <Unread why={s.units_why} /> : (
                  <span>
                    {s.units_down.count > 0 ? <><Mark mark="✕" tone="var(--ymir-danger)" />{' '}</> : null}
                    {s.units_down.count}{s.units_down.of !== null ? ` of ${s.units_down.of}` : ''}
                    {s.units_down.source !== 'himinbjorg' ? <span className="muted"> · record</span> : null}
                  </span>
                )}
              </td>
              <td className="mono" style={{ whiteSpace: 'nowrap' }} title={s.canary === UN ? s.why ?? '' : s.canary.broken.join(' · ') || `${s.canary.links} links proven`}>
                {s.canary === UN ? <Unread why={s.why} /> : s.canary.green ? (
                  <span><Mark mark="✓" tone="var(--ymir-ok)" /> green <div className="muted">{ago(s.canary.at)}</div></span>
                ) : (
                  <span><Mark mark="✕" tone="var(--ymir-danger)" /> {s.canary.broken.length || '?'} broken <div className="muted">{ago(s.canary.at)}</div></span>
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </Panel>
  );
}
