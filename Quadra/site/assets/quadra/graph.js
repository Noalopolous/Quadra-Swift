/* Quadra's graph, drawn on a canvas the way GraphView.swift draws it: a soft grid, the curve in the
   text colour, key points (intercepts, maxima, minima) as dots with dotted guides, vertical
   asymptotes dashed in amber, the area of an integral shaded and a tangent line at a point.
   Drag to pan; pinch, ⌘/Ctrl + scroll or the buttons to zoom. */

import { derivative, integrate, format } from './engine.js';

export const CURVE_COLOURS = ['var(--qg-ink)', '#6A9BCC', '#8FB573', '#C48BC4'];
const ASYMPTOTE = '#D9A441';

const icons = {
  out: '<svg viewBox="0 0 16 16"><circle cx="7" cy="7" r="4.5"/><path d="M5 7h4M10.5 10.5 14 14"/></svg>',
  in: '<svg viewBox="0 0 16 16"><circle cx="7" cy="7" r="4.5"/><path d="M5 7h4M7 5v4M10.5 10.5 14 14"/></svg>',
  reset: '<svg viewBox="0 0 16 16"><path d="M3.5 8a4.5 4.5 0 1 0 1.4-3.3"/><path d="M3 2.5v3h3"/></svg>',
  info: '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="6"/><path d="M8 7.2v4M8 4.8v.1"/></svg>',
  close: '<svg viewBox="0 0 16 16"><path d="M4.5 4.5l7 7M11.5 4.5l-7 7"/></svg>',
};

const nice = raw => {
  const p = 10 ** Math.floor(Math.log10(raw)), m = raw / p;
  return (m < 1.5 ? 1 : m < 3.5 ? 2 : m < 7.5 ? 5 : 10) * p;
};
const short = v => {
  if (Math.abs(v) < 1e-10) return '0';
  const s = Math.abs(v) >= 1e5 || Math.abs(v) < 1e-3 ? v.toExponential(1) : String(parseFloat(v.toPrecision(4)));
  return s.replace('-', '−');
};
const pt = v => {
  if (Math.abs(v) < 1e-7) return '0';
  if (Math.abs(v - Math.round(v)) < 1e-7) v = Math.round(v);
  return String(parseFloat(v.toPrecision(4))).replace('-', '−');
};
const coef = m => { const s = pt(m); return s === '1' ? '' : s === '−1' ? '−' : s; };

export class Graph {
  /**
   * @param {HTMLElement} root  empty element to draw into
   * @param {{closable?: boolean, onClose?: () => void, hint?: string}} opts
   */
  constructor(root, opts = {}) {
    this.root = root;
    this.opts = opts;
    this.curves = [];          // [{ f, label }]
    this.shade = null;         // { a, b }
    this.tangent = null;       // a
    this.angleNote = '';
    this.home = { cx: 0, cy: 0, unit: 40 };
    this.view = { ...this.home };
    root.classList.add('qg');
    root.innerHTML = `
      <div class="qg__head">
        <div class="qg__title"><b></b><div class="qg__legend"></div></div>
        <div class="qg__tools">
          <button type="button" data-g="out" title="Zoom out" aria-label="Zoom out">${icons.out}</button>
          <button type="button" data-g="in" title="Zoom in" aria-label="Zoom in">${icons.in}</button>
          <button type="button" data-g="reset" title="Reset view" aria-label="Reset view">${icons.reset}</button>
          <button type="button" data-g="info" title="Show graph info" aria-label="Show graph info" aria-pressed="false">${icons.info}</button>
          ${opts.closable ? `<button type="button" data-g="close" title="Hide graph" aria-label="Hide graph">${icons.close}</button>` : ''}
        </div>
      </div>
      <div class="qg__plot">
        <canvas role="img"></canvas>
        <div class="qg__tip" hidden></div>
        <p class="qg__hint">${opts.hint || 'Drag to pan · pinch or ⌘ scroll to zoom'}</p>
        <aside class="qg__info" hidden><h4>Graph info</h4><div></div></aside>
      </div>
      <div class="qg__read" aria-live="off">&nbsp;</div>`;
    this.canvas = root.querySelector('canvas');
    this.ctx = this.canvas.getContext('2d');
    this.tip = root.querySelector('.qg__tip');
    this.read = root.querySelector('.qg__read');
    this.info = root.querySelector('.qg__info');
    root.querySelector('.qg__tools').addEventListener('click', e => {
      const b = e.target.closest('button'); if (!b) return;
      const g = b.dataset.g;
      if (g === 'out') this.zoom(1.5);
      if (g === 'in') this.zoom(1 / 1.5);
      if (g === 'reset') { this.view = { ...this.home }; this.draw(); }
      if (g === 'info') { const on = this.info.hidden; this.info.hidden = !on; b.setAttribute('aria-pressed', String(on)); b.classList.toggle('is-on', on); }
      if (g === 'close') opts.onClose?.();
    });
    this.bindPointer();
    new ResizeObserver(() => this.draw()).observe(this.canvas);
  }

  /** curves: [{ f, label }]; options: { shade, tangent, title, note } */
  set(curves, options = {}) {
    this.curves = curves;
    this.shade = options.shade || null;
    this.tangent = options.tangent ?? null;
    this.root.querySelector('.qg__title b').textContent = options.title ?? curves[0]?.label ?? '';
    const legend = this.root.querySelector('.qg__legend');
    legend.innerHTML = '';
    curves.forEach((c, k) => {
      const s = document.createElement('span');
      s.innerHTML = `<i style="background:${CURVE_COLOURS[k % CURVE_COLOURS.length]}"></i>`;
      s.append(c.label);
      legend.append(s);
    });
    if (options.note) { const s = document.createElement('span'); s.className = 'qg__note'; s.textContent = options.note; legend.append(s); }
    this.canvas.setAttribute('aria-label', curves.length ? 'Graph of ' + curves.map(c => c.label).join(' and ') : 'Empty graph');
    this.draw();
  }

  zoom(factor, at) {
    const v = this.view;
    if (at) {
      // keep the point under the pointer still
      const wx = this.toX(at.x), wy = this.toY(at.y);
      v.unit = Math.min(4000, Math.max(0.5, v.unit / factor));
      v.cx = wx - (at.x - this.w / 2) / v.unit;
      v.cy = wy + (at.y - this.h / 2) / v.unit;
    } else v.unit = Math.min(4000, Math.max(0.5, v.unit / factor));
    this.draw();
  }

  toX(px) { return this.view.cx + (px - this.w / 2) / this.view.unit; }
  toY(py) { return this.view.cy - (py - this.h / 2) / this.view.unit; }
  sx(x) { return this.w / 2 + (x - this.view.cx) * this.view.unit; }
  sy(y) { return this.h / 2 - (y - this.view.cy) * this.view.unit; }

  bindPointer() {
    const c = this.canvas, pointers = new Map();
    let pinch = null;
    c.addEventListener('pointerdown', e => {
      c.setPointerCapture(e.pointerId);
      pointers.set(e.pointerId, { x: e.offsetX, y: e.offsetY });
      if (pointers.size === 2) {
        const [a, b] = [...pointers.values()];
        pinch = { d: Math.hypot(a.x - b.x, a.y - b.y), unit: this.view.unit };
      }
      c.classList.add('is-drag');
    });
    c.addEventListener('pointermove', e => {
      const p = pointers.get(e.pointerId);
      if (!p) { this.hover(e.offsetX, e.offsetY); return; }
      if (pointers.size === 2 && pinch) {
        pointers.set(e.pointerId, { x: e.offsetX, y: e.offsetY });
        const [a, b] = [...pointers.values()];
        const d = Math.hypot(a.x - b.x, a.y - b.y);
        if (d > 10) { this.view.unit = Math.min(4000, Math.max(0.5, pinch.unit * d / pinch.d)); this.draw(); }
        return;
      }
      this.view.cx -= (e.offsetX - p.x) / this.view.unit;
      this.view.cy += (e.offsetY - p.y) / this.view.unit;
      pointers.set(e.pointerId, { x: e.offsetX, y: e.offsetY });
      this.draw();
    });
    const up = e => { pointers.delete(e.pointerId); if (pointers.size < 2) pinch = null; if (!pointers.size) c.classList.remove('is-drag'); };
    c.addEventListener('pointerup', up);
    c.addEventListener('pointercancel', up);
    c.addEventListener('pointerleave', () => { this.tip.hidden = true; this.read.innerHTML = '&nbsp;'; });
    // Scrolling the page over the graph still scrolls the page; zoom is ⌘/Ctrl + scroll or a trackpad pinch.
    c.addEventListener('wheel', e => {
      if (!e.ctrlKey && !e.metaKey) return;
      e.preventDefault();
      this.zoom(Math.exp(e.deltaY * 0.01), { x: e.offsetX, y: e.offsetY });
    }, { passive: false });
  }

  hover(px, py) {
    if (!this.curves.length) return;
    const near = (this.points || []).find(p => Math.hypot(this.sx(p.x) - px, this.sy(p.y) - py) < 12);
    if (near) {
      this.tip.hidden = false;
      this.tip.textContent = `${near.kind} (${pt(near.x)}, ${pt(near.y)})`;
      this.tip.style.left = this.sx(near.x) + 'px';
      this.tip.style.top = this.sy(near.y) + 'px';
    } else this.tip.hidden = true;
    const x = this.toX(px), y = this.curves[0].f(x);
    this.read.textContent = `x = ${short(x)}    y = ${Number.isFinite(y) ? short(y) : 'undefined'}`;
  }

  colours() {
    const cs = getComputedStyle(this.root);
    const get = (n, d) => cs.getPropertyValue(n).trim() || d;
    return { ink: get('--qg-ink', '#fff'), grid: get('--qg-grid', '#202020'), axis: get('--qg-axis', '#4a4a4a'), dim: get('--qg-dim', '#9a9a9a'), bg: get('--qg-bg', '#1c1c1c') };
  }

  draw() {
    const c = this.canvas, dpr = Math.min(2, window.devicePixelRatio || 1);
    const w = c.clientWidth, h = c.clientHeight;
    if (!w || !h) return;
    this.w = w; this.h = h;
    if (c.width !== Math.round(w * dpr) || c.height !== Math.round(h * dpr)) { c.width = Math.round(w * dpr); c.height = Math.round(h * dpr); }
    const g = this.ctx, col = this.colours();
    g.setTransform(dpr, 0, 0, dpr, 0, 0);
    g.clearRect(0, 0, w, h);
    const x0 = this.toX(0), x1 = this.toX(w), y0 = this.toY(h), y1 = this.toY(0);
    const step = nice(70 / this.view.unit);

    // grid and axes
    g.lineWidth = 1;
    g.strokeStyle = col.grid;
    g.beginPath();
    for (let x = Math.ceil(x0 / step) * step; x <= x1; x += step) { const X = Math.round(this.sx(x)) + 0.5; g.moveTo(X, 0); g.lineTo(X, h); }
    for (let y = Math.ceil(y0 / step) * step; y <= y1; y += step) { const Y = Math.round(this.sy(y)) + 0.5; g.moveTo(0, Y); g.lineTo(w, Y); }
    g.stroke();
    g.strokeStyle = col.axis;
    g.beginPath();
    const ax = Math.round(this.sy(0)) + 0.5, ay = Math.round(this.sx(0)) + 0.5;
    g.moveTo(0, ax); g.lineTo(w, ax); g.moveTo(ay, 0); g.lineTo(ay, h);
    g.stroke();
    g.fillStyle = col.dim;
    g.font = '400 11px "IBM Plex Sans", system-ui, sans-serif';
    g.textAlign = 'center'; g.textBaseline = 'top';
    const labelY = Math.min(h - 16, Math.max(4, ax + 6));
    for (let x = Math.ceil(x0 / step) * step; x <= x1; x += step) if (Math.abs(x) > step / 2) g.fillText(short(x), this.sx(x), labelY);
    g.textAlign = 'right'; g.textBaseline = 'middle';
    const labelX = Math.min(w - 4, Math.max(28, ay - 6));
    for (let y = Math.ceil(y0 / step) * step; y <= y1; y += step) if (Math.abs(y) > step / 2 && this.sy(y) > 10 && this.sy(y) < h - 10) g.fillText(short(y), labelX, this.sy(y));
    g.textAlign = 'right'; g.textBaseline = 'top';
    if (Math.abs(ax - labelY) < 20 && Math.abs(ay - labelX) < 40) g.fillText('0', ay - 6, ax + 6);

    this.points = [];
    const infoRows = [];
    if (!this.curves.length) { this.info.querySelector('div').innerHTML = '<p>Type a function to see its key points.</p>'; return; }

    // sample each curve once per pixel
    const samples = this.curves.map(cv => {
      const xs = [], ys = [];
      for (let px = -1; px <= w + 1; px += 0.5) { const x = this.toX(px); xs.push(x); ys.push(cv.f(x)); }
      return { xs, ys };
    });

    // shaded area, under the first curve
    const f0 = this.curves[0].f;
    if (this.shade && Number.isFinite(this.shade.a) && Number.isFinite(this.shade.b)) {
      const a = Math.min(this.shade.a, this.shade.b), b = Math.max(this.shade.a, this.shade.b);
      g.fillStyle = col.ink; g.globalAlpha = 0.22;
      g.beginPath();
      const pa = Math.max(-2, this.sx(a)), pb = Math.min(w + 2, this.sx(b));
      g.moveTo(pa, this.sy(0));
      for (let px = pa; px <= pb; px += 1) { const y = f0(this.toX(px)); g.lineTo(px, Number.isFinite(y) ? Math.max(-5000, Math.min(5000, this.sy(y))) : this.sy(0)); }
      g.lineTo(pb, this.sy(0)); g.closePath(); g.fill();
      g.globalAlpha = 1;
      g.setLineDash([2, 4]); g.strokeStyle = col.dim; g.beginPath();
      for (const x of [a, b]) { const X = this.sx(x), Y = f0(x); g.moveTo(X, this.sy(0)); g.lineTo(X, Number.isFinite(Y) ? this.sy(Y) : this.sy(0)); }
      g.stroke(); g.setLineDash([]);
      const area = integrate(f0, this.shade.a, this.shade.b);
      infoRows.push(['Area', `∫ from ${pt(this.shade.a)} to ${pt(this.shade.b)} = ${format(parseFloat(area.toPrecision(10)))}`]);
    }

    // asymptotes and curves
    samples.forEach(({ xs, ys }, k) => {
      const colour = k === 0 ? col.ink : CURVE_COLOURS[k % CURVE_COLOURS.length];
      const asymptotes = [];
      g.strokeStyle = colour; g.lineWidth = 2.5; g.lineJoin = 'round'; g.lineCap = 'round';
      g.beginPath();
      let pen = false;
      for (let n = 0; n < xs.length; n++) {
        const y = ys[n];
        if (!Number.isFinite(y)) { pen = false; continue; }
        const Y = this.sy(y), prev = ys[n - 1];
        // A jump across the whole view between neighbours with opposite signs is an asymptote, not a line.
        if (pen && Number.isFinite(prev) && Math.sign(prev) !== Math.sign(y) && Math.abs(this.sy(prev) - Y) > h) {
          pen = false;
          if (k === 0 && Math.abs(y) > 2 * (y1 - y0) / 4) asymptotes.push((xs[n] + xs[n - 1]) / 2);
        }
        const Yc = Math.max(-h * 4, Math.min(h * 5, Y));
        if (pen) g.lineTo(this.sx(xs[n]), Yc); else { g.moveTo(this.sx(xs[n]), Yc); pen = true; }
      }
      g.stroke();
      if (k === 0) {
        g.strokeStyle = ASYMPTOTE; g.lineWidth = 1.5; g.setLineDash([6, 5]);
        for (const a of asymptotes) { g.beginPath(); g.moveTo(this.sx(a), 0); g.lineTo(this.sx(a), h); g.stroke(); infoRows.push(['Asymptote', `x = ${pt(a)}`]); }
        g.setLineDash([]);
      }
    });

    // key points of the first curve: x-intercepts, turning points, y-intercept
    const { xs, ys } = samples[0];
    const pts = [];
    for (let n = 1; n < xs.length; n++) {
      const a = ys[n - 1], b = ys[n];
      if (!Number.isFinite(a) || !Number.isFinite(b)) continue;
      if (a === 0 || Math.sign(a) !== Math.sign(b)) {
        if (Math.abs(this.sy(a) - this.sy(b)) > h) continue;   // asymptote
        let l = xs[n - 1], r = xs[n], fl = a;
        for (let k = 0; k < 50; k++) { const m = (l + r) / 2, fm = f0(m); if (Math.sign(fm) === Math.sign(fl)) { l = m; fl = fm; } else r = m; }
        pts.push({ kind: 'Root', x: (l + r) / 2, y: 0 });
      }
    }
    for (let n = 2; n < xs.length; n++) {
      const a = ys[n - 2], b = ys[n - 1], c2 = ys[n];
      if (![a, b, c2].every(Number.isFinite)) continue;
      const isMax = b > a && b >= c2, isMin = b < a && b <= c2;
      if (!isMax && !isMin) continue;
      // golden-section refine on the neighbourhood
      let l = xs[n - 2], r = xs[n];
      const sgn = isMax ? -1 : 1;
      for (let k = 0; k < 40; k++) { const m1 = l + (r - l) / 3, m2 = r - (r - l) / 3; if (sgn * f0(m1) < sgn * f0(m2)) r = m2; else l = m1; }
      const x = (l + r) / 2, y = f0(x);
      // skip flat stretches and cusps at asymptotes
      if (Math.abs(derivative(f0, x)) < 1e-3 * Math.max(1, Math.abs(y)) || Math.abs(this.sy(a) - this.sy(c2)) < 1) pts.push({ kind: isMax ? 'Max' : 'Min', x, y });
    }
    const y0v = f0(0);
    if (Number.isFinite(y0v) && x0 < 0 && x1 > 0 && !pts.some(p => Math.abs(p.x) < 1e-9 && Math.abs(p.y - y0v) < 1e-9)) pts.push({ kind: 'y-intercept', x: 0, y: y0v });
    // de-duplicate (a root that is also a min, like x^2 at 0)
    const keep = [];
    for (const p of pts) if (!keep.some(q => Math.abs(this.sx(q.x) - this.sx(p.x)) < 3 && Math.abs(this.sy(q.y) - this.sy(p.y)) < 3)) keep.push(p);
    this.points = keep.length > 40 ? [] : keep;   // a dense wiggle (sin(1/x)) gets no dots

    g.setLineDash([2, 4]); g.strokeStyle = col.dim; g.lineWidth = 1;
    g.beginPath();
    for (const p of this.points) if (p.kind === 'Max' || p.kind === 'Min') { g.moveTo(this.sx(p.x), this.sy(p.y)); g.lineTo(this.sx(p.x), this.sy(0)); }
    g.stroke(); g.setLineDash([]);
    g.fillStyle = col.ink;
    for (const p of this.points) { g.beginPath(); g.arc(this.sx(p.x), this.sy(p.y), 4, 0, Math.PI * 2); g.fill(); }
    g.font = '500 12px "IBM Plex Sans", system-ui, sans-serif'; g.textAlign = 'left'; g.textBaseline = 'bottom';
    for (const p of this.points) if (p.kind === 'Max' || p.kind === 'Min') {
      g.fillStyle = col.dim;
      g.fillText(`(${pt(p.x)}, ${pt(p.y)})`, this.sx(p.x) + 8, this.sy(p.y) + (p.kind === 'Min' ? 18 : -6));
    }
    for (const p of this.points) infoRows.push([p.kind, `(${pt(p.x)}, ${pt(p.y)})`]);

    // tangent line
    if (this.tangent !== null && Number.isFinite(this.tangent)) {
      const a = this.tangent, ya = f0(a), m = derivative(f0, a);
      if (Number.isFinite(ya) && Number.isFinite(m)) {
        g.strokeStyle = CURVE_COLOURS[1]; g.lineWidth = 2;
        g.beginPath(); g.moveTo(0, this.sy(ya + m * (x0 - a))); g.lineTo(w, this.sy(ya + m * (x1 - a))); g.stroke();
        g.fillStyle = CURVE_COLOURS[1]; g.beginPath(); g.arc(this.sx(a), this.sy(ya), 5, 0, Math.PI * 2); g.fill();
        const b = ya - m * a;
        infoRows.unshift(['Tangent', `at x = ${pt(a)}: slope ${pt(m)}, y = ${pt(m) === '0' ? pt(b) : coef(m) + 'x' + (pt(b) === '0' ? '' : ` ${b < 0 ? '−' : '+'} ${pt(Math.abs(b))}`)}`]);
      } else infoRows.unshift(['Tangent', `No tangent at x = ${pt(a)}`]);
    }

    this.info.querySelector('div').innerHTML = infoRows.length
      ? '<dl>' + infoRows.slice(0, 14).map(([k, v]) => `<div><dt>${k}</dt><dd>${v}</dd></div>`).join('') + '</dl>'
      : '<p>No key points in view. Drag or zoom to look around.</p>';
  }
}
