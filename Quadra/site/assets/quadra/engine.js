/* Quadra's maths for the web page: a small, safe parser (no eval) that mirrors the app's syntax.
   Numbers, + − × ÷ ^ % ! °, brackets, π, e, ∞, x, trig and inverse trig, √, ln, log, abs, exp,
   root(n, x), log(b, x), d/dx(f), deriv(f, a), ∫(f, a, b), Σ(f, a, b), lim(f, a),
   equations and inequalities in x, and simple unit conversions ("5 km to mi"). */

export const settings = { degrees: false };

const toRad = v => settings.degrees ? v * Math.PI / 180 : v;
const fromRad = v => settings.degrees ? v * 180 / Math.PI : v;

const ONE = {
  sin: v => Math.sin(toRad(v)), cos: v => Math.cos(toRad(v)), tan: v => {
    const r = toRad(v), c = Math.cos(r);
    if (Math.abs(c) < 1e-12) return NaN;
    return Math.sin(r) / c;
  },
  asin: v => fromRad(Math.asin(v)), acos: v => fromRad(Math.acos(v)), atan: v => fromRad(Math.atan(v)),
  sqrt: Math.sqrt, ln: Math.log, abs: Math.abs, exp: Math.exp,
};

export class QuadraError extends Error {}
const fail = m => { throw new QuadraError(m); };

/* ---------- tokens ---------- */
const WORDS = ['deriv', 'sqrt', 'root', 'asin', 'acos', 'atan', 'sin', 'cos', 'tan', 'ddx', 'int', 'sum', 'lim',
  'ln', 'log', 'abs', 'exp', 'inf', 'pi', 'π', 'e', 'x', 'y'];
const WORD_RE = new RegExp('^(' + WORDS.join('|') + ')');

function normalise(src) {
  return src
    .replace(/[×·∙]/g, '*').replace(/÷/g, '/').replace(/[−–]/g, '-').replace(/\*\*/g, '^')
    .replace(/(sin|cos|tan)⁻¹/g, 'a$1').replace(/arc(sin|cos|tan)/g, 'a$1')
    .replace(/d\/dx|d⁄dx/g, 'ddx').replace(/∫/g, 'int').replace(/Σ/g, 'sum').replace(/∞/g, 'inf')
    .replace(/√/g, 'sqrt').replace(/<=/g, '≤').replace(/>=/g, '≥').replace(/²/g, '^2').replace(/³/g, '^3');
}

function tokenize(src) {
  const s = normalise(src);
  if (s.includes('□')) fail('Fill in the empty boxes first');
  const out = [];
  let i = 0;
  while (i < s.length) {
    const c = s[i];
    if (/\s/.test(c)) { i++; continue; }
    const num = /^(\d+\.?\d*|\.\d+)(e[+-]?\d+)?/i.exec(s.slice(i));
    if (num && !/^e[a-z]/i.test(s.slice(i + num[1].length))) {
      out.push({ n: parseFloat(num[0]) }); i += num[0].length; continue;
    }
    if (num) { out.push({ n: parseFloat(num[1]) }); i += num[1].length; continue; }
    const word = WORD_RE.exec(s.slice(i));
    if (word) {
      const w = word[0];
      if (w === 'pi' || w === 'π') out.push({ n: Math.PI });
      else if (w === 'e') out.push({ n: Math.E });
      else if (w === 'inf') out.push({ n: Infinity });
      else if (w === 'x' || w === 'y') out.push({ v: w });
      else out.push({ w });
      i += w.length; continue;
    }
    if ('+-*/^()%°!,=<>≤≥'.includes(c)) { out.push({ o: c }); i++; continue; }
    if (c === 'i' && !/[a-z]/i.test(s[i + 1] || '')) fail('Complex numbers are in the Mac app');
    fail(`Quadra doesn't know “${c}” here`);
  }
  // implicit multiplication: 2π, 3(4), (1)(2), 2sin(x), 2x, x(x+1)
  const t = [];
  for (const k of out) {
    const p = t[t.length - 1];
    const leftEnds = p && (p.n !== undefined || p.v || p.o === ')' || p.o === '%' || p.o === '°' || p.o === '!');
    const rightStarts = k.n !== undefined || k.v || k.w || k.o === '(';
    if (leftEnds && rightStarts) t.push({ o: '*' });
    t.push(k);
  }
  return t;
}

/* ---------- parser: tokens to a tree ---------- */
function parse(tokens) {
  let i = 0;
  const is = o => tokens[i] && tokens[i].o === o;
  function expr() {
    let a = term();
    while (is('+') || is('-')) { const op = tokens[i++].o; a = { k: 'bin', op, a, b: term() }; }
    return a;
  }
  function term() {
    let a = unary();
    while (is('*') || is('/')) { const op = tokens[i++].o; a = { k: 'bin', op, a, b: unary() }; }
    return a;
  }
  function unary() {
    if (is('-')) { i++; return { k: 'neg', a: unary() }; }
    if (is('+')) { i++; return unary(); }
    return power();
  }
  function power() {
    const b = postfix();
    if (is('^')) { i++; return { k: 'bin', op: '^', a: b, b: unary() }; }
    return b;
  }
  function postfix() {
    let a = atom();
    while (is('%') || is('°') || is('!')) a = { k: 'post', op: tokens[i++].o, a };
    return a;
  }
  function args() {
    if (!is('(')) return [power()];
    i++;
    const list = [expr()];
    while (is(',')) { i++; list.push(expr()); }
    if (!is(')')) fail('Missing “)”');
    i++;
    return list;
  }
  function atom() {
    const k = tokens[i++];
    if (!k) fail('The expression ends too soon');
    if (k.n !== undefined) return { k: 'num', v: k.n };
    if (k.v) return { k: 'var', name: k.v };
    if (k.w) return { k: 'call', f: k.w, args: args() };
    if (k.o === '(') {
      const v = expr();
      if (is(',')) fail('Commas go inside a function, like ∫(x^2, 0, 3)');
      if (!is(')')) fail('Missing “)”');
      i++;
      return v;
    }
    fail('Check the expression');
  }
  function top() {
    const v = expr();
    if (i < tokens.length) fail(is(')') ? 'Missing “(”' : is(',') ? 'Commas go inside a function' : 'Check the expression');
    return v;
  }
  return top();
}

/* ---------- numerical helpers ---------- */
function gamma(z) {
  if (z < 0.5) return Math.PI / (Math.sin(Math.PI * z) * gamma(1 - z));
  z -= 1;
  const g = 7, c = [0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313,
    -176.61503916999185, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7];
  let x = c[0];
  for (let k = 1; k < g + 2; k++) x += c[k] / (z + k);
  const t = z + g + 0.5;
  return Math.sqrt(2 * Math.PI) * t ** (z + 0.5) * Math.exp(-t) * x;
}
function factorial(n) {
  if (n < 0 && Number.isInteger(n)) fail('Factorial needs a number 0 or above');
  if (n > 170) fail('The answer is too large');
  if (Number.isInteger(n)) { let r = 1; for (let k = 2; k <= n; k++) r *= k; return r; }
  return gamma(n + 1);
}
export function derivative(f, a) {
  const h = 1e-5 * Math.max(1, Math.abs(a));
  return (f(a + h) - f(a - h)) / (2 * h);
}
// Tanh-sinh quadrature: exact to about 12 figures for smooth functions, and it never evaluates the
// ends, so 1/√x from 0 and the infinite ranges (mapped onto [0, 1)) work too.
function tanhSinh(f, a, b) {
  const c = (a + b) / 2, r = (b - a) / 2, h = 1 / 32;
  let s = 0;
  for (let k = -110; k <= 110; k++) {
    const t = k * h, u = Math.PI / 2 * Math.sinh(t), ch = Math.cosh(u);
    const x = c + r * Math.tanh(u), w = r * Math.PI / 2 * Math.cosh(t) / (ch * ch);
    if (x <= a || x >= b || w === 0) continue;
    const v = f(x);
    if (Number.isFinite(v)) s += v * w;
  }
  return s * h;
}
function pieces(f, a, b) {
  // Long ranges are split so a wiggly function (sin over [0, 100]) is sampled finely enough.
  const n = Math.min(400, Math.max(1, Math.ceil((b - a) / 2)));
  let s = 0;
  for (let k = 0; k < n; k++) s += tanhSinh(f, a + (b - a) * k / n, a + (b - a) * (k + 1) / n);
  return s;
}
export function integrate(f, a, b) {
  if (a === b) return 0;
  if (a > b) return -integrate(f, b, a);
  if (a === -Infinity && b === Infinity) return integrate(f, -Infinity, 0) + integrate(f, 0, Infinity);
  // Infinite ends: x = a + s·t/(1−t), scaled by the finite end so a far tail is sampled where it lives.
  if (b === Infinity) { const s = Math.max(1, Math.abs(a)); return tanhSinh(t => { const d = 1 - t; return f(a + s * t / d) * s / (d * d); }, 0, 1); }
  if (a === -Infinity) { const s = Math.max(1, Math.abs(b)); return tanhSinh(t => { const d = 1 - t; return f(b - s * t / d) * s / (d * d); }, 0, 1); }
  return pieces(f, a, b);
}
function sumOver(f, a, b) {
  if (!Number.isInteger(a) || (Number.isFinite(b) && !Number.isInteger(b))) fail('Σ runs over whole numbers, like Σ(x^2, 1, 10)');
  let s = 0;
  if (b === Infinity) {
    // Partial sums with the tail estimated by an integral (Euler–Maclaurin); two cut-offs must agree.
    let partial = 0, k = a;
    const at = n => { for (; k <= n; k++) partial += f(k); return partial + integrate(f, n + 0.5, Infinity); };
    const c1 = at(a + 2e4), c2 = at(a + 2e5);
    if (Number.isFinite(c2) && Math.abs(c1 - c2) < 1e-7 * Math.max(1, Math.abs(c2))) return c2;
    fail('This sum doesn’t settle on a value');
  }
  if (b - a > 1e6) fail('Σ is limited to a million terms on this page');
  for (let k = a; k <= b; k++) s += f(k);
  return s;
}
function limit(f, a) {
  if (a === Infinity || a === -Infinity) {
    const s = Math.sign(a), v1 = f(s * 1e6), v2 = f(s * 1e8);
    if (Math.abs(v1 - v2) < 1e-4 * Math.max(1, Math.abs(v2))) return v2;
    if (Math.abs(v2) > Math.abs(v1) * 10) return Math.sign(v2) * Infinity;
    fail('The limit doesn’t settle on a value');
  }
  const side = dir => {
    let last;
    for (const h of [1e-3, 1e-4, 1e-5, 1e-6, 1e-7]) last = f(a + dir * h);
    return last;
  };
  const l = side(-1), r = side(1);
  if (!Number.isFinite(l) && !Number.isFinite(r) && Math.sign(l) === Math.sign(r)) return l;
  if (Math.abs(l - r) > 1e-4 * Math.max(1, Math.abs(l), Math.abs(r))) fail('The limit doesn’t exist: left and right differ');
  return (l + r) / 2;
}

/* ---------- compiling the tree to a function of x ---------- */
export function usesX(node) {
  switch (node.k) {
    case 'var': return node.name === 'x';
    case 'num': return false;
    case 'neg': case 'post': return usesX(node.a);
    case 'bin': return usesX(node.a) || usesX(node.b);
    case 'call':
      if (['deriv', 'int', 'sum', 'lim'].includes(node.f)) return node.args.slice(1).some(usesX);
      return node.args.some(usesX);
  }
  return false;
}

function compile(node) {
  switch (node.k) {
    case 'num': { const v = node.v; return () => v; }
    case 'var':
      if (node.name === 'y') fail('Use y on its own, as y = f(x), to graph');
      return x => { if (x === undefined) fail('Give x a value, or graph it'); return x; };
    case 'neg': { const a = compile(node.a); return x => -a(x); }
    case 'post': {
      const a = compile(node.a);
      if (node.op === '%') return x => a(x) / 100;
      if (node.op === '!') return x => factorial(a(x));
      return x => settings.degrees ? a(x) : a(x) * Math.PI / 180;
    }
    case 'bin': {
      const a = compile(node.a), b = compile(node.b);
      switch (node.op) {
        case '+': return x => a(x) + b(x);
        case '-': return x => a(x) - b(x);
        case '*': return x => a(x) * b(x);
        case '/': return x => a(x) / b(x);
        case '^': return x => {
          const base = a(x), p = b(x);
          if (base < 0 && !Number.isInteger(p)) {
            // Odd roots of negatives stay real, like the app: (−8)^(1/3) = −2.
            const inv = 1 / p, n = Math.round(inv);
            if (Math.abs(inv - n) < 1e-9 && n % 2) return -((-base) ** p);
          }
          return base ** p;
        };
      }
    }
    // falls through only for calls
    case 'call': {
      const n = node.args.length, f = node.f;
      const need = (count, how) => { if (n !== count) fail(`${how}`); };
      if (ONE[f]) { need(1, `${f} takes one value`); const a = compile(node.args[0]); return x => ONE[f](a(x)); }
      if (f === 'log') {
        if (n === 1) { const a = compile(node.args[0]); return x => Math.log10(a(x)); }
        need(2, 'log takes log(base, x)');
        const b = compile(node.args[0]), a = compile(node.args[1]);
        return x => Math.log(a(x)) / Math.log(b(x));
      }
      if (f === 'root') {
        need(2, 'root takes root(n, x)');
        const k = compile(node.args[0]), a = compile(node.args[1]);
        return x => { const nn = k(x), v = a(x); return v < 0 && Number.isInteger(nn) && nn % 2 ? -((-v) ** (1 / nn)) : v ** (1 / nn); };
      }
      if (f === 'ddx') { need(1, 'd/dx takes one function, like d/dx(x^3)'); const g = compile(node.args[0]); return x => derivative(g, x === undefined ? fail('d/dx gives a function: graph it, or use f′(a) for a value') : x); }
      if (f === 'deriv') { need(2, 'f′(a) takes deriv(f, a)'); const g = compile(node.args[0]), a = compile(node.args[1]); return x => derivative(g, a(x)); }
      if (f === 'int') { need(3, '∫ takes ∫(f, a, b)'); const g = compile(node.args[0]), a = compile(node.args[1]), b = compile(node.args[2]); return x => integrate(g, a(x), b(x)); }
      if (f === 'sum') { need(3, 'Σ takes Σ(f, a, b)'); const g = compile(node.args[0]), a = compile(node.args[1]), b = compile(node.args[2]); return x => sumOver(g, a(x), b(x)); }
      if (f === 'lim') { need(2, 'lim takes lim(f, a)'); const g = compile(node.args[0]), a = compile(node.args[1]); return x => limit(g, a(x)); }
      fail('Check the expression');
    }
  }
  fail('Check the expression');
}

/* ---------- public API ---------- */

/** Compiles an expression in x to a plain function that returns NaN instead of throwing. */
export function fn(src) {
  const node = parse(tokenize(src));
  const f = compile(node);
  return Object.assign(x => { try { return f(x); } catch { return NaN; } }, { node, src });
}

/** Splits "lhs = rhs" (or < ≤ > ≥) at the top level. */
function splitRelation(src) {
  const t = tokenize(src);
  let depth = 0;
  for (let k = 0; k < t.length; k++) {
    const o = t[k].o;
    if (o === '(') depth++;
    else if (o === ')') depth--;
    else if (depth === 0 && '=<>≤≥'.includes(o || '#')) return { op: o, left: t.slice(0, k), right: t.slice(k + 1) };
  }
  return { tokens: t };
}

/** Real roots of g in [lo, hi], by sampling for sign changes and near-touches, then bisection. */
export function roots(g, lo = -100, hi = 100, steps = 8000) {
  const found = [];
  const add = r => { if (!found.some(v => Math.abs(v - r) < 1e-6 * Math.max(1, Math.abs(r)))) found.push(r); };
  let px = lo, py = g(lo);
  const dx = (hi - lo) / steps;
  for (let k = 1; k <= steps; k++) {
    const x = lo + k * dx, y = g(x);
    if (Number.isFinite(py) && Number.isFinite(y)) {
      if (py === 0) add(px);
      else if (Math.sign(py) !== Math.sign(y) && y !== 0) {
        let a = px, b = x, fa = py;
        for (let n = 0; n < 80; n++) { const m = (a + b) / 2, fm = g(m); if (Math.sign(fm) === Math.sign(fa)) { a = m; fa = fm; } else b = m; }
        const r = (a + b) / 2;
        // A jump through an asymptote (1/x) is not a root.
        if (Math.abs(g(r)) < 1e-6 * Math.max(1, Math.abs(py), Math.abs(y))) add(r);
      }
    }
    px = x; py = y;
  }
  if (Number.isFinite(py) && py === 0) add(px);
  // Touching roots (x^2 = 0): local minima of |g| that reach zero.
  for (let k = 1; k < steps; k++) {
    const x0 = lo + (k - 1) * dx, x1 = lo + k * dx, x2 = lo + (k + 1) * dx;
    const a = Math.abs(g(x0)), b = Math.abs(g(x1)), c = Math.abs(g(x2));
    if (b <= a && b <= c && b < 1e-3) {
      let l = x0, r = x2;
      for (let n = 0; n < 60; n++) { const m1 = l + (r - l) / 3, m2 = r - (r - l) / 3; if (Math.abs(g(m1)) < Math.abs(g(m2))) r = m2; else l = m1; }
      const m = (l + r) / 2;
      if (Math.abs(g(m)) < 1e-9) add(m);
    }
  }
  return found.sort((a, b) => a - b).map(clean);
}

function clean(v) {
  const r = Math.round(v);
  if (Math.abs(v - r) < 1e-9) return r;
  return parseFloat(v.toPrecision(12));
}

export function format(v) {
  if (v === Infinity) return '∞';
  if (v === -Infinity) return '−∞';
  if (Math.abs(v) < 1e-12) return '0';
  if (Math.abs(v) >= 1e15 || Math.abs(v) < 1e-6) {
    const [m, x] = v.toExponential(11).split('e');
    return `${parseFloat(m)}×10^${parseInt(x)}`.replace(/-/g, '−');
  }
  return String(parseFloat(v.toPrecision(12))).replace('-', '−');
}

/** Exact forms like the app's Exact answers: fractions, multiples of π, and surds. */
export function exact(v) {
  if (!Number.isFinite(v) || Number.isInteger(v)) return null;
  const sign = v < 0 ? '−' : '', a = Math.abs(v);
  const frac = (n, q, unit) => {
    const top = (n === 1 && unit ? '' : n) + unit;
    return q === 1 ? sign + top : `${sign}${top}/${q}`;
  };
  const near = (x, q) => { const n = Math.round(x * q); return n > 0 && Math.abs(x * q - n) < 1e-9 * q ? n : 0; };
  for (let q = 2; q <= 64; q++) { const n = near(a, q); if (n && gcd(n, q) === 1) return frac(n, q, ''); }
  for (let q = 1; q <= 12; q++) { const n = near(a / Math.PI, q); if (n && gcd(n, q) === 1) return frac(n, q, 'π'); }
  for (const k of [2, 3, 5, 6, 7]) for (let q = 1; q <= 12; q++) { const n = near(a / Math.sqrt(k), q); if (n && gcd(n, q) === 1) return frac(n, q, '√' + k); }
  return null;
}
const gcd = (a, b) => b ? gcd(b, a % b) : a;

/* ---------- units ("5 km to mi") ---------- */
const UNITS = {
  // length, metres
  mm: ['L', 1e-3], cm: ['L', 1e-2], m: ['L', 1], km: ['L', 1e3], in: ['L', 0.0254], ft: ['L', 0.3048], yd: ['L', 0.9144], mi: ['L', 1609.344],
  // mass, kilograms
  mg: ['M', 1e-6], g: ['M', 1e-3], kg: ['M', 1], oz: ['M', 0.028349523125], lb: ['M', 0.45359237], st: ['M', 6.35029318],
  // time, seconds
  ms: ['T', 1e-3], s: ['T', 1], min: ['T', 60], h: ['T', 3600], hr: ['T', 3600], day: ['T', 86400], days: ['T', 86400], wk: ['T', 604800],
  // volume, litres
  ml: ['V', 1e-3], mL: ['V', 1e-3], l: ['V', 1], L: ['V', 1], cup: ['V', 0.2365882365], pt: ['V', 0.473176473], qt: ['V', 0.946352946], gal: ['V', 3.785411784],
  // speed, m/s
  'km/h': ['S', 1 / 3.6], kph: ['S', 1 / 3.6], mph: ['S', 0.44704], 'm/s': ['S', 1], kn: ['S', 0.514444],
  // data, bytes
  B: ['D', 1], KB: ['D', 1e3], MB: ['D', 1e6], GB: ['D', 1e9], TB: ['D', 1e12],
};
const TEMPS = { '°C': 'C', C: 'C', '°F': 'F', F: 'F', K: 'K' };
const toK = { C: v => v + 273.15, F: v => (v - 32) * 5 / 9 + 273.15, K: v => v };
const fromK = { C: v => v - 273.15, F: v => (v - 273.15) * 9 / 5 + 32, K: v => v };

function convert(src) {
  const m = /^(.*?)\s*(°?[A-Za-z/]+)\s+(?:to|in)\s+(°?[A-Za-z/]+)\s*$/.exec(src.trim());
  if (!m) return null;
  const [, amount, from, to] = m;
  const value = () => { const f = fn(amount); const v = f(undefined); if (!Number.isFinite(v)) fail('Check the amount'); return v; };
  if (TEMPS[from] && TEMPS[to]) return { value: fromK[TEMPS[to]](toK[TEMPS[from]](value())), unit: to.startsWith('°') || to === 'K' ? to : '°' + to };
  const a = UNITS[from], b = UNITS[to];
  if (!a || !b) return null;
  if (a[0] !== b[0]) fail(`Can't convert ${from} to ${to}`);
  return { value: value() * a[1] / b[1], unit: to };
}

/**
 * Works out one line the way the calculator does. Returns one of:
 *   { kind: 'value', value, text, exact? }
 *   { kind: 'solutions', text }            equations and inequalities in x
 *   { kind: 'graph', expr, text }          y = f(x), or an expression in x
 * and throws QuadraError with a friendly message otherwise.
 */
export function calculate(src) {
  src = src.trim();
  if (!src) fail('Enter an expression');
  const conv = /\s(to|in)\s/.test(src) ? convert(src) : null;
  if (conv) return { kind: 'value', value: conv.value, text: `${format(conv.value)} ${conv.unit}`, unit: conv.unit };

  const rel = splitRelation(src);
  if (rel.tokens) {
    const node = parse(rel.tokens);
    if (usesX(node)) return { kind: 'graph', expr: src, text: 'Press ⌁ to graph it' };
    let v = compile(node)(undefined);
    if (Number.isNaN(v)) fail('The answer is undefined');
    // Numerical calculus is good to about ten figures; don't show the noise past that.
    if (node.k === 'call' && ['deriv', 'int', 'sum', 'lim'].includes(node.f) && Number.isFinite(v)) v = parseFloat(v.toPrecision(10));
    if (!Number.isFinite(v) && !['int', 'sum', 'lim'].includes(node.f)) fail('The answer is too large');
    return { kind: 'value', value: v, text: format(v), exact: exact(v) };
  }

  const L = parse(rel.left), R = parse(rel.right);
  if (rel.op === '=' && L.k === 'var' && L.name === 'y') {
    const expr = src.slice(src.indexOf('=') + 1).trim();
    return { kind: 'graph', expr, text: 'Press ⌁ to graph it' };
  }
  const lf = compile(L), rf = compile(R);
  const g = x => { try { return lf(x) - rf(x); } catch { return NaN; } };
  if (!usesX(L) && !usesX(R)) {
    const d = g(undefined), eq = Math.abs(d) < 1e-9;
    const truth = { '=': eq, '<': d < 0 && !eq, '>': d > 0 && !eq, '≤': d < 0 || eq, '≥': d > 0 || eq }[rel.op];
    return { kind: 'solutions', text: truth ? 'True' : 'False' };
  }
  // An identity, like sin(x)^2 + cos(x)^2 = 1, holds everywhere.
  const probe = [-7.3, -2.1, -0.4, 0.3, 1.7, 3.9, 8.2];
  if (probe.every(x => Math.abs(g(x)) < 1e-9)) {
    const holdsEq = rel.op === '=' || rel.op === '≤' || rel.op === '≥';
    return { kind: 'solutions', text: holdsEq ? 'Every real x' : 'No real solutions' };
  }
  const rs = roots(g);
  if (rel.op === '=') {
    if (!rs.length) return { kind: 'solutions', text: 'No real solutions between −100 and 100' };
    const show = r => 'x = ' + (exact(r) || format(r));
    if (rs.length <= 6) return { kind: 'solutions', text: rs.map(show).join(', ') };
    const near = [...rs].sort((p, q) => Math.abs(p) - Math.abs(q)).slice(0, 4).sort((p, q) => p - q);
    return { kind: 'solutions', text: `${near.map(show).join(', ')} and ${rs.length - 4} more between −100 and 100` };
  }
  // Inequalities: test each stretch between the roots.
  const holds = x => { const d = g(x); return { '<': d < 0, '>': d > 0, '≤': d <= 1e-12, '≥': d >= -1e-12 }[rel.op]; };
  const strict = rel.op === '<' || rel.op === '>';
  const cuts = [-Infinity, ...rs, Infinity];
  const parts = [];
  for (let k = 0; k < cuts.length - 1; k++) {
    const a = cuts[k], b = cuts[k + 1];
    const mid = a === -Infinity ? (b === Infinity ? 0 : b - 1) : b === Infinity ? a + 1 : (a + b) / 2;
    if (holds(mid)) parts.push([a, b]);
  }
  // join neighbours that meet at a root which itself satisfies a non-strict inequality
  const merged = [];
  for (const p of parts) {
    const last = merged[merged.length - 1];
    if (last && last[1] === p[0] && !strict) last[1] = p[1]; else merged.push([...p]);
  }
  if (!merged.length) return { kind: 'solutions', text: rs.length && !strict ? rs.map(r => 'x = ' + format(r)).join(', ') : 'No real solutions' };
  const lt = strict ? '<' : '≤', gt = strict ? '>' : '≥';
  const show = v => exact(v) || format(v);
  const text = merged.map(([a, b]) => {
    if (a === -Infinity && b === Infinity) return 'Every real x';
    if (a === -Infinity) return `x ${lt} ${show(b)}`;
    if (b === Infinity) return `x ${gt} ${show(a)}`;
    return `${show(a)} ${lt} x ${lt} ${show(b)}`;
  }).join(' or ');
  return { kind: 'solutions', text };
}

/** What the graph key draws for an input, as the app does: the function, plus shading or a tangent. */
export function graphPlan(src) {
  src = src.trim();
  let body = src;
  const eq = /^y\s*=/.exec(src);
  if (eq) body = src.slice(eq[0].length);
  const node = parse(tokenize(body));
  const sourceOf = n => n.k === 'call' ? n : null;
  const call = sourceOf(node);
  const piece = n => fnFromNode(n);
  if (call && call.f === 'int' && call.args.length === 3) {
    const a = compile(call.args[1])(), b = compile(call.args[2])();
    return { curves: [piece(call.args[0])], shade: Number.isFinite(a) && Number.isFinite(b) ? { a, b } : null, label: src };
  }
  if (call && call.f === 'deriv' && call.args.length === 2) {
    return { curves: [piece(call.args[0])], tangent: compile(call.args[1])(), label: src };
  }
  if (call && (call.f === 'lim' || call.f === 'sum') ) return { curves: [piece(call.args[0])], label: src };
  if (call && call.f === 'ddx') return { curves: [piece(call.args[0]), piece(node)], label: src, labels: [stringify(call.args[0]), src] };
  if (!usesX(node)) {
    const v = compile(node)();
    return { curves: [Object.assign(() => v, { node })], label: src };
  }
  return { curves: [piece(node)], label: src };
}
function fnFromNode(node) {
  const f = compile(node);
  return Object.assign(x => { try { return f(x); } catch { return NaN; } }, { node });
}
function stringify(n) {
  switch (n.k) {
    case 'num': return n.v === Math.PI ? 'π' : n.v === Math.E ? 'e' : format(n.v);
    case 'var': return n.name;
    case 'neg': return '−' + stringify(n.a);
    case 'post': return stringify(n.a) + n.op;
    case 'bin': return `${stringify(n.a)} ${{ '*': '×', '/': '÷', '-': '−' }[n.op] || n.op} ${stringify(n.b)}`.replace(/ \^ /g, '^');
    case 'call': return `${n.f}(${n.args.map(stringify).join(', ')})`;
  }
  return '';
}
