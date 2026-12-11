import { useCallback, useEffect, useRef, useState } from 'react';
import { houseGet, housePost, type HouseTab } from './api';

interface SignIn {
  name: string;
  started: string;
  state: 'pending' | 'done' | 'error';
  url: string;
  said: string;
}

interface Server {
  name: string;
  transport: 'remote' | 'local';
  where: string;
  description: string;
  headers: string[];
  auth: 'door-token' | 'header' | 'oauth' | 'none';
  recordDoor: boolean;
  files: string[];
  state: string;
  tools: number | null;
  message: string | null;
  signin: SignIn | null;
  canSignIn: boolean;
}

interface Upstream {
  state: string;
  tools?: number;
  detail?: string;
}

interface ConnectionsView {
  servers: Server[];
  checked: { at: string; error: string | null } | null;
  checking: boolean;
  gateway: { link?: string; port?: number; upstreams?: Record<string, Upstream>; journal?: { entries: number }; error?: string };
}

type Answer = { ok?: boolean; error?: string; signin?: SignIn };

/** Each state drawn its own way: live, down, waiting on you, not set, not known yet. */
const STATE: Record<string, { word: string; tone: string }> = {
  ok: { word: 'connected', tone: 'ok' },
  failed: { word: 'down', tone: 'bad' },
  'needs-auth': { word: 'needs a sign-in', tone: 'warn' },
  disabled: { word: 'turned off', tone: 'unset' },
  blocked: { word: 'blocked (untrusted project)', tone: 'unset' },
  checking: { word: 'checking…', tone: 'unset' },
  'not-checked': { word: 'not checked', tone: 'unset' },
  unreachable: { word: 'unreachable', tone: 'bad' },
};

const AUTH_WORDS: Record<Server['auth'], string> = {
  'door-token': 'this seat’s door token (by reference)',
  header: 'a header in the config',
  oauth: 'OAuth sign-in',
  none: 'none (a local command)',
};

function stateOf(s: string) {
  return STATE[s] ?? { word: s, tone: 'unset' };
}

/** The Connections room: every MCP server an agent here can reach. */
function ConnectionsRoom() {
  const [view, setView] = useState<ConnectionsView | null>(null);
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState('');
  const [note, setNote] = useState('');
  const [signin, setSignin] = useState<SignIn | null>(null);
  const poll = useRef<number | null>(null);

  const load = useCallback(async () => {
    try {
      const v = await houseGet<ConnectionsView>('/connections');
      setView(v);
      setErr('');
      return v;
    } catch (e) {
      setErr(`The connections did not load: ${(e as Error).message}`);
      return null;
    }
  }, []);

  // While the first doctor runs (about 25 s), read again until it has answered.
  useEffect(() => {
    let live = true;
    const tick = async () => {
      const v = await load();
      if (live && v && (v.checking || !v.checked)) window.setTimeout(tick, 5000);
    };
    void tick();
    return () => { live = false; if (poll.current) window.clearInterval(poll.current); };
  }, [load]);

  function follow(name: string) {
    if (poll.current) window.clearInterval(poll.current);
    poll.current = window.setInterval(async () => {
      const s = await houseGet<SignIn>(`/connections/signin?name=${encodeURIComponent(name)}`).catch(() => null);
      if (!s) return;
      setSignin(s);
      if (s.state !== 'pending') {
        if (poll.current) window.clearInterval(poll.current);
        setNote(s.state === 'done' ? `${name} is signed in. Checking every connection again…` : `The sign-in to ${name} did not finish: ${s.said}`);
        await housePost('/connections/check', {});
        await load();
      }
    }, 2000);
  }

  async function startSignIn(name: string) {
    setBusy(`signin:${name}`);
    setNote('');
    try {
      const a = await housePost<Answer>('/connections/signin', { name });
      if (a.ok === false || !a.signin) {
        setNote(`The sign-in to ${name} did not start: ${a.error ?? 'no reason given'}`);
        return;
      }
      setSignin(a.signin);
      if (a.signin.state === 'done') setNote(`${name} was already signed in.`);
      else follow(name);
    } finally {
      setBusy('');
    }
  }

  async function checkNow() {
    setBusy('check');
    try {
      await housePost('/connections/check', {});
      await load();
      setNote('Every connection was checked again.');
    } finally {
      setBusy('');
    }
  }

  const ups = view?.gateway.upstreams ?? {};

  return (
    <div className="house-room">
      {err ? <p className="house-error" role="alert">{err}</p> : null}
      {note ? <p className="house-note" role="status">{note}</p> : null}
      {signin && signin.state === 'pending' && signin.url ? (
        <p className="house-note" role="status">
          Approve the sign-in in your browser:{' '}
          <a className="btn btn-primary" href={signin.url} target="_blank" rel="noreferrer noopener">
            Open {signin.name}’s sign-in page
          </a>{' '}
          — this page notices when it comes back.
        </p>
      ) : null}

      <div className="house-bar">
        <span className="muted">
          {view?.checked ? `checked ${new Date(view.checked.at).toLocaleTimeString()} by the adapter’s doctor` : 'the adapter’s doctor is checking every connection (about half a minute)'}
          {view?.checked?.error ? ` · ${view.checked.error}` : ''}
        </span>
        <span className="grow" />
        <button className="btn" disabled={!!busy || view?.checking} onClick={checkNow}>
          {busy === 'check' || view?.checking ? 'Checking…' : 'Check every connection now'}
        </button>
      </div>

      <section className="panel">
        <div className="panel-head">
          <div className="panel-title">MCP connections on this seat</div>
          <span className="muted">from the config the agents read; no secret is shown</span>
        </div>
        <div className="panel-body flush">
          <table className="data-table house-surfaces">
            <thead>
              <tr>
                <th>Connection</th>
                <th>Where</th>
                <th>Signs in with</th>
                <th>State</th>
                <th>Tools</th>
                <th>Action</th>
              </tr>
            </thead>
            <tbody>
              {(view?.servers ?? []).map((s) => {
                const st = stateOf(s.state);
                return (
                  <tr key={s.name}>
                    <td data-label="Connection">
                      <span className="mono">{s.name}</span>
                      {s.recordDoor ? <span className="house-tag house-tag-home house-gap">record door</span> : null}
                      {s.description ? <div className="muted house-small">{s.description}</div> : null}
                    </td>
                    <td data-label="Where" className="mono muted">{s.where}</td>
                    <td data-label="Signs in with">{AUTH_WORDS[s.auth]}</td>
                    <td data-label="State">
                      <span className={`house-tag house-tag-${st.tone}`}>{st.word}</span>
                      {s.message ? <div className="muted house-small">{s.message}</div> : null}
                    </td>
                    <td data-label="Tools" className="num">{s.tools ?? <span className="muted">not counted</span>}</td>
                    <td data-label="Action">
                      {s.canSignIn ? (
                        <button className="btn btn-primary" disabled={!!busy} onClick={() => startSignIn(s.name)}>
                          {busy === `signin:${s.name}` ? 'Starting…' : `Sign in to ${s.name}`}
                        </button>
                      ) : s.auth === 'door-token' && s.state !== 'ok' && s.state !== 'checking' ? (
                        <span className="muted house-small">its token is minted on the heart: <code>bin/ward/door-token.sh issue &lt;this seat&gt;</code></span>
                      ) : (
                        <span className="muted">—</span>
                      )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </section>

      <section className="panel">
        <div className="panel-head">
          <div className="panel-title">The record doors through this seat’s gateway</div>
          <span className={`house-tag house-tag-${view?.gateway.link === 'attached' ? 'ok' : view?.gateway.error ? 'bad' : 'warn'}`}>
            {view?.gateway.error ? 'the gateway did not answer' : view?.gateway.link ? `gateway ${view.gateway.link}` : 'reading…'}
          </span>
        </div>
        <div className="panel-body">
          {view?.gateway.error ? <p className="house-error">{view.gateway.error}</p> : null}
          <ul className="house-list-plain">
            {Object.entries(ups).map(([name, u]) => {
              const st = stateOf(u.state);
              return (
                <li key={name} className="row">
                  <span className="mono grow">{name}</span>
                  <span className={`house-tag house-tag-${st.tone}`}>{st.word}</span>
                  <span className="mono muted">{u.tools ?? 'not counted'} tools</span>
                </li>
              );
            })}
          </ul>
          <p className="muted house-small">
            Writes waiting in this seat’s journal: {view?.gateway.journal ? view.gateway.journal.entries : 'not known'}.
          </p>
        </div>
      </section>
    </div>
  );
}

export const tab: HouseTab = { id: 'connections', label: 'Connections', glyph: 'ᛗ', order: 40, Component: ConnectionsRoom };
