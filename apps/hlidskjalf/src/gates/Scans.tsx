import { useCallback, useEffect, useRef, useState, type KeyboardEvent } from 'react';
import { gateApi, type LoopProposal, type ScanDoc, type ScanFinding, type ScanName, type ScanSeatDoc, type ScanSeverity, type ScanSource } from '../services/api';

/**
 * Scans (plan 259 §15.8) — views over what the house already measures, one section per seat.
 *
 * Security reads the ward (the audit, Vörðr, the host watch, the box watch, the watchtower). Repeated work reads the
 * session scanner, the session index and the errand reports, and proposes each piece of work done by hand again and
 * again as a room (plan 259 §4.1); filing one is the only write, and only on this seat. The page never mends:
 * every finding carries the command that mends it and the command that looks closer, for the operator to run.
 * Each source draws its own state — live, cached with its age, down naming the road, not set naming what is
 * missing — so a source that could not be read never looks like "nothing found".
 */

const TABS: Array<{ id: ScanName; label: string; deck: string }> = [
  { id: 'security', label: 'Security', deck: 'What the ward measures on each seat: the open doors, the stale watchers, the pressure, and the mend for each.' },
  { id: 'loops', label: 'Repeated work', deck: 'Work done by hand again and again in past sessions and errands, each proposed as a room with its schedule and evidence.' },
  { id: 'malware', label: 'Malware', deck: 'Miners, stealers and hijackers, looked for where they live: processes, autostarts, cron, units, shell files and browser extensions. Nothing is removed.' },
];

function plural(n: number, one: string, many = `${one}s`): string {
  return `${n} ${n === 1 ? one : many}`;
}

/** The zone the schedule is written in: named, the default said as the default, or said to be missing. */
function zoneWords(s: LoopProposal['schedule']): string {
  if (s.timezone_default) return 'UTC (the default)';
  return s.timezone ? `${s.timezone} time` : 'time zone not given';
}

const EVIDENCE_KIND: Record<LoopProposal['evidence']['kind'], string> = {
  script: 'a house door run by hand',
  ask: 'the same ask, typed again',
  errand: 'the same errand, sent again',
};

function day(iso: string): string {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? 'date unknown' : d.toLocaleDateString();
}

function ProposalCard({ p, here }: { p: LoopProposal; here: boolean }) {
  const [state, setState] = useState<{ kind: 'idle' | 'filing' | 'filed' | 'refused'; text?: string; paths?: string[] }>({ kind: 'idle' });
  const ev = p.evidence;
  async function file() {
    setState({ kind: 'filing' });
    try {
      const r = await gateApi.acceptLoop(p.id);
      setState(r.ok ? { kind: 'filed', text: r.plane, paths: r.paths } : { kind: 'refused', text: r.error ?? 'the proposal was not filed' });
    } catch (e) {
      setState({ kind: 'refused', text: e instanceof Error ? e.message : String(e) });
    }
  }
  return (
    <li className="scan-proposal" aria-labelledby={`proposal-${p.id}`}>
      <div className="scan-finding-head">
        <span className="scan-sev">
          <span className="scan-glyph" aria-hidden="true">{p.kind === 'command' ? 'ᛏ' : 'ᚨ'}</span>
          {p.kind === 'command' ? 'Command room' : 'Agent room'}
        </span>
        <h3 className="scan-what scan-proposal-title" id={`proposal-${p.id}`}>{p.title}</h3>
        <span className="scan-where">{p.id}</span>
      </div>
      <dl className="scan-facts">
        <dt>Schedule</dt>
        <dd>{p.schedule.words}, {zoneWords(p.schedule)} · cron <code className="scan-inline">{p.schedule.cron}</code></dd>
        <dt>Seat</dt>
        <dd>{p.seat.machine}</dd>
        <dt>Evidence</dt>
        <dd>
          {EVIDENCE_KIND[ev.kind] ?? ev.kind}: {plural(ev.count, 'time')}{ev.kind === 'errand' ? ` (${plural(ev.sessions, 'errand')})` : ` in ${plural(ev.sessions, 'session')}`}, on {plural(ev.days, 'day')}, from {day(ev.first)} to {day(ev.last)}
        </dd>
      </dl>
      {p.command ? <CopyCommand label="Runs" command={p.command} /> : null}
      <details className="scan-more">
        <summary>Show the prompt and the examples</summary>
        <p className="scan-prompt">{p.prompt}</p>
        {ev.examples.length ? (
          <ul className="scan-examples">{ev.examples.map((x) => <li key={x}><code className="scan-inline">{x}</code></li>)}</ul>
        ) : null}
      </details>
      <div className="scan-file" aria-live="polite">
        {!here ? (
          <p className="scan-remedy">File it from that seat's own Hlidskjalf: the proposal is read there.</p>
        ) : state.kind === 'filed' ? (
          <p className="scan-remedy" role="status">
            <span className="scan-glyph" aria-hidden="true">ᛟ</span> Filed in the home: {(state.paths ?? []).join(', ')}. {state.text}
          </p>
        ) : (
          <>
            <button type="button" className="btn btn-primary scan-file-btn" onClick={() => void file()} disabled={state.kind === 'filing'}>
              {state.kind === 'filing' ? 'Filing the proposal…' : 'File this room as a proposal'}
            </button>
            {state.kind === 'refused' ? <p className="scan-detail" role="alert">Not filed: {state.text}</p> : null}
          </>
        )}
      </div>
    </li>
  );
}

const SEVERITY: Record<ScanSeverity, { glyph: string; label: string; tone: string }> = {
  CRITICAL: { glyph: 'ᛪ', label: 'Critical', tone: 'danger' },
  HIGH: { glyph: 'ᛇ', label: 'High', tone: 'danger' },
  MEDIUM: { glyph: 'ᚾ', label: 'Medium', tone: 'warn' },
  LOW: { glyph: 'ᛁ', label: 'Low', tone: 'quiet' },
  INFO: { glyph: 'ᛟ', label: 'Note', tone: 'quiet' },
};

const SOURCE_STATE: Record<ScanSource['state'], { glyph: string; label: string; tone: string }> = {
  live: { glyph: 'ᛟ', label: 'Live', tone: 'ok' },
  cached: { glyph: 'ᛃ', label: 'Cached', tone: 'quiet' },
  down: { glyph: 'ᛪ', label: 'Down', tone: 'danger' },
  'not-set': { glyph: 'ᛁ', label: 'Not set', tone: 'quiet' },
};

function age(seconds: number | null | undefined): string {
  if (seconds == null || !Number.isFinite(seconds)) return 'age unknown';
  if (seconds < 90) return `${seconds} s old`;
  if (seconds < 5400) return `${Math.round(seconds / 60)} min old`;
  if (seconds < 172800) return `${Math.round(seconds / 3600)} h old`;
  return `${Math.round(seconds / 86400)} days old`;
}

function CopyCommand({ label, command }: { label: string; command: string }) {
  const [said, setSaid] = useState('');
  async function copy() {
    try {
      await navigator.clipboard.writeText(command);
      setSaid('Copied');
    } catch {
      setSaid('Select the command and copy it by hand');
    }
    window.setTimeout(() => setSaid(''), 2500);
  }
  return (
    <div className="scan-cmd">
      <span className="scan-cmd-label">{label}</span>
      <code className="scan-cmd-text">{command}</code>
      <button type="button" className="btn btn-sm scan-copy" onClick={copy} aria-label={`Copy the ${label.toLowerCase()} command`}>
        {said || `Copy ${label.toLowerCase()} command`}
      </button>
    </div>
  );
}

function SourceRow({ s }: { s: ScanSource }) {
  const st = SOURCE_STATE[s.state] ?? SOURCE_STATE.down;
  const detail = s.state === 'cached' ? age(s.age_s) : s.why;
  return (
    <li className={`scan-source tone-${st.tone}`} title={s.road}>
      <span className="scan-glyph" aria-hidden="true">{st.glyph}</span>
      <span className="scan-source-id">{s.id}</span>
      <span className="scan-source-state">{st.label}</span>
      {detail ? <span className="scan-source-why">{detail}</span> : null}
    </li>
  );
}

export function FindingRow({ f }: { f: ScanFinding }) {
  const sev = SEVERITY[f.severity] ?? SEVERITY.INFO;
  return (
    <li className={`scan-finding tone-${sev.tone}`}>
      <div className="scan-finding-head">
        <span className="scan-sev">
          <span className="scan-glyph" aria-hidden="true">{sev.glyph}</span>
          {sev.label}
        </span>
        <span className="scan-what">{f.what}</span>
        {f.where ? <span className="scan-where">{f.where}</span> : null}
        <span className="scan-from">from {f.source}</span>
      </div>
      {f.detail ? <p className="scan-detail">{f.detail}</p> : null}
      {f.remedy ? <p className="scan-remedy">{f.remedy}</p> : null}
      {f.mend ? <CopyCommand label="Mend" command={f.mend} /> : null}
      {f.look ? <CopyCommand label="Look" command={f.look} /> : null}
    </li>
  );
}

export function SeatSection({ doc, kept, here = true }: { doc: ScanSeatDoc; kept?: number; here?: boolean }) {
  const shown = doc.findings ?? [];
  const proposals = doc.proposals;
  const serious = shown.filter((f) => f.severity === 'CRITICAL' || f.severity === 'HIGH').length;
  const measured = doc.measured_at ? new Date(doc.measured_at) : null;
  return (
    <section className="panel scan-seat" aria-labelledby={`seat-${doc.seat}`}>
      <div className="panel-head">
        <h2 className="panel-title" id={`seat-${doc.seat}`}>
          <span className="glyph" aria-hidden="true">ᛞ</span>
          {doc.seat}
        </h2>
        <span className="scan-measured">
          {measured ? `measured ${measured.toLocaleString()}` : 'not measured'}
          {kept ? ` · this reading is ${age(kept)}` : ''}
        </span>
      </div>
      <div className="panel-body">
        <ul className="scan-sources" aria-label={`Sources read on ${doc.seat}`}>
          {(doc.sources ?? []).map((s) => <SourceRow key={s.id} s={s} />)}
        </ul>
        {proposals ? (
          <>
            <p className="scan-summary">
              {proposals.length === 0
                ? 'No repeated work found in the sources that answered.'
                : `${proposals.length} piece${proposals.length === 1 ? '' : 's'} of repeated work, each proposed as a room.`}
            </p>
            {proposals.length ? (
              <ul className="scan-findings" aria-label={`Proposed rooms on ${doc.seat}`}>
                {proposals.map((p) => <ProposalCard key={p.id} p={p} here={here} />)}
              </ul>
            ) : null}
          </>
        ) : (<>
        <p className="scan-summary">
          {shown.length === 0
            ? 'Nothing found by the sources that answered.'
            : `${shown.length} finding${shown.length === 1 ? '' : 's'}${serious ? `, ${serious} high or critical` : ''}.`}
        </p>
        {shown.length ? (
          <ul className="scan-findings" aria-label={`Findings on ${doc.seat}`}>
            {shown.map((f, i) => <FindingRow key={`${f.source}-${f.what}-${f.where}-${i}`} f={f} />)}
          </ul>
        ) : null}
        </>)}
      </div>
    </section>
  );
}

export function Scans() {
  const [tab, setTab] = useState<ScanName>('security');
  const [fleet, setFleet] = useState(false);
  const [doc, setDoc] = useState<ScanDoc | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  const load = useCallback(async (fresh: boolean) => {
    setBusy(true);
    setError('');
    try {
      setDoc(await gateApi.scan(tab, fleet, fresh));
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  }, [tab, fleet]);

  useEffect(() => {
    setDoc(null);
    void load(false);
  }, [load]);

  const tabRefs = useRef<Record<string, HTMLButtonElement | null>>({});
  /** The WAI-ARIA tabs pattern: arrows move and select, Home and End go to the ends; only the selected tab is in the tab order. */
  function onTabKey(e: KeyboardEvent<HTMLButtonElement>) {
    const at = TABS.findIndex((t) => t.id === tab);
    const to = { ArrowRight: at + 1, ArrowLeft: at - 1, Home: 0, End: TABS.length - 1 }[e.key];
    if (to === undefined) return;
    e.preventDefault();
    const next = TABS[(to + TABS.length) % TABS.length];
    setTab(next.id);
    tabRefs.current[next.id]?.focus();
  }

  const current = TABS.find((t) => t.id === tab) ?? TABS[0];
  const seats: ScanSeatDoc[] = doc && doc.state !== 'down' ? [doc, ...(doc.fleet ?? [])] : [];

  return (
    <>
      <div className="stage-head">
        <div>
          <h1 className="stage-title">Scans</h1>
          <p className="stage-deck">{current.deck}</p>
        </div>
      </div>

      <div className="scan-bar">
        <div role="tablist" aria-label="Scans" className="scan-tabs">
          {TABS.map((t) => (
            <button
              key={t.id}
              role="tab"
              type="button"
              id={`scan-tab-${t.id}`}
              aria-selected={tab === t.id}
              tabIndex={tab === t.id ? 0 : -1}
              ref={(el) => { tabRefs.current[t.id] = el; }}
              onKeyDown={onTabKey}
              aria-controls="scan-panel"
              className={`chip scan-tab${tab === t.id ? ' on' : ''}`}
              onClick={() => setTab(t.id)}
            >
              {t.label}
            </button>
          ))}
        </div>
        <div className="scan-actions">
          <label className="scan-fleet">
            <input type="checkbox" checked={fleet} onChange={(e) => setFleet(e.target.checked)} />
            Ask every seat
          </label>
          <button type="button" className="btn btn-primary" onClick={() => void load(true)} disabled={busy}>
            {busy ? 'Measuring…' : 'Measure again now'}
          </button>
        </div>
      </div>

      <div id="scan-panel" role="tabpanel" aria-labelledby={`scan-tab-${tab}`} aria-busy={busy}>
        {error ? (
          <div className="panel"><div className="empty" role="alert">
            <span className="glyph" aria-hidden="true">ᛪ</span>
            <p>The scan could not be read: {error}</p>
            <button type="button" className="btn" onClick={() => void load(false)}>Try the scan again</button>
          </div></div>
        ) : !doc ? (
          <div className="panel"><div className="empty" role="status">
            <span className="glyph" aria-hidden="true">ᛃ</span>
            <p>{tab === 'loops' ? 'Reading past sessions and errands' : tab === 'malware' ? 'Looking where miners and hijackers live' : 'Reading the ward'} on this seat{fleet ? ' and asking every other seat' : ''}. This takes up to fifteen seconds.</p>
          </div></div>
        ) : doc.state === 'down' ? (
          <div className="panel"><div className="empty" role="alert">
            <span className="glyph" aria-hidden="true">ᛪ</span>
            <p>Down: {doc.why}</p>
            <button type="button" className="btn" onClick={() => void load(true)}>Try the scan again</button>
          </div></div>
        ) : (
          seats.map((d) => <SeatSection key={d.seat} doc={d} kept={d === doc ? doc.kept_s : undefined} here={d === doc} />)
        )}
      </div>
    </>
  );
}
