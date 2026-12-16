/* The whole Quadra window, live on the page: toolbar, browser-style tabs, the expression card with its
   history dropdown, the answer, the mode picker, each mode's keypad (Keypad.swift), Notes, and the
   graph that docks beside the calculator. Built from ContentView.swift's layout. */

import { calculate, graphPlan, settings, format, QuadraError } from './engine.js';
import { Graph } from './graph.js';
import { addGlow, pulse } from './glow.js';

const reduce = matchMedia('(prefers-reduced-motion: reduce)');
const fine = matchMedia('(pointer: fine)');

/* ---------- keypads, as in Keypad.swift: three mode columns, then four shared ones ---------- */
const K = (label, act, role = 'fn', help = '') => ({ label, act, role, help });
const ins = s => ({ ins: s });
const GRAPH = K('<svg class="kico" viewBox="0 0 20 20"><path d="M3 3v14h14"/><path d="M5.5 13.5c2.5-7 4.5-7 6 -2s3 3 5-5"/></svg>', { graph: true }, 'fn', 'Graph it');
const SHARED_BOTTOM = [K('x', ins('x'), 'fn', 'Variable x'), K('y', ins('y = '), 'fn', 'y = f(x) to graph'), K('=', ins(' = '), 'fn', 'Equals: solve 2x + 1 = 7')];
const LEFT = {
  algebra: [
    [K('x<sup>□</sup>', ins('^(□)'), 'fn', 'Power'), K('ⁿ√□', ins('root(□, □)'), 'fn', 'n-th root: root(n, x)'), K('&lt;', ins(' < '))],
    [K('□⁄□', ins('(□)/(□)'), 'fn', 'Fraction'), K('|□|', ins('abs(□)'), 'fn', 'Absolute value'), K('≤', ins(' ≤ '))],
    [K('log<sub>□</sub>', ins('log(□, □)'), 'fn', 'Logarithm: log(base, x)'), K('□!', ins('!'), 'fn', 'Factorial'), K('&gt;', ins(' > '))],
    [K('i', { soon: 'Complex numbers are in the Mac app' }, 'fn', 'Imaginary unit'), K('%', ins('%'), 'fn', 'Percent'), K('≥', ins(' ≥ '))],
    SHARED_BOTTOM,
  ],
  trigonometry: [
    [K('sin', ins('sin(□)')), K('cos', ins('cos(□)')), K('tan', ins('tan(□)'))],
    [K('sin<sup>−1</sup>', ins('sin⁻¹(□)'), 'fn', 'Inverse sine'), K('cos<sup>−1</sup>', ins('cos⁻¹(□)'), 'fn', 'Inverse cosine'), K('tan<sup>−1</sup>', ins('tan⁻¹(□)'), 'fn', 'Inverse tangent')],
    [K('π', ins('π')), K('x<sup>□</sup>', ins('^(□)'), 'fn', 'Power'), K('√□', ins('√(□)'), 'fn', 'Square root')],
    [K('RAD', { angle: true }, 'fn', 'Switch between radians and degrees'), K('°', ins('°'), 'fn', 'Degrees'), GRAPH],
    SHARED_BOTTOM,
  ],
  calculus: [
    [K('d⁄dx', ins('d/dx(□)'), 'fn', 'Derivative'), K('f′(a)', ins('deriv(□, □)'), 'fn', 'Derivative at a point: deriv(f, a)'), K('∫<sub>a</sub><sup>b</sup>', ins('∫(□, □, □)'), 'fn', 'Definite integral: ∫(f, a, b)')],
    [K('lim', ins('lim(□, □)'), 'fn', 'Limit as x → a: lim(f, a)'), K('Σ', ins('Σ(□, □, □)'), 'fn', 'Sum: Σ(f, a, b)'), K('∞', ins('∞'), 'fn', 'Infinity')],
    [K('ln', ins('ln(□)'), 'fn', 'Natural log'), K('e', ins('e')), K('e<sup>□</sup>', ins('e^(□)'), 'fn', 'Exponential')],
    [K('x<sup>□</sup>', ins('^(□)'), 'fn', 'Power'), K('√□', ins('√(□)'), 'fn', 'Square root'), GRAPH],
    SHARED_BOTTOM,
  ],
};
const RIGHT = [
  [K('(', ins('('), 'op'), K(')', ins(')'), 'op'), K('<svg class="kico" viewBox="0 0 20 20"><path d="M7 4.5h9.5v11H7L2.5 10z"/><path d="M9.5 7.5l5 5M14.5 7.5l-5 5"/></svg>', { del: true }, 'ctl', 'Delete'), K('AC', { clear: true }, 'ctl', 'Clear')],
  [K('7', ins('7'), 'num'), K('8', ins('8'), 'num'), K('9', ins('9'), 'num'), K('÷', ins(' ÷ '), 'op', 'Divide')],
  [K('4', ins('4'), 'num'), K('5', ins('5'), 'num'), K('6', ins('6'), 'num'), K('×', ins(' × '), 'op', 'Multiply')],
  [K('1', ins('1'), 'num'), K('2', ins('2'), 'num'), K('3', ins('3'), 'num'), K('−', ins(' − '), 'op', 'Minus')],
  [K('0', ins('0'), 'num'), K('.', ins('.'), 'num'), K('<svg class="kico" viewBox="0 0 20 20"><path d="M16 4v6.5H4.5"/><path d="M8 7l-3.5 3.5L8 14"/></svg>', { go: true }, 'go', 'Calculate (Return)'), K('+', ins(' + '), 'op', 'Plus')],
];
const MODES = [['algebra', 'Algebra'], ['trigonometry', 'Trigonometry'], ['calculus', 'Calculus'], ['notes', 'Notes']];
const MODE_ICON = {
  algebra: '<svg viewBox="0 0 16 16"><path d="M1.5 9l2 4 3.5-10h7.5"/><path d="M9 7l4 5M13 7l-4 5"/></svg>',
  trigonometry: '<svg viewBox="0 0 16 16"><path d="M2 13.5h12M2 13.5 11 3"/><path d="M6.5 13.5a4.5 4.5 0 0 0-1.4-3.3"/></svg>',
  calculus: '<svg viewBox="0 0 16 16"><path d="M10.5 2.5c-2 0-2.3 1.4-2.6 3.5l-.9 5c-.3 1.9-.8 2.5-2.5 2.5M5 7h6"/></svg>',
  notes: '<svg viewBox="0 0 16 16"><rect x="3" y="2" width="10" height="12" rx="2"/><path d="M5.5 5.5h5M5.5 8h5M5.5 10.5h3"/></svg>',
};

const NOTES_START = `// May
Rent: 1200
Groceries: 86.40 × 4
Train pass: 129
total
// Training
Run: 5 km to mi
Ride: 42 km to mi
Swim: 1.5 km to m`;

let nextId = 1;
const tab = (mode, history = []) => ({ id: nextId++, mode, notes: false, history, text: '', result: null, degrees: false, notesText: NOTES_START, approx: false });

export function mountApp(win) {
  const $ = s => win.querySelector(s);
  const tabsEl = $('.qw__tabs'), keysEl = $('#qkeys'), modesEl = $('.qw__modes'), input = $('#qexpr'), card = $('#qcard');
  const outQ = $('#qq'), outA = $('#qa'), outD = $('#qd'), badge = $('#qbadge'), histEl = $('#qhist'), histBtn = $('#qhistbtn');
  const notesEl = $('#qnotes'), notesText = $('#qnotestext'), notesOut = $('#qnotesout'), toastEl = $('#qtoast');
  const calcEl = $('.qw__calc');
  addGlow([card]);
  let exactOn = false;

  const seed = (list, deg = false) => list.map(input => { settings.degrees = deg; return { input, out: describe(safe(input)) }; });
  const tabs = [
    tab('trigonometry', seed(['sin(30°)', 'cos(π)', 'tan⁻¹(1)', '(3 + 4) × 2', '2^10 − 1', '√2 × √8', '18 × 24.5'])),
    tab('calculus', seed(['∫(sin(x), 0, π)', 'deriv(x^3, 2)', 'lim(sin(x)/x, 0)', 'Σ(1/x^2, 1, ∞)'])),
    tab('algebra', seed(['x^2 − 2 = 0', '2x + 1 = 7', 'x^2 > 1', '5 km to mi'])),
  ];
  settings.degrees = false;
  let cur = tabs[0];
  cur.result = { q: 'sin(30°)', r: safe('sin(30°)') };

  function safe(src) { try { return calculate(src); } catch (e) { return { kind: 'error', text: e.message }; } }
  function describe(r) { return r.kind === 'value' ? r.text : r.kind === 'solutions' ? r.text : r.kind === 'graph' ? 'Graph' : r.text; }

  /* ---------- graph dock ---------- */
  const dockEl = $('.qw__dock');
  const graph = new Graph(dockEl.querySelector('.qw__graph'), { closable: true, onClose: () => setDock(false) });
  let docked = false, lastPlan = null;
  function setDock(on) {
    docked = on;
    win.classList.toggle('is-docked', on);
    dockEl.hidden = !on;
    if (on) { refreshGraph(true); requestAnimationFrame(() => graph.draw()); }
  }
  function refreshGraph(force) {
    if (!docked && !force) return;
    const src = (input.value.trim() || cur.history[0]?.input || '').trim();
    if (!src) return;
    try {
      settings.degrees = cur.degrees;
      const plan = graphPlan(src);
      const labels = plan.labels || [plan.label];
      // the graph reads angles the way the tab does
      const deg = cur.degrees;
      const wrap = f => x => { const keep = settings.degrees; settings.degrees = deg; try { return f(x); } finally { settings.degrees = keep; } };
      lastPlan = plan;
      if (deg && graph.view.unit > 5 && graph.home.unit !== 2) { graph.home = { cx: 180, cy: 0, unit: 2 }; graph.view = { ...graph.home }; }
      if (!deg && graph.home.unit !== 40) { graph.home = { cx: 0, cy: 0, unit: 40 }; graph.view = { ...graph.home }; }
      graph.set(plan.curves.map((f, k) => ({ f: wrap(f), label: labels[k] || plan.label })), {
        shade: plan.shade, tangent: plan.tangent, title: plan.label,
        note: cur.mode === 'trigonometry' ? (deg ? 'x in degrees' : 'x in radians') : '',
      });
    } catch { /* half-typed: keep the last graph that worked */ }
  }

  /* ---------- rendering ---------- */
  function title(t) { const h = t.history[0]?.input; return !h ? 'New Tab' : h.length > 18 ? h.slice(0, 17) + '…' : h; }
  function renderTabs() {
    tabsEl.innerHTML = '';
    for (const t of tabs) {
      const b = document.createElement('div');
      b.className = 'qw__tab' + (t === cur ? ' is-on' : '');
      b.setAttribute('role', 'tab');
      b.setAttribute('aria-selected', String(t === cur));
      b.tabIndex = t === cur ? 0 : -1;
      b.innerHTML = `<span class="qw__tabico">${MODE_ICON[t.notes ? 'notes' : t.mode]}</span><span class="qw__tabname"></span><button type="button" class="qw__tabx" aria-label="Close tab">×</button>`;
      b.querySelector('.qw__tabname').textContent = title(t);
      b.addEventListener('click', e => {
        if (e.target.closest('.qw__tabx')) { closeTab(t); return; }
        select(t);
      });
      b.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); select(t); } });
      tabsEl.append(b);
    }
    const plus = document.createElement('button');
    plus.type = 'button'; plus.className = 'qw__plus'; plus.setAttribute('aria-label', 'New tab'); plus.title = 'New tab';
    plus.innerHTML = '<svg viewBox="0 0 16 16"><path d="M8 3v10M3 8h10"/></svg>';
    plus.addEventListener('click', () => { if (tabs.length >= 6) { toast('Six tabs is plenty for a demo'); return; } const t = tab(cur.mode); tabs.push(t); select(t); });
    tabsEl.append(plus);
  }
  function select(t) {
    cur.text = input.value;
    cur = t;
    input.value = t.text;
    settings.degrees = t.degrees;
    histEl.hidden = true; histBtn.setAttribute('aria-expanded', 'false'); histBtn.classList.remove('is-on');
    renderAll();
    refreshGraph();
  }
  function closeTab(t) {
    if (tabs.length === 1) { toast('Quadra always keeps one tab open'); return; }
    const i = tabs.indexOf(t);
    tabs.splice(i, 1);
    if (t === cur) select(tabs[Math.max(0, i - 1)]); else renderTabs();
  }
  function renderModes() {
    modesEl.querySelectorAll('button').forEach(b => {
      const on = b.dataset.mode === 'notes' ? cur.notes : !cur.notes && b.dataset.mode === cur.mode;
      b.classList.toggle('is-on', on);
      b.setAttribute('aria-checked', String(on));
    });
  }
  function renderKeys() {
    const rows = LEFT[cur.mode].map((l, r) => l.concat(RIGHT[r]));
    keysEl.innerHTML = '';
    keysEl.classList.add('is-swap');
    rows.flat().forEach(k => {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'qk qk--' + k.role + (k.act.graph ? ' qk--hi' : '') + (k.act.soon ? ' qk--soon' : '');
      b.innerHTML = '<span>' + (k.act.angle ? (cur.degrees ? 'DEG' : 'RAD') : k.label) + '</span>';
      if (k.help) { b.title = k.help; b.setAttribute('aria-label', k.act.angle ? (cur.degrees ? 'Angle unit: degrees' : 'Angle unit: radians') : k.help); }
      b._k = k;
      keysEl.append(b);
    });
    requestAnimationFrame(() => keysEl.classList.remove('is-swap'));
  }
  function renderResult(animate) {
    const r = cur.result;
    outA.classList.remove('pop', 'err', 'long');
    badge.hidden = !cur.approx;
    if (!r) { outQ.textContent = ''; outA.textContent = ''; outD.textContent = ''; return; }
    if (animate) void outA.offsetWidth;
    outQ.textContent = r.q;
    const res = r.r;
    outD.textContent = '';
    if (res.kind === 'error') { outA.textContent = res.text; outA.classList.add('err'); }
    else if (res.kind === 'value') {
      const ex = exactOn && res.exact;
      outA.textContent = (res.approxed ? '≈ ' : '= ') + (ex ? res.exact : res.text);
      if (ex) outD.textContent = '≈ ' + res.text;
      else if (res.exact && !/[π√]/.test(res.exact)) outD.textContent = '= ' + res.exact;
    } else { outA.textContent = res.text; outA.classList.add('long'); }
    if (animate) outA.classList.add('pop');
  }
  function renderHistory() {
    histEl.innerHTML = '';
    if (!cur.history.length) { histEl.innerHTML = '<p class="qh__empty">No history in this tab yet</p>'; return; }
    for (const h of cur.history) {
      const li = document.createElement('button');
      li.type = 'button'; li.className = 'qh__row';
      li.innerHTML = '<span></span><span></span>';
      li.firstChild.textContent = h.input; li.lastChild.textContent = h.out;
      li.addEventListener('click', () => { input.value = h.input; closeHistory(); run(); });
      histEl.append(li);
    }
  }
  function renderNotes() {
    const showNotes = cur.notes;
    calcEl.classList.toggle('is-notes', showNotes);
    notesEl.hidden = !showNotes;
    if (showNotes) { notesText.value = cur.notesText; computeNotes(); }
  }
  function renderAll() { renderTabs(); renderModes(); renderKeys(); renderResult(false); renderHistory(); renderNotes(); }

  /* ---------- notes: one sum a line, labels, // comments, and total ---------- */
  function computeNotes() {
    const lines = notesText.value.split('\n');
    notesOut.innerHTML = '';
    let run = [];
    for (const raw of lines) {
      const row = document.createElement('div');
      const line = raw.trim();
      let text = '';
      if (!line || line.startsWith('//')) { run = []; }
      else if (/^total$/i.test(line)) {
        const units = new Set(run.map(v => v.unit || ''));
        const sum = run.reduce((s, v) => s + v.value, 0);
        text = run.length ? format(sum) + (units.size === 1 && [...units][0] ? ' ' + [...units][0] : '') : '0';
        row.className = 'is-total';
        run = [];
      } else {
        const m = /^([^:]*[A-Za-z][^:]*):\s*(.*)$/.exec(line);
        const expr = m ? m[2] : line;
        try {
          const r = calculate(expr);
          if (r.kind === 'value') { text = r.text; run.push({ value: r.value, unit: r.unit }); }
          else text = r.text;
        } catch { text = ''; }
      }
      row.textContent = text || ' ';
      notesOut.append(row);
    }
    notesOut.scrollTop = notesText.scrollTop;
  }
  notesText.addEventListener('input', () => { cur.notesText = notesText.value; computeNotes(); });
  notesText.addEventListener('scroll', () => { notesOut.scrollTop = notesText.scrollTop; });

  /* ---------- calculating ---------- */
  function run() {
    const src = input.value.trim();
    if (!src) return;
    settings.degrees = cur.degrees;
    let r;
    try {
      r = calculate(src);
      if (r.kind === 'value' && cur.approx) {
        const v = Math.round(r.value * 10) / 10;
        r = { ...r, value: v, text: format(v) + (r.unit ? ' ' + r.unit : ''), exact: null, approxed: true };
        cur.approx = false;
      }
    } catch (e) {
      if (!(e instanceof QuadraError)) console.error(e);
      r = { kind: 'error', text: e.message };
    }
    cur.result = { q: src, r };
    renderResult(true);
    if (r.kind === 'error') {
      card.classList.remove('q-nudge', 'bad'); void card.offsetWidth;
      card.classList.add('bad'); if (!reduce.matches) card.classList.add('q-nudge');
      requestAnimationFrame(() => requestAnimationFrame(() => card.classList.remove('bad')));
      return;
    }
    cur.history = [{ input: src, out: describe(r) }, ...cur.history.filter(h => h.input !== src)].slice(0, 30);
    pulse(card);
    input.value = '';
    if (r.kind === 'graph') { if (cur.mode === 'algebra') { cur.mode = 'calculus'; renderModes(); renderKeys(); } setDock(true); }
    else refreshGraph();
    renderTabs();
    renderHistory();
  }

  /* ---------- typing into the field ---------- */
  function insert(s) {
    const a = input.selectionStart ?? input.value.length, b = input.selectionEnd ?? a;
    let text = s;
    // operators continue from the last answer, as in the app
    if (!input.value.trim() && /^ [×÷+−] $|^\^|^%$|^!$/.test(s) && cur.result?.r?.kind === 'value') text = cur.result.r.text.replace(/ .*$/, '') + s;
    input.value = input.value.slice(0, a) + text + input.value.slice(b);
    const box = text.indexOf('□');
    if (box >= 0) input.setSelectionRange(a + box, a + box + 1);
    else input.setSelectionRange(a + text.length, a + text.length);
    if (fine.matches) input.focus();
    refreshGraph();
  }
  input.addEventListener('keydown', e => {
    // Tab moves to the next empty box, like the app's templates
    if (e.key === 'Tab' && input.value.includes('□')) {
      const from = input.selectionEnd ?? 0;
      let k = input.value.indexOf('□', from);
      if (k < 0) k = input.value.indexOf('□');
      if (k >= 0) { e.preventDefault(); input.setSelectionRange(k, k + 1); }
    }
    if (e.key === 'Escape') { input.value = ''; refreshGraph(); }
    if (e.key === 'ArrowUp' && !input.value && cur.history[0]) { e.preventDefault(); input.value = cur.history[0].input; }
  });
  input.addEventListener('input', () => refreshGraph());
  $('#qform').addEventListener('submit', e => { e.preventDefault(); run(); });
  card.addEventListener('animationend', () => card.classList.remove('q-nudge'));

  keysEl.addEventListener('click', e => {
    const b = e.target.closest('button'); if (!b) return;
    const a = b._k.act;
    if (a.ins) insert(a.ins);
    else if (a.del) { const s = input.selectionStart ?? input.value.length, t = input.selectionEnd ?? s; if (s !== t) input.value = input.value.slice(0, s) + input.value.slice(t); else input.value = input.value.slice(0, Math.max(0, s - 1)).replace(/\s+$/, '') + input.value.slice(s); if (fine.matches) input.focus(); refreshGraph(); }
    else if (a.clear) { input.value = ''; cur.result = null; renderResult(false); if (fine.matches) input.focus(); }
    else if (a.go) run();
    else if (a.angle) { cur.degrees = !cur.degrees; settings.degrees = cur.degrees; renderKeys(); refreshGraph(); toast(cur.degrees ? 'Angles in degrees' : 'Angles in radians'); }
    else if (a.graph) { if (docked) setDock(false); else { if (!input.value.trim() && !cur.history[0]) { toast('Type a function first, like sin(x)'); return; } setDock(true); } }
    else if (a.soon) toast(a.soon);
  });

  modesEl.addEventListener('click', e => {
    const b = e.target.closest('button'); if (!b) return;
    const m = b.dataset.mode;
    if (m === 'notes') { cur.notes = true; closeHistory(); }
    else { cur.notes = false; cur.mode = m; }
    renderModes(); renderKeys(); renderNotes(); renderTabs();
    if (m !== 'notes' && fine.matches) input.focus();
  });

  /* ---------- history dropdown ---------- */
  function closeHistory() { histEl.hidden = true; histBtn.classList.remove('is-on'); histBtn.setAttribute('aria-expanded', 'false'); win.querySelector('[data-tool="history"]').classList.remove('is-on'); }
  function toggleHistory() {
    if (cur.notes) { toast('History lives in the calculator modes'); return; }
    const open = histEl.hidden;
    if (!open) { closeHistory(); return; }
    renderHistory();
    histEl.hidden = false; histBtn.classList.add('is-on'); histBtn.setAttribute('aria-expanded', 'true');
    win.querySelector('[data-tool="history"]').classList.add('is-on');
  }
  histBtn.addEventListener('click', toggleHistory);
  document.addEventListener('click', e => { if (!histEl.hidden && !e.target.closest('#qhist, #qhistbtn, [data-tool="history"]')) closeHistory(); });

  /* ---------- toolbar ---------- */
  let toastTimer;
  function toast(msg) {
    toastEl.textContent = msg;
    toastEl.classList.add('is-on');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toastEl.classList.remove('is-on'), 1800);
  }
  const pop = $('#qpop');
  function popover(button, items) {
    if (!pop.hidden && pop._from === button) { pop.hidden = true; return; }
    pop.innerHTML = '';
    for (const [label, value, insertText] of items) {
      const b = document.createElement('button');
      b.type = 'button';
      b.innerHTML = '<span></span><span></span>';
      b.firstChild.textContent = label; b.lastChild.textContent = value;
      b.addEventListener('click', () => { pop.hidden = true; if (cur.notes) { cur.notes = false; renderModes(); renderKeys(); renderNotes(); } insert(insertText); });
      pop.append(b);
    }
    const wr = win.getBoundingClientRect(), br = button.getBoundingClientRect();
    pop.style.top = (br.bottom - wr.top + 6) + 'px';
    pop.style.right = Math.max(8, wr.right - br.right) + 'px';
    pop.hidden = false; pop._from = button;
  }
  document.addEventListener('click', e => { if (!pop.hidden && !e.target.closest('#qpop, [data-tool="library"], [data-tool="units"]')) pop.hidden = true; });

  win.querySelector('.qw__tools').addEventListener('click', e => {
    const b = e.target.closest('button'); if (!b) return;
    const t = b.dataset.tool;
    if (t === 'history') toggleHistory();
    if (t === 'exact') { exactOn = !exactOn; b.classList.toggle('is-on', exactOn); b.setAttribute('aria-pressed', String(exactOn)); renderResult(false); toast(exactOn ? 'Exact answers on: π/4, √2/2, 1/7' : 'Decimal answers'); }
    if (t === 'approx') { cur.approx = !cur.approx; b.classList.toggle('is-on', cur.approx); renderResult(false); }
    if (t === 'library') popover(b, [['π', '3.14159265359', 'π'], ['e', '2.71828182846', 'e'], ['φ golden ratio', '1.61803398875', '((1 + √5)/2)'], ['c speed of light', '299792458 m/s', '299792458'], ['g gravity', '9.80665 m/s²', '9.80665'], ['Nₐ Avogadro', '6.02214076×10²³', '6.02214076e23']]);
    if (t === 'units') popover(b, [['Length', '5 km to mi', '5 km to mi'], ['Weight', '1.5 kg to lb', '1.5 kg to lb'], ['Temperature', '72 °F to °C', '72 °F to °C'], ['Volume', '2 gal to L', '2 gal to L'], ['Speed', '60 mph to km/h', '60 mph to km/h'], ['Data', '1.5 GB to MB', '1.5 GB to MB']]);
    if (t === 'copy') {
      const r = cur.result?.r;
      const text = r && r.kind !== 'error' ? (r.kind === 'value' ? (exactOn && r.exact) || r.text : r.text) : '';
      if (!text) { toast('Nothing to copy yet'); return; }
      navigator.clipboard?.writeText(text).then(() => toast('Copied ' + text), () => toast('Copy isn’t allowed here'));
    }
    if (t === 'pin') { b.classList.toggle('is-on'); toast(b.classList.contains('is-on') ? 'Pinned above other windows' : 'Unpinned'); }
    if (t === 'theme') {
      const light = win.dataset.theme !== 'light';
      win.dataset.theme = light ? 'light' : 'dark';
      b.setAttribute('aria-pressed', String(light));
      b.setAttribute('aria-label', light ? 'Switch to dark mode' : 'Switch to light mode');
      graph.draw();
    }
  });

  // ⌘G / Ctrl+G graphs, as in the app
  win.addEventListener('keydown', e => {
    if (!(e.metaKey || e.ctrlKey) || e.key.toLowerCase() !== 'g') return;
    e.preventDefault();
    const key = keysEl.querySelector('.qk--hi');
    if (key) key.click(); else setDock(!docked);
  });

  renderAll();
  return { setDock, graph, run, input, toast };
}
