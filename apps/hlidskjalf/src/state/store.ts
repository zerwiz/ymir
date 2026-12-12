import { create } from 'zustand';
import type {
  A2ATraffic,
  AgentCard,
  ChatMessage,
  Doors,
  FileNode,
  GateId,
  DomainId,
  ProcessInfo,
  PullRequest,
  ReviewsInfo,
  ReviewsScope,
  RecallEpisode,
  RealmId,
  RealmDef,
  RuneEntry,
  Session,
  SkillDef,
  StreamEvent,
  Task,
} from '../types';
import { realmDef, realmsFromRegistry, ACCENTS, GATES, DEFAULT_REALM, DEFAULT_WORKSPACES } from '../data/realms';
import {
  loadSession,
  provisionWorkspace,
  sessionFor,
  saveSession,
} from '../services/auth';
import {
  GateError,
  gateApi,
  type CalendarInfo,
  type ChatModel,
  type ChatSession,
  type CronInfo,
  type CronSeat,
  type MimirHealth,
  type RuntimeInfo,
  type SmidjaDecision,
  type SmidjaDetail,
  type SmidjaSession,
  type SmidjaStats,
} from '../services/api';

export type Density = 'comfortable' | 'compact';

/**
 * Why the fleet is what it is. An empty board has four different causes, and a
 * silent 0/0 says none of them: the roster was read (live), the gate refused the
 * request (unauthorized), the connector answered with an error (unreadable), or
 * the gate did not answer at all (offline). Naming the cause is the fix.
 */
export type AgentsStatus = 'loading' | 'live' | 'unauthorized' | 'unreadable' | 'offline';

/** Map an agents-call failure to the one honest word a surface can show. */
function agentsFailureStatus(error: unknown): AgentsStatus {
  if (error instanceof GateError && error.status === 401) return 'unauthorized';
  if (error instanceof GateError) return 'unreadable';
  return 'offline';
}

/** Why the cron board has no numbers: an unread schedule is not a stopped one.
 *  A 401 here means the session died with the API process (sessions are held in
 *  memory), which must be said plainly or the board lies with zeros. */
function cronFailure(error: unknown): string {
  if (error instanceof GateError && error.status === 401) {
    return 'the gate is locked — the session did not survive the last API restart';
  }
  if (error instanceof GateError) return `the gate answered ${error.status}`;
  return 'the gate did not answer';
}

/* --- Personal accent: paint your own seat ---------------------- */
function hexToRgba(hex: string, alpha: number): string {
  const h = hex.replace('#', '');
  const full = h.length === 3 ? h.split('').map((c) => c + c).join('') : h;
  const n = Number.parseInt(full || '38bdf8', 16);
  const r = (n >> 16) & 255;
  const g = (n >> 8) & 255;
  const b = n & 255;
  return `rgba(${r}, ${g}, ${b}, ${alpha})`;
}

export function applyAccent(
  accentId: string,
  custom: string | null,
  realmTint?: string,
): void {
  const root = document.documentElement;
  if (accentId === 'realm') {
    if (realmTint) {
      root.style.setProperty('--realm-tint', realmTint);
      root.style.setProperty('--realm-tint-2', realmTint);
      root.style.setProperty('--realm-tint-dim', hexToRgba(realmTint, 0.14));
    } else {
      root.style.removeProperty('--realm-tint');
      root.style.removeProperty('--realm-tint-2');
      root.style.removeProperty('--realm-tint-dim');
    }
    return;
  }
  let tint: string;
  let tint2: string;
  if (accentId === 'custom' && custom) {
    tint = custom;
    tint2 = custom;
  } else {
    const preset = ACCENTS.find((a) => a.id === accentId) ?? ACCENTS[0];
    tint = preset.tint ?? '#c9973f';
    tint2 = preset.tint2 ?? tint;
  }
  root.style.setProperty('--realm-tint', tint);
  root.style.setProperty('--realm-tint-2', tint2);
  root.style.setProperty('--realm-tint-dim', hexToRgba(tint, 0.14));
}

function loadAccent(): { accentId: string; customAccent: string | null } {
  try {
    return {
      accentId: localStorage.getItem('ymir.accent') ?? 'realm',
      customAccent: localStorage.getItem('ymir.accent.custom'),
    };
  } catch {
    return { accentId: 'realm', customAccent: null };
  }
}

export const STREAM_MIN = 46;
export const STREAM_MAX = 680;

/** The stream can be drawn all the way up to just under the header. */
function streamMax(): number {
  const vh = typeof window !== 'undefined' ? window.innerHeight : STREAM_MAX;
  return Math.max(STREAM_MAX, vh - 64);
}

function loadStreamHeight(): number {
  try {
    const v = Number(localStorage.getItem('ymir.stream-height'));
    if (Number.isFinite(v) && v >= STREAM_MIN) return Math.min(streamMax(), v);
  } catch {
    /* ignore */
  }
  return 192;
}

interface YmirState {
  session: Session | null;
  realm: RealmId;
  gate: GateId;
  density: Density;
  accentId: string;
  customAccent: string | null;
  tenantColors: Record<string, string>;
  streamHeight: number;
  companyName: string;
  companyHouse: DomainId;
  streamPaused: boolean;
  query: string;
  traceability: number;
  live: boolean | null;
  runtime: RuntimeInfo | null;
  calendar: CalendarInfo | null;
  cron: CronInfo | null;
  cronSeats: CronSeat[] | null;
  cronError: string | null;
  mimir: MimirHealth | null;
  smidjaDb: string;
  /** The realms THIS machine has: the operator's registry read at run time, or
   *  the shipped pair before the gate answers. Never a name written in the repo. */
  realms: RealmDef[];
  /** Read the realms the home holds, and keep the seat on one that exists. */
  loadRealms: () => Promise<void>;
  smidjaSessions: SmidjaSession[];
  smidjaStats: SmidjaStats | null;
  smidjaDecisions: SmidjaDecision[];
  selectedSession: string | null;
  sessionDetail: SmidjaDetail | null;

  agents: AgentCard[];
  /** Why the roster is what it is: live, unauthorised, unreadable, or offline. */
  agentsStatus: AgentsStatus;
  /** The herdr traffic between agents (plan 275 item 8), newest first. */
  a2a: A2ATraffic;
  /** Every app's DevTools port and every agent's pane (plan 275 item 19). */
  doors: Doors;
  /** Harness usage: opencode and pi sessions, not only the smithy's runs. */
  usage: import('../services/api').YmirUsage | null;
  tasks: Task[];
  runes: RuneEntry[];
  streams: Record<string, StreamEvent[]>;
  recall: RecallEpisode[];
  processes: ProcessInfo[];
  reviews: ReviewsInfo | null;
  /** plan 401: the board reads the watched projects, or every registry project. */
  reviewsScope: ReviewsScope;
  files: FileNode;
  chat: ChatMessage[];
  chatSessions: ChatSession[];
  chatSession: string;
  chatModels: ChatModel[];
  chatModel: string;
  chatAgents: string[];
  chatPending: boolean;
  skills: SkillDef[];

  /** Establish the UI session for a login the gate has verified. */
  establishSession: (login: string) => void;
  provision: (input: { login: string; name: string; kind: 'work' | 'personal'; domains: string[] }) => void;
  loadLive: () => Promise<void>;
  /** The Runtime page's own read: the digest lands late, and the page retries. */
  refreshRuntime: () => Promise<void>;
  startCron: () => Promise<void>;
  stopCron: () => Promise<void>;
  refreshSmidja: () => Promise<void>;
  /** The reckoning on its own track: a slow endpoint must not hold the grid. */
  refreshCalendar: () => Promise<void>;
  /** Re-read the LIVE fleet: the dead leave, and the count follows the source. */
  refreshAgents: () => Promise<void>;
  refreshA2A: () => Promise<void>;
  refreshDoors: () => Promise<void>;
  refreshReviews: () => Promise<void>;
  setReviewsScope: (scope: ReviewsScope) => Promise<void>;
  refreshWell: () => Promise<void>;
  setSelectedSession: (id: string | null) => void;
  loadSessionDetail: (id: string) => Promise<void>;

  setRealm: (realm: RealmId) => void;
  setGate: (gate: GateId) => void;
  setDensity: (density: Density) => void;
  setAccent: (accentId: string) => void;
  setCustomAccent: (hex: string) => void;
  setStreamHeight: (height: number) => void;
  setCompanyName: (name: string) => void;
  setCompanyHouse: (domain: DomainId) => void;
  addAgent: (agent: AgentCard) => void;
  updateAgent: (id: string, patch: Partial<AgentCard>) => void;
  addSkill: (skill: SkillDef) => void;
  updateSkill: (id: string, patch: Partial<SkillDef>) => void;
  toggleStream: () => void;
  setQuery: (query: string) => void;
  pushStream: (event: StreamEvent) => void;
  pushChat: (message: ChatMessage) => void;
  sendChat: (body: string) => void;
  loadChat: () => Promise<void>;
  newChat: () => void;
  switchChat: (id: string) => void;
  deleteChat: (id: string) => void;
  setChatModel: (id: string) => void;
  toggleChatAgent: (name: string) => void;
  updateReview: (id: string, patch: Partial<PullRequest>) => void;
  updateProcess: (id: string, patch: Partial<ProcessInfo>) => void;
}

// Derived from the gate registry so adding a gate can never drift from routing.
const GATE_IDS: GateId[] = GATES.map((g) => g.id);

// The chat keeps a rolling window of the last 40 messages in view and in context.
const CHAT_WINDOW = 40;

// Every page keeps its own rolling window of the last 40 stream messages.
const STREAM_WINDOW = 40;

/** Route a stream event to the gate it belongs to, so each page sees its own. */
function gateForModule(module?: string): GateId | undefined {
  const m = (module ?? '').toLowerCase();
  if (/well|mimir|memory|engram/.test(m)) return 'well';
  if (/smidja|session|trace|phase/.test(m)) return 'sessions';
  if (/forge|gungnir|eindri|skill/.test(m)) return 'forge';
  if (/rune|ledger|audit/.test(m)) return 'runes';
  if (/cron|nornir/.test(m)) return 'cron';
  if (/review|glitnir|pr\b/.test(m)) return 'reviews';
  if (/process|valhalla|daemon/.test(m)) return 'processes';
  return undefined;
}

export function gateFromHash(): GateId {
  // A gate may carry a room after it (#/house/skills): the gate is the first segment.
  const raw = window.location.hash.replace(/^#\/?/, '').split('/')[0];
  return (GATE_IDS as string[]).includes(raw) ? (raw as GateId) : 'fleet';
}

/** Honest empty state — live mode fills from the gate API; nothing is invented. */
function emptyState() {
  return {
    agents: [] as YmirState['agents'],
    agentsStatus: 'loading' as AgentsStatus,
    a2a: { messages: [], recorded: 0 } as A2ATraffic,
    doors: { apps: [], agents: [], apps_up: 0, agents_seated: 0 } as Doors,
    usage: null,
    tasks: [] as YmirState['tasks'],
    runes: [] as YmirState['runes'],
    streams: { all: [] } as YmirState['streams'],
    recall: [] as YmirState['recall'],
    processes: [] as YmirState['processes'],
    reviews: null as YmirState['reviews'],
    reviewsScope: readReviewsScope(),
    // Skrymir's root is the WHOLE home (plan 275 item 21); folders load on open.
    files: { name: 'ymirhome', type: 'dir', path: '', children: [] } as YmirState['files'],
    chat: [] as YmirState['chat'],
    skills: [] as YmirState['skills'],
  };
}

function loadTenantColors(): Record<string, string> {
  try {
    return JSON.parse(localStorage.getItem('ymir.tenant-colors') ?? '{}') as Record<string, string>;
  } catch {
    return {};
  }
}

function loadCompany(): { companyName: string; companyHouse: DomainId } {
  try {
    return {
      companyName: localStorage.getItem('ymir.company.name') ?? 'WayOf',
      companyHouse: (localStorage.getItem('ymir.company.domain') as DomainId) ?? 'ymirlabs',
    };
  } catch {
    return { companyName: 'WayOf', companyHouse: 'ymirlabs' };
  }
}

function realmTintOf(state: Pick<YmirState, 'session' | 'realm' | 'tenantColors'>): string | undefined {
  return (
    state.tenantColors[state.realm] ??
    state.session?.tenants.find((t) => t.realm === state.realm)?.tint
  );
}

const initialSession = loadSession();

function initialRealm(_session: Session | null): RealmId {
  // One runtime (plan 275): a single workspace. The stored mode and the tenant
  // grants are no longer a switch — every session serves the one active workspace.
  return DEFAULT_REALM;
}

/** plan 401: the Glitnir board's scope survives a reload. */
const REVIEWS_SCOPE_KEY = 'glitnir.scope';
function readReviewsScope(): ReviewsScope {
  try { return localStorage.getItem(REVIEWS_SCOPE_KEY) === 'all' ? 'all' : 'watched'; } catch { return 'watched'; }
}

export const useYmir = create<YmirState>((set, get) => ({
  session: initialSession,
  realm: initialRealm(initialSession),
  gate: gateFromHash(),
  density: 'comfortable',
  ...loadAccent(),
  tenantColors: loadTenantColors(),
  streamHeight: loadStreamHeight(),
  ...loadCompany(),
  streamPaused: false,
  query: '',
  traceability: 0.984,
  live: null,
  runtime: null,
  calendar: null,
  cron: null,
  cronSeats: null,
  cronError: null,
  mimir: null,
  smidjaDb: 'absent',
  realms: DEFAULT_WORKSPACES,
  smidjaSessions: [],
  smidjaStats: null,
  smidjaDecisions: [],
  selectedSession: null,
  sessionDetail: null,
  chatSessions: [],
  chatSession: 'default',
  chatModels: [],
  chatModel: '',
  chatAgents: [],
  chatPending: false,
  ...emptyState(),

  loadLive: async () => {
    // Smíðja loads on its own track so a slow endpoint never holds its gates hostage.
    void get().refreshSmidja();
    // The reckoning likewise: a slow reviews/usage leg must not blank the calendar.
    void get().refreshCalendar();
    try {
      // An endpoint that answers with {error} has FAILED: keep the last good value
      // rather than handing the panel a shape it cannot read.
      const ok = <T,>(x: T | null | undefined, prev: T): T =>
        x && !(x as unknown as { error?: unknown }).error ? (x as T) : prev;
      // TWO BATCHES, on purpose (2026-11-14). Everything used to wait on the
      // SLOWEST endpoint — `reviews` shells lint + compliance with a 60 s cap — so
      // the file tree, the runtime page and every board sat blank for a minute
      // after a session was seated. The FAST group paints first; the slow group
      // (usage · reviews · the well) arrives when it can. The a2a board and the
      // doors joined the fast group when the fleet page told the truth.
      const [agentsResult, a2a, tasks, runes, processes, files, runtime, cron, cronSeats, mimir, skills, doors] =
        await Promise.all([
          // Each call degrades on its own — one bad endpoint must not blank the app.
          // The roster is special: an empty board has four causes, so this call
          // returns the rows AND the one honest word for why they are what they are.
          (async (): Promise<[AgentCard[], AgentsStatus]> => {
            try {
              return [await gateApi.agents(), 'live'];
            } catch (error) {
              return [get().agents, agentsFailureStatus(error)];
            }
          })(),
          gateApi.a2aMessages().then((v) => ok(v, get().a2a)).catch(() => get().a2a),
          gateApi.tasks().then((v) => ok(v, get().tasks)).catch(() => get().tasks),
          gateApi.runes().then((v) => ok(v, get().runes)).catch(() => get().runes),
          gateApi.processes().then((v) => ok(v, get().processes)).catch(() => get().processes),
          gateApi.files().then((v) => ok(v, get().files)).catch(() => get().files),
          gateApi.runtime().then((v) => ok(v, get().runtime)).catch(() => get().runtime),
          gateApi.cron()
            .then((v) => {
              set({ cronError: null });
              return ok(v, get().cron);
            })
            .catch((error: unknown) => {
              set({ cronError: cronFailure(error) });
              return get().cron;
            }),
          gateApi.cronSeats().then((v) => ok(v, get().cronSeats ?? [])).catch(() => get().cronSeats ?? []),
          gateApi.mimirHealth().catch(() => null),
          gateApi.skills().then((v) => ok(v, get().skills)).catch(() => get().skills),
          gateApi.doors().then((v) => ok(v, get().doors)).catch(() => get().doors),
        ]);
      const [agents, agentsStatus] = agentsResult;
      set({ agents, agentsStatus, a2a, doors, tasks, runes, processes, files, runtime, cron, cronSeats, mimir, skills, live: true });

      const [usage, reviews, recall] = await Promise.all([
        gateApi.usage().then((v) => ok(v, get().usage)).catch(() => get().usage),
        gateApi.reviews(get().reviewsScope).then((v) => ok(v, get().reviews)).catch(() => get().reviews),
        gateApi.well('').then((v) => ok(v, get().recall)).catch(() => get().recall),
      ]);
      set({ usage, reviews, recall });
    } catch {
      // Gate API unreachable — stay on the last good data and mark it.
      set((s) => ({
        live: false,
        agentsStatus: s.agentsStatus === 'loading' ? 'offline' : s.agentsStatus,
      }));
    }
  },

  // The board's hand: start and stop are the SAME script the session runs, and
  // the answer it returns is the scheduler's own word, never the board's guess.
  startCron: async () => {
    try {
      set({ cron: (await gateApi.cronStart()) as CronInfo, cronError: null });
    } catch (error) {
      set({ cronError: cronFailure(error) });
    }
  },
  stopCron: async () => {
    try {
      set({ cron: (await gateApi.cronStop()) as CronInfo, cronError: null });
    } catch (error) {
      set({ cronError: cronFailure(error) });
    }
  },

  refreshAgents: async () => {
    try {
      const agents = await gateApi.agents();
      set({ agents, agentsStatus: 'live' });
    } catch (error) {
      set({ agentsStatus: agentsFailureStatus(error) });
    }
  },
  refreshA2A: async () => {
    try {
      set({ a2a: await gateApi.a2aMessages() });
    } catch {
      // the panel keeps the last words it read; a dark door never blanks the stream
    }
  },
  refreshDoors: async () => {
    try {
      set({ doors: await gateApi.doors() });
    } catch {
      // the last door we saw is still a door; a dark gate never blanks the list
    }
  },
  refreshReviews: async () => {
    // The board must show a PR that opened since the page loaded (2026-09-24
    // audit): refresh the Glitnir cards on a gentle 30s beat. The server memo
    // (60s) caps the gh read, so this is one cheap round-trip, never a throng.
    const scope = get().reviewsScope;
    const info = await gateApi.reviews(scope).catch(() => undefined);
    // a slow answer for the scope he just left never paints over the one he chose
    if (info && get().reviewsScope === scope) set({ reviews: info, live: true });
  },
  setReviewsScope: async (scope) => {
    try { localStorage.setItem(REVIEWS_SCOPE_KEY, scope); } catch { /* private mode: the choice lives for the session */ }
    set({ reviewsScope: scope });
    await get().refreshReviews();
  },
  refreshWell: async () => {
    // The well had no beat of its own (plan 369 item 3): it was read ONCE, at boot. A first read
    // that met the bridge while it was still warming (or the gate mid-restart) left `recall`
    // empty, and the Well page said COLD until the page was reloaded, though the bridge was up.
    const [mimir, recall] = await Promise.all([
      gateApi.mimirHealth().catch(() => undefined),
      gateApi.well('').catch(() => undefined),
    ]);
    const patch: Partial<YmirState> = {};
    if (mimir) patch.mimir = mimir;
    if (Array.isArray(recall)) patch.recall = recall;
    if (Object.keys(patch).length) set(patch);
  },
  refreshSmidja: async () => {
    try {
      const [health, sessions, stats, decisions] = await Promise.all([
        gateApi.smidjaHealth().catch(() => ({ db: 'absent', sessions: 0 })),
        gateApi.smidjaSessions().catch(() => []),
        gateApi.smidjaStats().catch(() => null),
        gateApi.smidjaDecisions().catch(() => ({ total_failed: 0, decisions: [] })),
      ]);
      set({
        smidjaDb: health.db,
        smidjaSessions: sessions,
        smidjaStats: stats,
        smidjaDecisions: decisions.decisions,
        live: true,
      });
    } catch {
      // keep the last good data
    }
  },
  refreshCalendar: async () => {
    try {
      const calendar = await gateApi.calendar();
      set({ calendar, live: true });
    } catch {
      // keep the last good reckoning — a gate that cannot answer is not an empty day
    }
  },

  refreshRuntime: async () => {
    try {
      const runtime = await gateApi.runtime();
      set({ runtime });
    } catch {
      /* keep the last good reading */
    }
  },

  setSelectedSession: (id) => set({ selectedSession: id, sessionDetail: null }),
  loadSessionDetail: async (id) => {
    try {
      const detail = await gateApi.smidjaSession(id);
      set({ sessionDetail: detail, selectedSession: id });
    } catch {
      set({ sessionDetail: null });
    }
  },

  establishSession: (login) => {
    // The gate already decided; this only shapes what the UI renders.
    const realms = get().realms;
    const session = sessionFor(login, realms);
    saveSession(session);
    const realm = initialRealm(session);
    document.documentElement.dataset.realm = realm;
    const { accentId, customAccent, tenantColors } = get();
    applyAccent(
      accentId,
      customAccent,
      tenantColors[realm] ?? session.tenants.find((x) => x.realm === realm)?.tint,
    );
    set({ session, realm, ...emptyState() });
    // The realm list is the operator's own registry in the home: read it now.
    void get().loadRealms();
    void get().loadLive();
  },

  /** Read the realms this home holds and re-shape the seat around them. The
   *  shipped pair stands until the gate answers; an answer that carries none
   *  leaves it standing (a registry that cannot be read is not an empty home). */
  loadRealms: async () => {
    let realms: RealmDef[] = get().realms;
    try {
      const rows = await gateApi.workspaces();
      realms = realmsFromRegistry(rows);
    } catch {
      return;
    }
    const { session, realm } = get();
    const next = realms.some((r) => r.id === realm) ? realm : realms[0].id;
    const rebuilt = session ? { ...session, tenants: sessionFor(session.user.login, realms).tenants } : session;
    if (rebuilt) saveSession(rebuilt);
    set({ realms, session: rebuilt, realm: next });
  },

  provision: (input) => {
    const realms = get().realms;
    const session = provisionWorkspace(input, realms);
    saveSession(session);
    const slug = input.name.toLowerCase().replace(/[^a-z0-9-]+/g, '-').replace(/(^-|-$)/g, '');
    const realm = session.tenants.find((t) => t.realm === slug)?.realm ?? session.tenants[0]?.realm ?? 'work';
    document.documentElement.dataset.realm = realm;
    const { accentId, customAccent, tenantColors } = get();
    applyAccent(
      accentId,
      customAccent,
      tenantColors[realm] ?? session.tenants.find((t) => t.realm === realm)?.tint,
    );
    set({ session, realm, ...emptyState() });
    void get().loadLive();
  },

  // No signOut: the halls are local and there is no session to end (plan 275
  // item 30). `clearSession` still exists in services/auth.ts for a machine that
  // wants a clean seat; nothing in the UI offers it any more.

  setRealm: (realm) => {
    // Single tenant: switch freely between workspaces (work | personal | …).
    try {
      localStorage.setItem('ymir.workspace', realm);
      document.documentElement.dataset.realm = realm;
    } catch {
      /* ignore */
    }
    const { accentId, customAccent, tenantColors } = get();
    applyAccent(accentId, customAccent, tenantColors[realm] ?? realmDef(realm).tint);
    set({ realm, ...emptyState() });
    void get().loadLive();
  },

  setGate: (gate) =>
    set(() => {
      if (window.location.hash.replace(/^#\/?/, '').split('/')[0] !== gate) {
        window.location.hash = `#/${gate}`;
      }
      return { gate };
    }),

  setDensity: (density) => set({ density }),

  setAccent: (accentId) => {
    const { customAccent } = get();
    try {
      localStorage.setItem('ymir.accent', accentId);
    } catch {
      /* ignore */
    }
    applyAccent(accentId, customAccent, realmTintOf(get()));
    set({ accentId });
  },

  setCustomAccent: (hex) => {
    try {
      localStorage.setItem('ymir.accent', 'custom');
      localStorage.setItem('ymir.accent.custom', hex);
    } catch {
      /* ignore */
    }
    applyAccent('custom', hex);
    set({ accentId: 'custom', customAccent: hex });
  },

  setCompanyName: (name) => {
    try {
      localStorage.setItem('ymir.company.name', name);
    } catch {
      /* ignore */
    }
    set({ companyName: name });
  },

  setCompanyHouse: (house) => {
    try {
      localStorage.setItem('ymir.company.domain', house);
    } catch {
      /* ignore */
    }
    set({ companyHouse: house });
  },

  setStreamHeight: (height) => {
    const clamped = Math.min(streamMax(), Math.max(STREAM_MIN, Math.round(height)));
    try {
      localStorage.setItem('ymir.stream-height', String(clamped));
    } catch {
      /* ignore */
    }
    set({ streamHeight: clamped });
  },

  addAgent: (agent) => set((s) => ({ agents: [...s.agents, agent] })),
  updateAgent: (id, patch) =>
    set((s) => ({ agents: s.agents.map((a) => (a.id === id ? { ...a, ...patch } : a)) })),
  addSkill: (skill) => set((s) => ({ skills: [skill, ...s.skills] })),
  updateSkill: (id, patch) =>
    set((s) => ({ skills: s.skills.map((k) => (k.id === id ? { ...k, ...patch } : k)) })),

  toggleStream: () => set((s) => ({ streamPaused: !s.streamPaused })),
  setQuery: (query) => set({ query }),

  pushStream: (event) =>
    set((s) => {
      const g = event.gate ?? gateForModule(event.module) ?? s.gate;
      const tagged = { ...event, gate: g };
      const base = s.streams ?? {};
      const cur = base[g] ?? [];
      const all = base.all ?? [];
      return {
        streams: {
          ...base,
          [g]: [tagged, ...cur].slice(0, STREAM_WINDOW),
          all: [tagged, ...all].slice(0, STREAM_WINDOW),
        },
      };
    }),
  pushChat: (message) =>
    set((s) => ({ chat: [...s.chat, message].slice(-CHAT_WINDOW) })),

  sendChat: (body) => {
    const text = body.trim();
    if (!text) return;
    const { chatSession, chatModel, chatAgents } = get();
    get().pushChat({ id: `u-${Date.now()}`, from: 'user', body: text, ts: new Date().toISOString() });
    const pendingId = `k-${Date.now()}`;
    get().pushChat({
      id: pendingId,
      from: 'kaia', // the stored role of every row already written; the UI names it Völundr
      body: '',
      ts: new Date().toISOString(),
      thinking: true,
    });
    set({ chatPending: true });

    const finish = (patch: Partial<ChatMessage>) =>
      set((s) => ({
        chat: s.chat.map((m) => (m.id === pendingId ? { ...m, thinking: false, ...patch } : m)),
        chatPending: false,
      }));
    const refreshSessions = () => {
        void gateApi.chatSessions().then((rows) => set({ chatSessions: rows })).catch(() => {});
    };

    void gateApi
      .chat(text, {
        session: chatSession,
        model: chatModel || undefined,
        agents: chatAgents.length ? chatAgents : undefined,
      })
      .then(({ reply }) => finish(reply))
      .catch(() =>
        finish({
          body: 'The bridge did not answer. Check the gate API (npm run api) and Bifrost (bin/bridge/bifrost-bridge.sh).',
          error: true,
        }),
      )
      .finally(refreshSessions);
  },

  loadChat: async () => {
    try {
      const [history, sessions, models] = await Promise.all([
        gateApi.chatHistory(get().chatSession).catch(() => [] as ChatMessage[]),
        gateApi.chatSessions().catch(() => [] as ChatSession[]),
        gateApi.chatModels().catch(() => [] as ChatModel[]),
      ]);
      set({ chat: history.slice(-CHAT_WINDOW), chatSessions: sessions, chatModels: models });
    } catch {
      /* stay on the seeded thread */
    }
  },
  newChat: () => {
    const id = `chat-${Date.now().toString(36)}`;
    set((s) => ({
      chatSession: id,
      chat: [],
      chatPending: false,
      chatSessions: [{ id, messages: 0, updated_at: new Date().toISOString() }, ...s.chatSessions],
    }));
  },
  switchChat: (id) => {
    set({ chatSession: id, chat: [], chatPending: false });
    void gateApi
      .chatHistory(id)
      .then((history) => set({ chat: history.slice(-CHAT_WINDOW) }))
      .catch(() => {});
  },
  deleteChat: (id) => {
    void gateApi
      .deleteChatSession(id)
      .catch(() => {})
      .finally(() => {
        const rest = get().chatSessions.filter((x) => x.id !== id);
        set({ chatSessions: rest });
        if (get().chatSession === id) get().switchChat(rest[0]?.id ?? 'default');
      });
  },
  setChatModel: (id) => set({ chatModel: id }),
  toggleChatAgent: (name) =>
    set((s) => ({
      chatAgents: s.chatAgents.includes(name)
        ? s.chatAgents.filter((a) => a !== name)
        : [...s.chatAgents, name],
    })),
  updateReview: (id, patch) =>
    set((s) => ({
      reviews: s.reviews
        ? { ...s.reviews, cards: s.reviews.cards.map((r) => (r.id === id ? { ...r, ...patch } : r)) }
        : s.reviews,
    })),
  updateProcess: (id, patch) =>
    set((s) => ({ processes: s.processes.map((p) => (p.id === id ? { ...p, ...patch } : p)) })),
}));

// Apply the saved accent before first paint.
{
  const a = loadAccent();
  applyAccent(a.accentId, a.customAccent, realmTintOf(useYmir.getState()));
}

  // A persisted session boots straight into live mode.
if (initialSession) {
  // Its realm list is the home's, not a stale copy: read it before the first paint
  // wherever the gate answers, and let the shipped pair stand where it does not.
  void useYmir.getState().loadRealms();
  void useYmir.getState().loadLive();
}

export const currentRealmDef = () => {
  const { realm, realms } = useYmir.getState();
  return realms.find((r) => r.id === realm) ?? realmDef(realm);
};
