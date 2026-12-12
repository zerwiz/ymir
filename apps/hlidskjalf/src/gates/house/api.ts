import type { ComponentType } from 'react';
import { desktopHeaders } from '../../services/api';

/** A House tab: one file under src/gates/house/, found by the gate (import.meta.glob), never listed. */
export interface HouseTab {
  id: string;
  label: string;
  glyph: string;
  /** Lower comes first. */
  order: number;
  Component: ComponentType;
}

const BASE = (import.meta.env.VITE_API_URL as string | undefined) ?? '';

/** The gate's own refusal sentence, carried to the page instead of a bare status. */
async function said(res: Response): Promise<string> {
  try {
    const j = (await res.json()) as { error?: string };
    if (j.error) return j.error;
  } catch {
    /* not JSON */
  }
  return `${res.status} ${res.statusText}`;
}

export async function houseGet<T>(path: string, timeoutMs = 60_000): Promise<T> {
  const ctrl = new AbortController();
  const t = window.setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    const res = await fetch(`${BASE}/api/house${path}`, { credentials: 'include', headers: desktopHeaders(), signal: ctrl.signal });
    if (!res.ok) throw new Error(await said(res));
    return (await res.json()) as T;
  } catch (e) {
    if (ctrl.signal.aborted) throw new Error(`the gate did not answer in ${Math.round(timeoutMs / 1000)} s (is this machine overloaded?)`);
    throw e;
  } finally {
    window.clearTimeout(t);
  }
}

/** An action. The answer is returned even when it is a refusal, so the page can say why. */
export async function housePost<T extends { ok?: boolean; error?: string }>(path: string, body: unknown): Promise<T> {
  const res = await fetch(`${BASE}/api/house${path}`, {
    method: 'POST',
    credentials: 'include',
    headers: desktopHeaders({ 'content-type': 'application/json' }),
    body: JSON.stringify(body ?? {}),
  });
  let j: T;
  try {
    j = (await res.json()) as T;
  } catch {
    j = { ok: false, error: `${res.status} ${res.statusText}` } as T;
  }
  if (!res.ok && j.ok === undefined) j.ok = false;
  return j;
}

/** One line saying how a shipment to the home went. */
export function shippedLine(shipped: { ok: boolean; said: string } | null | undefined): string {
  if (!shipped) return 'this machine only — nothing to ship';
  return shipped.ok ? `shipped to the home · ${shipped.said.split('\n').pop()}` : `NOT shipped: ${shipped.said}`;
}
