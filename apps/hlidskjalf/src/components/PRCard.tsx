import type { PullRequest } from '../types';
import { StatusChip } from './Status';
import { RuneTag } from './RuneTag';
import { useUI } from '../state/ui';
import { useYmir } from '../state/store';

const STATE_META: Record<
  PullRequest['state'],
  { label: string; tone: 'ok' | 'warn' | 'danger' | 'info'; glyph: string }
> = {
  open: { label: 'OPEN', tone: 'info', glyph: 'ᛟ' },
  draft: { label: 'DRAFT', tone: 'warn', glyph: 'ᚦ' },
  changes: { label: 'CHANGES REQUESTED', tone: 'warn', glyph: 'ᚱ' },
  approved: { label: 'APPROVED', tone: 'ok', glyph: 'ᛉ' },
  merged: { label: 'MERGED', tone: 'ok', glyph: 'ᛗ' },
};

export function PRCard({ pr }: { pr: PullRequest }) {
  const state = STATE_META[pr.state];
  const { openModal, toast } = useUI();
  const updateReview = useYmir((s) => s.updateReview);
  const pushStream = useYmir((s) => s.pushStream);

  const frozen = pr.state === 'approved' || pr.state === 'merged';
  const failing = pr.checks.some((c) => c.state === 'down');

  function emit(kind: 'rune' | 'ratatoskr', message: string) {
    pushStream({
      id: `pr-${pr.id}-${Date.now()}`,
      ts: new Date().toISOString(),
      kind,
      from: 'Glitnir',
      to: 'Mjollnir',
      state: kind === 'ratatoskr' ? 'COMPLETED' : undefined,
      module: 'glitnir',
      message,
      checksum: Math.random().toString(16).slice(2, 8),
    });
  }

  function seal() {
    openModal({
      variant: 'confirm',
      tone: failing ? 'warn' : 'ok',
      glyph: 'ᛉ',
      title: `Seal PR #${pr.number}?`,
      body: failing
        ? 'CI is failing on at least one rune. The Allfather may still seal — human judgement overrides the gate — but Mjollnir will not force-merge.'
        : 'A rune seals every approval. Mjollnir strikes and returns, but never force-merges without the Allfather.',
      confirmLabel: 'Seal — approve',
      onSubmit: () => {
        updateReview(pr.id, {
          state: 'approved',
          checklist: pr.checklist.map((c) => ({ ...c, done: true })),
        });
        emit('rune', `pr.sealed #${pr.number} — Allfather approved`);
        toast({ kind: 'ok', title: `PR #${pr.number} sealed`, body: 'Observed into the well; rune carved.' });
      },
    });
  }

  function requestChanges() {
    openModal({
      variant: 'form',
      tone: 'warn',
      glyph: 'ᚱ',
      title: `Request changes on #${pr.number}`,
      body: 'The review is returned to the smith with your note.',
      confirmLabel: 'Request changes',
      fields: [{ name: 'note', label: 'Review note', type: 'textarea', placeholder: 'What must change?' }],
      onSubmit: (values) => {
        updateReview(pr.id, { state: 'changes' });
        emit('ratatoskr', `pr.changes #${pr.number} — ${values.note || 'changes requested'}`);
        toast({ kind: 'warn', title: `Changes requested on #${pr.number}`, body: values.note || undefined });
      },
    });
  }

  function viewDiff() {
    openModal({
      variant: 'info',
      tone: 'info',
      glyph: 'ᛞ',
      title: `PR #${pr.number} — ${pr.repo}`,
      body: pr.title,
      content: [
        `diff is not available from the read-only gate.`,
        ``,
        `repo     ${pr.repo}`,
        `author   @${pr.author}`,
        pr.issue ? `closes   ${pr.issue}` : '',
        `changes  +${pr.additions} −${pr.deletions}`,
        `checks   ${pr.checks.map((c) => `${c.name}:${c.state}`).join('  ')}`,
        ``,
        `The diff lives in GitHub — open the pull request there.`,
      ]
        .filter(Boolean)
        .join('\n'),
    });
  }

  return (
    <article className="pr-card">
      <div className="row-between">
        <div className="row grow" style={{ minWidth: 0 }}>
          <span className="pr-num">#{pr.number}</span>
          <span className="pr-title truncate">{pr.title}</span>
        </div>
        <span className={`status status-${state.tone}`}>
          <span className="dot" aria-hidden="true">{state.glyph}</span>
          {state.label}
        </span>
      </div>

      <div className="row" style={{ gap: 'var(--ymir-space-3)', flexWrap: 'wrap' }}>
        {pr.projectName && pr.number > 0 ? <RuneTag label={pr.projectName} glyph="ᛥ" color="var(--realm-tint)" /> : null}
        <RuneTag label={pr.repo} glyph="ᚱ" color="var(--ymir-cyan-1)" />
        <span className="mono muted" style={{ fontSize: 11 }}>@{pr.author}</span>
        {pr.issue ? <span className="mono muted" style={{ fontSize: 11 }}>closes {pr.issue}</span> : null}
        <span className="pr-diff">
          <span className="add">+{pr.additions}</span>{' '}
          <span className="del">−{pr.deletions}</span>
        </span>
      </div>

      <div className="check-row">
        <span className="eyebrow">CI</span>
        {pr.checks.map((c) => (
          <StatusChip key={c.name} status={c.state} />
        ))}
      </div>

      <div className="checklist">
        {pr.checklist.map((item) => (
          <div key={item.label} className={`check-item ${item.done ? 'done' : ''}`}>
            <span className="box" aria-hidden="true">{item.done ? '✓' : ''}</span>
            <span>{item.label}</span>
          </div>
        ))}
      </div>

      <div className="pr-actions">
        <button className="btn btn-seal" onClick={seal} disabled={frozen}>
          <span aria-hidden="true">ᛉ</span> {pr.state === 'approved' ? 'Sealed' : 'Seal — approve'}
        </button>
        <button className="btn" onClick={requestChanges} disabled={frozen}>
          Request changes
        </button>
        {pr.url ? (
          <a className="btn" href={`${pr.url}/files`} target="_blank" rel="noreferrer" title="Opens the pull request's changes on GitHub">
            View diff on GitHub
          </a>
        ) : (
          <button className="btn" onClick={viewDiff}>
            View diff
          </button>
        )}
      </div>
    </article>
  );
}
