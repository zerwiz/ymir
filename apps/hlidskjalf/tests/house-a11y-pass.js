/* The House gate's accessibility pass, run IN the page over DevTools (Playwright's evaluate, or paste into
 * the console of the real window). It reads the open House tab and answers:
 *   unnamed      controls with no accessible name (label, aria-label, text or placeholder)
 *   small        controls under the house's 44 px target (a textarea is exempt: it grows)
 *   lowContrast  text under WCAG AA (4.5:1, or 3:1 for large text) against its nearest opaque background
 * A clean pass is three empty lists. Used for every House room's proof (plan 259 §15.9, track C).
 */
// eslint-disable-next-line no-unused-vars
function houseA11yPass() {
  const root = document.querySelector('.house-gate');
  if (!root) return { error: 'the House gate is not open' };
  const lum = (c) => {
    const m = c.match(/[\d.]+/g).map(Number);
    const [r, g, b] = m.slice(0, 3).map((v) => {
      v /= 255;
      return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    });
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  };
  const alpha = (c) => {
    const m = c.match(/[\d.]+/g);
    return m.length > 3 ? Number(m[3]) : 1;
  };
  const bgOf = (el) => {
    for (let e = el; e; e = e.parentElement) {
      const c = getComputedStyle(e).backgroundColor;
      if (alpha(c) > 0.5) return c;
    }
    return getComputedStyle(document.body).backgroundColor;
  };
  const out = { controls: 0, unnamed: [], small: [], lowContrast: [], checkedText: 0 };
  for (const el of root.querySelectorAll('button, input, textarea, select, summary, a[href]')) {
    out.controls++;
    const name = (el.getAttribute('aria-label') || el.textContent || el.getAttribute('placeholder') ||
      el.closest('label')?.textContent || '').trim();
    if (!name) out.unnamed.push(el.outerHTML.slice(0, 80));
    // a radio or a checkbox inside its label is pressed through the whole label: the label is the target
    const target = (el.type === 'radio' || el.type === 'checkbox') && el.closest('label') ? el.closest('label') : el;
    const r = target.getBoundingClientRect();
    if (r.width && r.height < 44 && el.tagName !== 'TEXTAREA') out.small.push(`${el.tagName} ${name.slice(0, 30)} ${Math.round(r.height)}px`);
  }
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  const seen = new Set();
  while (walker.nextNode()) {
    const el = walker.currentNode.parentElement;
    if (!walker.currentNode.textContent.trim() || seen.has(el)) continue;
    seen.add(el);
    if (el.getBoundingClientRect().width === 0) continue;
    const cs = getComputedStyle(el);
    const a = lum(cs.color);
    const b = lum(bgOf(el));
    const ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
    const large = parseFloat(cs.fontSize) >= 18.66 || (parseFloat(cs.fontSize) >= 14 && Number(cs.fontWeight) >= 700);
    out.checkedText++;
    if (ratio < (large ? 3 : 4.5) && !el.closest('button:disabled')) {
      out.lowContrast.push(`${el.tagName}.${el.className} ${ratio.toFixed(2)}`);
    }
  }
  out.lowContrast = [...new Set(out.lowContrast)];
  return out;
}
