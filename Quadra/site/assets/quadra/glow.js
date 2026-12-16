/* Quadra's glowing border (Effects.swift): a crisp edge and a blurred halo, each with one slow band of
   light drifting across, and a pulse of light round the card for each answer. */
const reduce = matchMedia('(prefers-reduced-motion: reduce)');
const ringHTML = '<span class="ring"><i></i><svg aria-hidden="true"><path/><path/></svg></span>';

function halves(w, h, r) {
  // From the middle of the right edge to the middle of the left, one way down and one way up.
  const i = 1.5; w -= i * 2; h -= i * 2; r = Math.max(0, Math.min(r - i, h / 2, w / 2));
  const L = i, R = i + w, T = i, B = i + h, M = i + h / 2;
  return [
    `M${R} ${M}V${B - r}A${r} ${r} 0 0 1 ${R - r} ${B}H${L + r}A${r} ${r} 0 0 1 ${L} ${B - r}V${M}`,
    `M${R} ${M}V${T + r}A${r} ${r} 0 0 0 ${R - r} ${T}H${L + r}A${r} ${r} 0 0 0 ${L} ${T + r}V${M}`,
  ];
}

const shape = new ResizeObserver(entries => {
  for (const e of entries) {
    const g = e.target, r = parseFloat(getComputedStyle(g).borderTopLeftRadius) || 16;
    const d = halves(g.clientWidth, g.clientHeight, r);
    g.querySelectorAll('.ring svg').forEach((svg, k) => svg.querySelectorAll('path').forEach((p, j) => {
      p.setAttribute('d', d[j]); p.setAttribute('pathLength', '1'); p.setAttribute('transform', k === 0 ? 'translate(-1 -1)' : '');
    }));
  }
});
const seen = new IntersectionObserver(es => es.forEach(e => e.target.classList.toggle('paused', !e.isIntersecting)));

export function addGlow(elements) {
  for (const g of elements) {
    g.insertAdjacentHTML('beforeend', '<span class="edge"></span><span class="halo">' + ringHTML + '</span>' + ringHTML);
    shape.observe(g);
    seen.observe(g);
  }
}

/* One pulse, 0.9s: the stroke's end runs to 1, its start follows, then it fades */
const ease = t => t < .5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2;
const clamp = t => Math.max(0, Math.min(1, t));
const pulses = new Map();
export function pulse(g) {
  if (reduce.matches) return;
  const paths = g.querySelectorAll('.ring path');
  cancelAnimationFrame(pulses.get(g));
  const t0 = performance.now();
  const step = now => {
    const t = clamp((now - t0) / 900);
    const e = ease(clamp(t / .75)), s = ease(clamp((t - .2) / .8)), o = 1 - ease(clamp((t - .55) / .45));
    paths.forEach(p => { p.style.strokeDasharray = `${Math.max(0, e - s)} 3`; p.style.strokeDashoffset = -s; p.style.opacity = o; });
    if (t < 1) pulses.set(g, requestAnimationFrame(step));
  };
  pulses.set(g, requestAnimationFrame(step));
}
