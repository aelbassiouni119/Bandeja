// The welcome slides' animation engine. Everything on a slide is a pure function of its clock `t`:
// no CSS keyframes, no transitions, no timers. One requestAnimationFrame loop (in Intro.tsx) calls
// a scene's draw(root, t) and the scene writes styles straight onto the DOM nodes inside `root`.

export const clamp = (v: number, a: number, b: number) => Math.min(b, Math.max(a, v));
export const lerp = (a: number, b: number, k: number) => a + (b - a) * k;

export type Ease = (k: number) => number;
export const E = {
  lin: ((k) => k) as Ease,
  out: ((k) => 1 - Math.pow(1 - k, 3)) as Ease,
  inout: ((k) => (k < 0.5 ? 4 * k * k * k : 1 - Math.pow(-2 * k + 2, 3) / 2)) as Ease,
  back: ((k) => { const c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * Math.pow(k - 1, 3) + c1 * Math.pow(k - 1, 2); }) as Ease,
};
// eased 0→1 progress of a beat that starts at t0 and lasts d
export const P = (t: number, t0: number, d: number, e: Ease = E.out) => e(clamp((t - t0) / d, 0, 1));

export type Put = { x?: number; y?: number; r?: number; s?: number; sx?: number; sy?: number; op?: number };
export function put(el: HTMLElement | null, { x = 0, y = 0, r = 0, s = 1, sx, sy, op = 1 }: Put = {}) {
  if (!el) return;
  el.style.transform = `translate(${x}px,${y}px) rotate(${r}deg) scale(${sx ?? s},${sy ?? s})`;
  el.style.opacity = String(op);
}
export function fly(el: HTMLElement | null, t: number, t0: number, d: number, from: { x?: number; y?: number; r?: number; s?: number } = {}, ease: Ease = E.out) {
  const k = P(t, t0, d, ease), ko = P(t, t0, Math.min(d, 0.22), E.lin);
  put(el, { x: (from.x || 0) * (1 - k), y: (from.y || 0) * (1 - k), r: (from.r || 0) * (1 - k), s: 1 + ((from.s ?? 1) - 1) * (1 - k), op: ko });
}
export const pop = (el: HTMLElement | null, t: number, t0: number, d = 0.4) => put(el, { s: t < t0 ? 0.001 : P(t, t0, d, E.back), op: clamp((t - t0) / 0.1, 0, 1) });
export const cls = (el: Element | null, c: string, on: boolean) => el?.classList.toggle(c, !!on);
export const show = (el: HTMLElement | null, on: boolean) => { if (el) el.style.display = on ? '' : 'none'; };
export const quad = (p0: number[], c: number[], p1: number[], k: number): [number, number] => [
  (1 - k) * (1 - k) * p0[0] + 2 * (1 - k) * k * c[0] + k * k * p1[0],
  (1 - k) * (1 - k) * p0[1] + 2 * (1 - k) * k * c[1] + k * k * p1[1],
];

export const SLOW = 1.15;            // demos run ~15% slower than their beat sheet
export const HOLD = 1.5, FADE = 0.3; // loop: play, hold the end state, fade the screen, restart
export const W = 390, H = 844;       // the design canvas

// demo time for a looping scene, plus the phone-screen opacity
export function loop(t: number, D: number) {
  const Dr = D * SLOW, cyc = Dr + HOLD + FADE, n = Math.floor(t / cyc), k = t - n * cyc;
  if (k < Dr + HOLD) return { dt: Math.min(k, Dr) / SLOW, op: n > 0 && k < FADE ? k / FADE : 1 };
  return { dt: D, op: 1 - (k - Dr - HOLD) / FADE };
}

// q: a node of the slide by its data-el name
export const q = (root: HTMLElement, name: string) => root.querySelector<HTMLElement>(`[data-el="${name}"]`);

// an in-phone update sliding in at tin and away at tout
export const toast = (el: HTMLElement | null, t: number, tin: number, tout: number) => {
  const ki = P(t, tin, 0.4, E.back), ko = P(t, tout, 0.3, E.inout);
  put(el, { y: -70 * (1 - ki) - 70 * ko, op: t < tin ? 0 : Math.min(1, (t - tin) * 6) * (1 - ko) });
};
export const rate = (row: HTMLElement | null, v: number) => { if (row) [...row.children].forEach((b, i) => { cls(b, 'on', i + 1 === v); cls(b, 'fill', i + 1 < v); }); };

// ---------- the finger ----------
// targets are selectors inside the slide, or [x, y] in illustration space (390 wide)
export type Target = string | [number, number];
export type Finger = { pts: [number, Target][]; taps: number[]; out: number };

function posOf(root: HTMLElement, target: Target): [number, number] {
  if (Array.isArray(target)) return target;
  const ill = root.querySelector('.intro-ill'), el = root.querySelector(target);
  if (!ill || !el) return [W / 2, 200];
  const ir = ill.getBoundingClientRect(), r = el.getBoundingClientRect(), sc = ir.width / W || 1;
  return [(r.left + r.width / 2 - ir.left) / sc, (r.top + r.height / 2 - ir.top) / sc];
}
export function finger(root: HTMLElement, t: number, f: Finger | null) {
  const fe = q(root, 'finger'), rp = q(root, 'ripple');
  if (!fe || !rp) return;
  if (!f || t < f.pts[0][0] - 0.35 || t > f.out + 0.3) { fe.style.opacity = '0'; rp.style.opacity = '0'; return; }
  const pts = f.pts.map(([tt, tg]) => [tt, posOf(root, tg)] as [number, [number, number]]);
  let x: number, y: number;
  if (t <= pts[0][0]) { const k = P(t, pts[0][0] - 0.35, 0.35); x = pts[0][1][0] + 40 * (1 - k); y = pts[0][1][1] + 90 * (1 - k); }
  else if (t >= pts[pts.length - 1][0]) [x, y] = pts[pts.length - 1][1];
  else {
    let i = 0; while (t > pts[i + 1][0]) i++;
    const a = pts[i], b = pts[i + 1], k = E.inout(clamp((t - a[0]) / Math.min(b[0] - a[0], 0.55), 0, 1));
    x = lerp(a[1][0], b[1][0], k); y = lerp(a[1][1], b[1][1], k);
  }
  let s = 1, last: number | null = null;
  for (const tp of f.taps) { const d = t - tp; if (d >= -0.08 && d <= 0.12) s = Math.min(s, 1 - 0.2 * (1 - Math.abs(d - 0.02) / 0.1)); if (d >= 0 && d < 0.5) last = d; }
  const fin = clamp((t - (pts[0][0] - 0.35)) / 0.2, 0, 1), fout = 1 - clamp((t - f.out) / 0.3, 0, 1);
  fe.style.transform = `translate(${x}px,${y}px) scale(${clamp(s, 0.78, 1)})`; fe.style.opacity = String(0.95 * Math.min(fin, fout));
  if (last != null) { const k = last / 0.5; rp.style.transform = `translate(${x}px,${y}px) scale(${0.5 + 1.8 * E.out(k)})`; rp.style.opacity = String(0.7 * (1 - k)); }
  else rp.style.opacity = '0';
}

// ---------- scenes ----------
export type Scene = {
  key: string;
  D: number;          // demo length in seconds, before SLOW
  loop: boolean;
  draw: (root: HTMLElement, t: number) => void;
};

export const reduceMotion = () => typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches;

// Draw one slide at clock t. t === Infinity means the resting frame (reduced motion, or an inactive slide).
export function renderSlide(root: HTMLElement, sc: Scene, t: number, reduce: boolean) {
  const rest = reduce || t === Infinity;
  const cp = root.querySelector<HTMLElement>('.intro-copy');
  if (cp) {
    const k = rest ? 1 : P(t, 0.12, 0.45);
    cp.style.opacity = String(k); cp.style.transform = `translateY(${10 * (1 - k)}px)`;
    const hl = cp.querySelector<HTMLElement>('.intro-hl');
    if (hl) hl.style.transform = `scaleX(${rest ? 1 : P(t, 0.55, 0.45, E.inout)})`;
  }
  let dt: number, op = 1;
  if (rest) dt = sc.D;
  else if (sc.loop) ({ dt, op } = loop(t, sc.D));
  else dt = Math.min(t / SLOW, 99);
  const scr = q(root, 'scr'); if (scr) scr.style.opacity = String(op);
  sc.draw(root, dt);
  if (rest) root.querySelectorAll<HTMLElement>('[data-el=finger],[data-el=ripple]').forEach((e) => { e.style.opacity = '0'; });
}
