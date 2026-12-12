import { useEffect, useMemo, useState } from 'react';
import type { HouseTab } from './house/api';
import '../styles/house.css';

/**
 * The House gate (plan 259 §15.9, track C — extending the house): a view and actions over what the
 * house already has — the skill shelves, the seat render, the pi extensions, the record doors, the
 * harness install roads, the home.
 *
 * A TAB IS A FILE. Every tab is one module under src/gates/house/ that exports `tab`; the gate finds
 * them with import.meta.glob, so two branches that each add a tab add two files and never touch a list.
 * The server side is the same shape (apps/hlidskjalf/server/house/rooms/).
 */
const MODULES = import.meta.glob<{ tab?: HouseTab }>('./house/*.tsx', { eager: true });

export const HOUSE_TABS: HouseTab[] = Object.values(MODULES)
  .map((m) => m.tab)
  .filter((t): t is HouseTab => Boolean(t))
  .sort((a, b) => a.order - b.order || a.label.localeCompare(b.label));

function tabFromHash(): string {
  return window.location.hash.replace(/^#\/?/, '').split('/')[1] ?? '';
}

export function House() {
  const [id, setId] = useState(() => tabFromHash() || HOUSE_TABS[0]?.id || '');
  useEffect(() => {
    const onHash = () => {
      const t = tabFromHash();
      if (t) setId(t);
    };
    window.addEventListener('hashchange', onHash);
    return () => window.removeEventListener('hashchange', onHash);
  }, []);
  const active = useMemo(() => HOUSE_TABS.find((t) => t.id === id) ?? HOUSE_TABS[0], [id]);
  const open = (t: string) => {
    setId(t);
    if (tabFromHash() !== t) window.location.hash = `#/house/${t}`;
  };
  const Active = active?.Component;

  return (
    <div className="house-gate">
      <div className="stage-head">
        <div>
          <h1 className="stage-title">House</h1>
          <p className="stage-deck">Extend the house · every change goes through the road that already exists</p>
        </div>
        <div className="stream-tabs" role="tablist" aria-label="House rooms">
          {HOUSE_TABS.map((t) => (
            <button
              key={t.id}
              role="tab"
              className="stream-tab"
              aria-pressed={active?.id === t.id}
              aria-selected={active?.id === t.id}
              onClick={() => open(t.id)}
            >
              <span aria-hidden="true">{t.glyph}</span> {t.label}
            </button>
          ))}
        </div>
      </div>
      {Active ? <Active /> : <div className="empty">No room is built yet.</div>}
    </div>
  );
}
