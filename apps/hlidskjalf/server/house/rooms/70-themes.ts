/* The Themes room — the house's look, chosen once and worn by every surface.
 *
 * Built on what the hall already has: the accent presets (src/data/realms.ts ACCENTS, the cloth's own colours and
 * the brighter ones) and the density switch. Hlidskjalf keeps a window's choice in that window; this room keeps the
 * HOUSE's choice in the home, so Bilskirnir (track B), Landviði (plan 406) and every seat's Hlidskjalf can read one
 * answer:
 *
 *   $YMIR_HOME/hodd/identity/theme.yaml    accent: <preset id | custom>, custom: "#rrggbb", density: comfortable|compact
 *
 *   GET  /api/house/themes          {theme (null when not chosen), presets[{id, name, tint, contrast}]}
 *   POST /api/house/themes/save     {accent, custom?, density}   write the house theme and ship it
 *
 * Each preset carries its contrast against the cloth's ground (--ymir-bg-0), so a surface can tell an accent that
 * may carry text (4.5:1) from one that may only mark an edge (3:1).
 */
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { ACCENTS } from '../../../src/data/realms.ts';
import { body, homeShip, json, ownWindowOnly, readText, type HouseCtx, type Room } from '../lib.ts';

export type Density = 'comfortable' | 'compact';

export interface Theme {
  accent: string;
  custom: string | null;
  density: Density;
}

const HEX = /^#[0-9a-fA-F]{6}$/;

/** The cloth's ground, read from the one token file — never a second copy of the colour. */
export function groundColour(tokensCss: string): string {
  return tokensCss.match(/--ymir-bg-0:\s*(#[0-9a-fA-F]{6})/)?.[1] ?? '';
}

function luminance(hex: string): number {
  const n = parseInt(hex.slice(1), 16);
  const lin = (v: number) => {
    const c = v / 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * lin((n >> 16) & 255) + 0.7152 * lin((n >> 8) & 255) + 0.0722 * lin(n & 255);
}

export function contrast(a: string, b: string): number {
  if (!HEX.test(a) || !HEX.test(b)) return 0;
  const [x, y] = [luminance(a), luminance(b)].sort((p, q) => q - p);
  return Math.round(((x + 0.05) / (y + 0.05)) * 100) / 100;
}

export function parseTheme(text: string): Theme | null {
  if (!text.trim()) return null;
  try {
    const d = Bun.YAML.parse(text) as Partial<Theme> | null;
    if (!d || typeof d.accent !== 'string') return null;
    return {
      accent: d.accent,
      custom: typeof d.custom === 'string' && HEX.test(d.custom) ? d.custom : null,
      density: d.density === 'compact' ? 'compact' : 'comfortable',
    };
  } catch {
    return null;
  }
}

export function renderTheme(t: Theme): string {
  return [
    '# The house theme — chosen in Hlidskjalf\'s House gate (Themes), read by every surface that wears the cloth.',
    `accent: ${t.accent}`,
    ...(t.custom ? [`custom: "${t.custom}"`] : []),
    `density: ${t.density}`,
    '',
  ].join('\n');
}

function themeFile(ctx: HouseCtx): string {
  return join(ctx.home, 'hodd/identity/theme.yaml');
}

function presets(ctx: HouseCtx) {
  const ground = groundColour(readText(join(ctx.root, 'midgard/design-system/tokens.css')));
  return ACCENTS.map((a) => ({
    id: a.id,
    name: a.name,
    tint: a.tint,
    contrast: a.tint && ground ? contrast(a.tint, ground) : null,
  }));
}

async function save(ctx: HouseCtx, b: Partial<Theme>) {
  const ids = ACCENTS.map((a) => a.id);
  const accent = String(b.accent ?? '');
  if (accent !== 'custom' && !ids.includes(accent)) return json({ ok: false, error: `no accent named ${accent || '(nothing)'}` }, 400);
  const custom = accent === 'custom' ? String(b.custom ?? '') : null;
  if (accent === 'custom' && !HEX.test(custom ?? '')) return json({ ok: false, error: 'a custom accent is a colour written #rrggbb' }, 400);
  const density: Density = b.density === 'compact' ? 'compact' : 'comfortable';
  const theme: Theme = { accent, custom, density };
  const file = themeFile(ctx);
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, renderTheme(theme));
  const shipped = await homeShip(ctx, `theme: the house wears ${accent === 'custom' ? custom : accent}, ${density} (House gate)`, [relative(ctx.home, file)]);
  return json({ ok: true, theme, shipped });
}

export const room: Room = {
  id: 'themes',
  label: 'Themes',
  deck: 'The house’s accent and density · chosen once, worn by every surface',
  routes: [
    { method: 'GET', path: '/api/house/themes', does: 'the house theme (null when not chosen) and the presets with their contrast on the cloth' },
    { method: 'POST', path: '/api/house/themes/save', does: '{accent, custom?, density} write hodd/identity/theme.yaml and ship it' },
  ],
  async handle(sub, req, _url, ctx) {
    if (req.method === 'GET') {
      if (sub !== '' && sub !== '/') return null;
      const file = themeFile(ctx);
      return json({
        doc: 'docs/features/the-house-themes.md',
        theme: existsSync(file) ? parseTheme(readText(file)) : null,
        presets: presets(ctx),
      });
    }
    if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405);
    const refusal = ownWindowOnly(req, ctx.peer);
    if (refusal) return refusal;
    if (sub === '/save') return save(ctx, await body(req));
    return null;
  },
};
