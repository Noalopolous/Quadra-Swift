/* Graphing mode, hands on: up to four functions, the area under the first between two x values,
   and its tangent at a point, all redrawn as you type. */

import { fn, graphPlan, settings } from './engine.js';
import { Graph, CURVE_COLOURS } from './graph.js';

const PRESETS = [
  ['Cubic', ['x^3 − 3x']],
  ['Waves', ['sin(x)', 'cos(2x)']],
  ['Asymptote', ['1/(x − 1)']],
  ['Bell curve', ['e^(−x^2)']],
  ['Where they meet', ['x^2 − 2', 'x']],
];

export function mountLab(root) {
  const list = root.querySelector('.gl__fns'), add = root.querySelector('.gl__add');
  const area = root.querySelector('#gl-area'), from = root.querySelector('#gl-from'), to = root.querySelector('#gl-to');
  const tan = root.querySelector('#gl-tan'), at = root.querySelector('#gl-at');
  const graph = new Graph(root.querySelector('.gl__graph'), { hint: 'Drag to pan · pinch or ⌘ scroll to zoom · hover for points' });
  graph.home = { cx: 0, cy: 0, unit: 48 };
  graph.view = { ...graph.home };

  function row(value) {
    const k = list.children.length;
    const li = document.createElement('li');
    li.className = 'gl__fn';
    li.innerHTML = `<span class="gl__sw" style="background:${CURVE_COLOURS[k]}"></span>
      <label><span>y =</span><input type="text" spellcheck="false" autocapitalize="off" autocomplete="off" enterkeyhint="done" aria-label="Function ${k + 1}"></label>
      <button type="button" class="gl__rm" aria-label="Remove function ${k + 1}" title="Remove">×</button>
      <p class="gl__err" aria-live="polite"></p>`;
    const input = li.querySelector('input');
    input.value = value;
    input.addEventListener('input', update);
    li.querySelector('.gl__rm').addEventListener('click', () => { li.remove(); recolour(); update(); });
    list.append(li);
    return input;
  }
  function recolour() {
    [...list.children].forEach((li, k) => {
      li.querySelector('.gl__sw').style.background = CURVE_COLOURS[k];
      li.querySelector('input').setAttribute('aria-label', `Function ${k + 1}`);
    });
    add.hidden = list.children.length >= 4;
    list.querySelectorAll('.gl__rm').forEach(b => { b.hidden = list.children.length === 1; });
  }

  const num = el => { try { const v = fn(el.value)(); return Number.isFinite(v) ? v : NaN; } catch { return NaN; } };
  function update() {
    settings.degrees = false;
    const curves = [];
    for (const li of list.children) {
      const input = li.querySelector('input'), err = li.querySelector('.gl__err');
      const src = input.value.trim();
      err.textContent = '';
      li.classList.remove('is-bad');
      if (!src) continue;
      try {
        const plan = graphPlan(src);
        curves.push({ f: plan.curves[0], label: src.replace(/^y\s*=\s*/, '') });
      } catch (e) {
        err.textContent = e.message;
        li.classList.add('is-bad');
      }
    }
    graph.set(curves, {
      title: curves.length ? curves.map(c => c.label).join('  ·  ') : 'Type a function',
      shade: area.checked ? { a: num(from), b: num(to) } : null,
      tangent: tan.checked ? num(at) : null,
    });
  }

  add.addEventListener('click', () => { const i = row(''); recolour(); i.focus(); });
  for (const el of [area, from, to, tan, at]) el.addEventListener('input', update);
  root.querySelector('.gl__presets').addEventListener('click', e => {
    const b = e.target.closest('button'); if (!b) return;
    const preset = PRESETS[+b.dataset.k];
    list.innerHTML = '';
    preset[1].forEach(v => row(v));
    recolour();
    graph.view = { ...graph.home };
    root.querySelectorAll('.gl__presets button').forEach(x => x.setAttribute('aria-pressed', String(x === b)));
    update();
  });
  root.querySelector('.gl__presets').innerHTML = PRESETS.map(([name], k) => `<button type="button" data-k="${k}" aria-pressed="${k === 0}">${name}</button>`).join('');

  row(PRESETS[0][1][0]);
  recolour();
  update();
  return graph;
}
