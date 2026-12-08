import { useEffect, useMemo, useState } from 'react';
import { useYmir } from '../state/store';
import { PRCard } from '../components/PRCard';
import { MetricTile } from '../components/MetricTile';
import type { ReviewRepoRow } from '../types';

/**
 * Glitnir — Reviews (audited 2026-09-24; every project since plan 401, 2026-12-08).
 *
 * The cards come from `/api/reviews`: the open PRs of every project the registry
 * (`hodd/identity/projects.yaml`) marks watched — or every registry project — plus the
 * Brokk lint/compliance gate card (number 0, NOT a PR). Each repository is read on its
 * own and answers for itself, so a failed read is named, never counted as zero.
 * The tiles count REAL pull requests in the current selection only.
 */
const PROJECT_KEY = 'glitnir.project';
const ALL = '*';

function readProject(): string {
  try { return localStorage.getItem(PROJECT_KEY) || ALL; } catch { return ALL; }
}

function ago(iso?: string): string {
  if (!iso) return '';
  const s = Math.max(0, Math.round((Date.now() - Date.parse(iso)) / 1000));
  if (s < 60) return `${s}s ago`;
  if (s < 3600) return `${Math.round(s / 60)} min ago`;
  return `${Math.round(s / 3600)} h ago`;
}

export function Reviews() {
  const info = useYmir((s) => s.reviews);
  const scope = useYmir((s) => s.reviewsScope);
  const setScope = useYmir((s) => s.setReviewsScope);
  const [project, setProjectState] = useState<string>(readProject);
  const [switching, setSwitching] = useState(false);

  const cards = info?.cards ?? [];
  const repos: ReviewRepoRow[] = info?.repos ?? [];
  const projects = info?.projects ?? [];
  const watchedCount = projects.filter((p) => p.watch).length;
  const failed = repos.filter((r) => !r.ok);
  const busy = repos.filter((r) => r.ok && r.open > 0).sort((a, b) => b.open - a.open || a.name.localeCompare(b.name));
  const quiet = repos.filter((r) => r.ok && r.open === 0);
  const newestRead = repos.reduce<string | undefined>((m, r) => (!m || r.readAt > m ? r.readAt : m), undefined);

  function setProject(id: string) {
    setProjectState(id);
    try { localStorage.setItem(PROJECT_KEY, id); } catch { /* the choice lives for the session */ }
  }

  // a project that left the selection (scope changed, row unwatched) falls back to every project
  useEffect(() => {
    if (project !== ALL && repos.length && !repos.some((r) => r.project === project)) setProject(ALL);
  }, [project, repos]);

  async function chooseScope(next: 'watched' | 'all') {
    if (next === scope) return;
    setSwitching(true);
    try { await setScope(next); } finally { setSwitching(false); }
  }

  const shown = useMemo(() => {
    const real = cards
      .filter((c) => c.number > 0 && (project === ALL || c.project === project))
      .sort((a, b) => (b.updatedAt ?? '').localeCompare(a.updatedAt ?? ''));
    const gate = cards.filter((c) => c.number === 0 && (project === ALL || c.project === project));
    return { real, all: [...real, ...gate] };
  }, [cards, project]);

  const real = shown.real;
  const ghError = info?.ghError ? (info.ghError.length > 200 ? `${info.ghError.slice(0, 200)}…` : info.ghError) : '';
  const where = project === ALL ? `${repos.length} project${repos.length === 1 ? '' : 's'}` : (repos.find((r) => r.project === project)?.name ?? project);

  return (
    <>
      <div className="stage-head">
        <div>
          <h1 className="stage-title">Glitnir — Reviews</h1>
          <p className="stage-deck">
            Every project&apos;s pull requests in one hall · Human in the loop · Mjollnir never force-merges · a rune seals every approval
          </p>
        </div>
        <div className="stream-tabs" role="group" aria-label="Which projects to read">
          <button
            className="stream-tab"
            aria-pressed={scope === 'watched'}
            disabled={switching}
            onClick={() => void chooseScope('watched')}
            title="The projects the registry marks watched: your own repositories, plus any row with watch: true"
          >
            Watched{watchedCount ? ` (${watchedCount})` : ''}
          </button>
          <button
            className="stream-tab"
            aria-pressed={scope === 'all'}
            disabled={switching}
            onClick={() => void chooseScope('all')}
            title="Every repository the registry names, upstreams and organisations included"
          >
            Every project{projects.length ? ` (${projects.length})` : ''}
          </button>
        </div>
      </div>

      {ghError ? (
        <div className="muted" style={warnBox}>
          github read failed — {ghError}
        </div>
      ) : null}

      <div className="chip-row" role="group" aria-label="Filter by project" style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginBottom: 'var(--ymir-space-3)' }}>
        <button className={`chip ${project === ALL ? 'on' : ''}`} onClick={() => setProject(ALL)}>
          All projects · {cards.filter((c) => c.number > 0).length}
        </button>
        {busy.map((r) => (
          <button key={r.repo} className={`chip ${project === r.project ? 'on' : ''}`} onClick={() => setProject(r.project)} title={r.repo}>
            {r.name} · {r.open}
          </button>
        ))}
        {failed.map((r) => (
          <button
            key={r.repo}
            className={`chip ${project === r.project ? 'on' : ''}`}
            onClick={() => setProject(r.project)}
            title={`${r.repo}: ${r.error ?? 'read failed'}`}
            style={{ borderColor: 'var(--ymir-warn, #b45309)' }}
          >
            {r.name} · unread
          </button>
        ))}
      </div>

      {failed.length ? (
        <div className="muted" style={warnBox}>
          {failed.length} of {repos.length} repositor{repos.length === 1 ? 'y' : 'ies'} could not be read — their PRs are not in the counts:
          {failed.map((r) => (
            <div key={r.repo} className="mono" style={{ fontSize: 11, marginTop: 4 }}>
              {r.repo} — {r.error ?? 'read failed'}
            </div>
          ))}
        </div>
      ) : null}

      <div className="metric-grid" style={{ marginBottom: 'var(--ymir-space-3)' }}>
        <MetricTile label="Open PRs" value={real.length} delta={`across ${where}`} />
        <MetricTile label="Approved" value={real.filter((r) => r.state === 'approved').length} tone="var(--ymir-ok)" delta="ready to merge" />
        <MetricTile label="Changes requested" value={real.filter((r) => r.state === 'changes').length} tone="var(--ymir-warn)" delta="blocked" />
        <MetricTile label="CI failing" value={real.filter((r) => r.checks.some((c) => c.state === 'down')).length} tone="var(--ymir-danger)" delta="do not seal" />
      </div>

      <p className="muted" style={{ fontSize: 12, margin: '0 0 var(--ymir-space-4)' }}>
        {repos.length
          ? `Read ${repos.length - failed.length} of ${repos.length} repositories${newestRead ? ` · newest read ${ago(newestRead)}` : ''}${quiet.length ? ` · ${quiet.length} with nothing open` : ''}.`
          : info ? 'No repository was read.' : 'Reading the projects…'}{' '}
        A project missing here? Give its row in <span className="mono">hodd/identity/projects.yaml</span> a <span className="mono">git:</span> block, and <span className="mono">watch: true</span> to keep it in Watched.
      </p>

      <div className="gate-grid cols-2">
        {shown.all.map((pr) => (
          <PRCard key={pr.id} pr={pr} />
        ))}
        {real.length === 0 && info ? (
          <div className="panel">
            <div className="panel-body">
              <p className="muted">
                {failed.length && failed.length === repos.length
                  ? 'Nothing could be read, so nothing can be said to be open.'
                  : project === ALL
                    ? `No open pull requests in the ${scope === 'all' ? 'registry' : 'watched projects'}.`
                    : `No open pull requests in ${where}.`}
              </p>
            </div>
          </div>
        ) : null}
      </div>
    </>
  );
}

const warnBox = {
  marginBottom: 'var(--ymir-space-4)',
  padding: '8px 12px',
  fontSize: 12,
  border: '1px solid var(--ymir-warn, #b45309)',
  borderRadius: 8,
} as const;
