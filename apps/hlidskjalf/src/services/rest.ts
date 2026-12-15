/**
 * rest — the window rests when nobody is looking (plan 428 phase 2).
 *
 * Two answers from one watch:
 *   away — the window is hidden or unfocused: polls run six times slower and the stream lands every 5 s.
 *   rest — away, or untouched for 30 s: decoration stops (the hearth and the endless CSS animations),
 *          so an idle view repaints only when its data changes.
 * The rest answer is worn on <html data-ymir-rest>, where the stylesheet and the shared hearth read it.
 */

export const IDLE_MS = 30_000;
export const AWAY_FACTOR = 6;
export const BATCH_MS = 500;
export const AWAY_BATCH_MS = 5_000;
export const BATCH_CAP = 200;

export interface Seen { hidden: boolean; focused: boolean; idleMs: number }
export interface Rest { hidden: boolean; away: boolean; rest: boolean }

export function restState({ hidden, focused, idleMs }: Seen): Rest {
  const away = hidden || !focused;
  return { hidden, away, rest: away || idleMs >= IDLE_MS };
}

const listeners = new Set<(r: Rest) => void>();
let state: Rest = { hidden: false, away: false, rest: false };
let watching = false;
let lastInput = 0;
let idleTimer: ReturnType<typeof setTimeout> | undefined;

function look(): void {
  const next = restState({
    hidden: document.visibilityState === 'hidden',
    focused: document.hasFocus(),
    idleMs: Date.now() - lastInput,
  });
  clearTimeout(idleTimer);
  if (!next.rest) idleTimer = setTimeout(look, IDLE_MS - (Date.now() - lastInput));
  if (next.hidden === state.hidden && next.away === state.away && next.rest === state.rest) return;
  state = next;
  document.documentElement.toggleAttribute('data-ymir-rest', next.rest);
  listeners.forEach((fn) => fn(next));
}

function watch(): void {
  if (watching || typeof document === 'undefined') return;
  watching = true;
  lastInput = Date.now();
  const touched = () => {
    lastInput = Date.now();
    if (state.rest) look();
  };
  for (const name of ['pointermove', 'pointerdown', 'keydown', 'wheel', 'touchstart']) {
    window.addEventListener(name, touched, { passive: true, capture: true });
  }
  document.addEventListener('visibilitychange', look);
  window.addEventListener('focus', () => { lastInput = Date.now(); look(); });
  window.addEventListener('blur', look);
  look();
}

export function onRestChange(fn: (r: Rest) => void): () => void {
  watch();
  listeners.add(fn);
  return () => { listeners.delete(fn); };
}

/** Whether a beat of `everyMs` is owed, `sinceMs` after the last one. */
export function beatDue(r: Rest, sinceMs: number, everyMs: number): boolean {
  if (r.hidden) return false;
  // Half a beat of slack: timers fire a little early or late, and a beat must not be skipped for it.
  return sinceMs >= (r.away ? everyMs * AWAY_FACTOR : everyMs) - everyMs / 2;
}

/** setInterval for a poll: silent while hidden, slow while away, caught up at once on return. Returns stop. */
export function restingInterval(fn: () => void, everyMs: number): () => void {
  let last = Date.now();
  const run = () => { last = Date.now(); fn(); };
  const off = onRestChange((r) => { if (!r.away && Date.now() - last >= everyMs) run(); });
  const id = setInterval(() => { if (beatDue(state, Date.now() - last, everyMs)) run(); }, everyMs);
  return () => { clearInterval(id); off(); };
}

/** Gather stream events so a burst costs one render; hidden windows hold the newest until they are seen. */
export function restingBatch<T>(deliver: (items: T[]) => void): { add: (item: T) => void; stop: () => void } {
  const held: T[] = [];
  let timer: ReturnType<typeof setTimeout> | undefined;
  const flush = () => {
    clearTimeout(timer);
    timer = undefined;
    if (held.length) deliver(held.splice(0));
  };
  const off = onRestChange((r) => { if (!r.away) flush(); });
  return {
    add(item) {
      held.push(item);
      if (held.length > BATCH_CAP) held.shift();
      if (timer === undefined && !state.hidden) timer = setTimeout(flush, state.away ? AWAY_BATCH_MS : BATCH_MS);
    },
    stop() { clearTimeout(timer); timer = undefined; held.length = 0; off(); },
  };
}
