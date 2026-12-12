import { useCallback, useEffect, useState } from 'react';
import { useYmir, type Density } from '../../state/store';
import { houseGet, housePost, shippedLine, type HouseTab } from './api';

interface Preset {
  id: string;
  name: string;
  tint: string | null;
  contrast: number | null;
}

interface Theme {
  accent: string;
  custom: string | null;
  density: Density;
}

interface ThemesView {
  theme: Theme | null;
  presets: Preset[];
}

type Answer = { ok?: boolean; error?: string; [k: string]: unknown };

const HEX = /^#[0-9a-fA-F]{6}$/;
/** The picker needs a value before anything is worn: the cloth's own bronze, read from its variable when it can be. */
const HEX_FALLBACK = (() => {
  const v = typeof document === 'undefined' ? '' : getComputedStyle(document.documentElement).getPropertyValue('--ymir-warn').trim();
  return /^#[0-9a-f]{6}$/i.test(v) ? v : '';
})();

/** The accent this window wears now, read from the cloth's own variable (a colour picker needs #rrggbb). */
function wornAccent(): string {
  const v = getComputedStyle(document.documentElement).getPropertyValue('--realm-tint').trim();
  return /^#[0-9a-f]{6}$/i.test(v) ? v : '';
}

/** What an accent may do on the cloth's ground, by its contrast (WCAG: 4.5 for text, 3 for an edge). */
function canCarry(c: number | null): { word: string; tone: string } {
  if (c === null) return { word: 'follows the realm', tone: 'unset' };
  if (c >= 4.5) return { word: `carries text · ${c}:1`, tone: 'ok' };
  if (c >= 3) return { word: `edges only · ${c}:1`, tone: 'warn' };
  return { word: `too faint · ${c}:1`, tone: 'bad' };
}

/** The Themes room: the accent and density this window wears, and the house's own. */
function ThemesRoom() {
  const accentId = useYmir((s) => s.accentId);
  const customAccent = useYmir((s) => s.customAccent);
  const density = useYmir((s) => s.density);
  const [view, setView] = useState<ThemesView | null>(null);
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState(false);
  const [refusal, setRefusal] = useState('');
  const [note, setNote] = useState('');
  const [custom, setCustom] = useState(customAccent ?? wornAccent());

  const load = useCallback(async () => {
    try {
      setView(await houseGet<ThemesView>('/themes'));
      setErr('');
    } catch (e) {
      setErr(`The themes did not load: ${(e as Error).message}`);
    }
  }, []);
  useEffect(() => { void load(); }, [load]);

  const wear = (t: Theme) => {
    const s = useYmir.getState();
    if (t.accent === 'custom' && t.custom) s.setCustomAccent(t.custom);
    else s.setAccent(t.accent);
    s.setDensity(t.density);
  };

  const house = view?.theme ?? null;
  const same = house
    ? house.accent === accentId && house.density === density && (house.accent !== 'custom' || house.custom === customAccent)
    : false;

  async function save() {
    setBusy(true);
    setNote('');
    try {
      const a = await housePost<Answer>('/themes/save', { accent: accentId, custom: accentId === 'custom' ? customAccent : undefined, density });
      if (a.ok === false) {
        // the reason stays under the button, in the server's own sentence; this window keeps wearing its colour
        setRefusal(a.error ?? 'The house theme was not saved.');
      } else {
        setRefusal('');
        setNote(`This is now the house theme · ${shippedLine(a.shipped as never)}`);
      }
      await load();
    } finally {
      setBusy(false);
    }
  }

  const nameOf = (t: Theme) => (t.accent === 'custom' ? `custom ${t.custom ?? ''}` : view?.presets.find((p) => p.id === t.accent)?.name ?? t.accent);

  return (
    <div className="house-room">
      {err ? <p className="house-error" role="alert">{err}</p> : null}
      {note ? <p className="house-note" role="status">{note}</p> : null}

      <section className="panel">
        <div className="panel-head">
          <div className="panel-title">The house theme</div>
          <span className={`house-tag house-tag-${house ? (same ? 'ok' : 'warn') : 'unset'}`}>
            {house ? (same ? 'this window wears it' : 'this window wears another') : 'not chosen yet'}
          </span>
        </div>
        <div className="panel-body col">
          <p>
            {house
              ? `The house wears ${nameOf(house)}, ${house.density}. It is kept in the home, so every seat’s Hlidskjalf, Bilskirnir and Landviði can wear the same.`
              : 'No house theme is chosen: each window keeps its own. Choose an accent below, then make it the house theme.'}
          </p>
          <div className="row house-actions">
            <button className="btn btn-primary" disabled={busy || same} onClick={save}>
              {busy ? 'Saving…' : 'Make this window’s look the house theme'}
            </button>
            {house && !same ? (
              <button className="btn" onClick={() => { wear(house); setRefusal(''); setNote('This window now wears the house theme.'); }}>
                Wear the house theme in this window
              </button>
            ) : null}
          </div>
          {refusal ? <p className="house-refusal" role="status">Not made the house theme: {refusal}</p> : null}
          <p className="house-hint">
            A window may wear any colour. The house theme takes a preset, or a colour of your own that is not blue or
            purple and reads at least 3:1 on the cloth.
          </p>
        </div>
      </section>

      <section className="panel">
        <div className="panel-head">
          <div className="panel-title">Accent</div>
          <span className="muted">a click changes this window at once</span>
        </div>
        <div className="panel-body house-cards">
          {(view?.presets ?? []).map((p) => {
            const u = canCarry(p.contrast);
            return (
              <button
                key={p.id}
                className="house-card house-swatch"
                aria-pressed={accentId === p.id}
                onClick={() => useYmir.getState().setAccent(p.id)}
              >
                <span className="house-swatch-chip" style={p.tint ? { background: p.tint } : undefined} aria-hidden="true" />
                <span className="grow">Wear {p.name}</span>
                {accentId === p.id ? <span className="house-worn">✓ worn</span> : null}
                <span className={`house-tag house-tag-${u.tone}`}>{u.word}</span>
              </button>
            );
          })}
        </div>
        <div className="panel-body row house-actions">
          <label className="field">
            <span className="eyebrow">Or a colour of your own — pick it</span>
            <input type="color" value={HEX.test(custom) ? custom : wornAccent() || HEX_FALLBACK} onChange={(e) => setCustom(e.target.value)} aria-label="Pick a custom accent colour" />
          </label>
          <label className="field">
            <span className="eyebrow">or type it</span>
            <input
              className="house-hex"
              value={custom}
              placeholder="#rrggbb"
              aria-describedby="house-hex-hint"
              aria-invalid={custom !== '' && !HEX.test(custom)}
              onChange={(e) => setCustom(e.target.value.trim())}
            />
          </label>
          <button className="btn" disabled={!HEX.test(custom)} onClick={() => { useYmir.getState().setCustomAccent(custom); setRefusal(''); }}>
            Wear {HEX.test(custom) ? custom : 'that colour'} in this window
          </button>
          <p id="house-hex-hint" className="house-hint">
            {custom !== '' && !HEX.test(custom) ? `“${custom}” is not a colour yet: write it as # and six letters or digits.` : 'Written as # and six letters or digits.'}
          </p>
        </div>
      </section>

      <section className="panel">
        <div className="panel-head">
          <div className="panel-title">Density</div>
        </div>
        <div className="panel-body row house-actions">
          {(['comfortable', 'compact'] as Density[]).map((d) => (
            <button key={d} className="btn" aria-pressed={density === d} onClick={() => useYmir.getState().setDensity(d)}>
              {d === 'comfortable' ? 'Wear the comfortable spacing' : 'Wear the compact spacing'}
            </button>
          ))}
        </div>
      </section>
    </div>
  );
}

export const tab: HouseTab = { id: 'themes', label: 'Themes', glyph: 'ᚦ', order: 70, Component: ThemesRoom };
