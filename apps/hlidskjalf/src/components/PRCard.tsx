import { useState } from 'react';
import type { PullRequest } from '../types';
import { gateApi } from '../services/api';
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
  const refreshReviews = useYmir((s) => s.refreshReviews);
  const [busy, setBusy] = useState<'' | 'seal' | 'comment'>('');

  // plan 401: the lint card is Ymir's own gate, not a pull request — nothing to merge or comment on
  const isPr = pr.number > 0 && Boolean(pr.head) && pr.repo.includes('/');
  const merged = pr.state === 'merged';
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

  async function doSeal() {
    setBusy('seal');
    try {
      const r = await gateApi.sealPr({ repo: pr.repo, number: pr.number, head: pr.head as string });
      if (r.ok) {
        updateReview(pr.id, { state: 'merged', checklist: pr.checklist.map((c) => ({ ...c, done: true })) });
        emit('rune', `pr.merged ${pr.repo}#${pr.number} — sealed by the operator → ${(r.mergeCommit ?? '').slice(0, 12)}`);
        toast({ kind: 'ok', title: `#${pr.number} merged`, body: `${pr.repo} · ${r.method ?? ''} → ${(r.mergeCommit ?? '').slice(0, 12)} · rune carved` });
        void refreshReviews();
      } else {
        toast({
          kind: 'warn',
          title: `#${pr.number} not merged — ${r.condition ?? 'refused'}`,
          body: `${r.detail ?? ''}${r.retry ? ' · try again in a moment' : ''}`,
        });
      }
    } catch (e) {
      toast({ kind: 'warn', title: `#${pr.number} not merged`, body: e instanceof Error ? e.message : String(e) });
    } finally {
      setBusy('');
    }
  }

  function seal() {
    openModal({
      variant: 'confirm',
      tone: 'ok',
      glyph: 'ᛉ',
      title: `Merge ${pr.repo} #${pr.number}?`,
      body:
        `This merges the pull request on GitHub now, at the head you are looking at (${(pr.head ?? '').slice(0, 7)}). ` +
        'It is checked again at the instant of the merge — every check green, mergeable, no hold, the head unchanged — and refused, with the reason, if any of that fails. Never forced. A rune is carved.',
      confirmLabel: 'Merge now',
      onSubmit: () => void doSeal(),
    });
  }

  function requestChanges() {
    openModal({
      variant: 'form',
      tone: 'warn',
      glyph: 'ᚱ',
      title: `Request changes on #${pr.number}`,
      body: 'Your note is posted as a comment on the pull request, where its author will see it.',
      confirmLabel: 'Post the note',
      fields: [{ name: 'note', label: 'What must change?', type: 'textarea', placeholder: 'What must change?' }],
      onSubmit: (values) => {
        const note = (values.note ?? '').trim();
        if (!note) {
          toast({ kind: 'warn', title: 'Nothing posted', body: 'Write what must change first.' });
          return;
        }
        setBusy('comment');
        void gateApi
          .commentPr({ repo: pr.repo, number: pr.number, note })
          .then((r) => {
            if (r.ok) {
              updateReview(pr.id, { state: 'changes' });
              emit('ratatoskr', `pr.changes ${pr.repo}#${pr.number} — ${note.slice(0, 80)}`);
              toast({ kind: 'warn', title: `Changes requested on #${pr.number}`, body: 'Posted on the pull request.' });
            } else {
              toast({ kind: 'warn', title: `Note not posted on #${pr.number}`, body: r.detail });
            }
          })
          .catch((e) => toast({ kind: 'warn', title: `Note not posted on #${pr.number}`, body: e instanceof Error ? e.message : String(e) }))
          .finally(() => setBusy(''));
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

      {isPr ? (
        <div className="pr-actions">
          <button
            className="btn btn-seal"
            onClick={seal}
            disabled={merged || failing || busy !== ''}
            title={failing ? 'A check is failing — it cannot be merged until it is green' : 'Merge this pull request on GitHub now'}
          >
            <span aria-hidden="true">ᛉ</span> {merged ? 'Merged' : busy === 'seal' ? 'Merging…' : failing ? 'CI failing' : 'Seal — merge'}
          </button>
          <button className="btn" onClick={requestChanges} disabled={merged || busy !== ''}>
            {busy === 'comment' ? 'Posting…' : 'Request changes'}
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
      ) : (
        <p className="muted" style={{ fontSize: 12, margin: 0 }}>
          {pr.number === 0 ? 'Ymir’s own lint and compliance gate — not a pull request, nothing to merge.' : 'No head was read for this card — reload to merge it.'}
        </p>
      )}
    </article>
  );
}
