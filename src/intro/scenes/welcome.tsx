import { Ball } from './bits';
import type { SceneMod } from './bits';
import { E, P, clamp, lerp, put, q, quad } from '../engine';

// 1 · A padel ball bounces off the glass and turns into the logo (plays once, then drifts).
export const welcome: SceneMod = {
  scene: { key: 'welcome', D: 3.0, loop: false, draw(sl, t) {
    ([['cOut', 0], ['cSvc', 0.25], ['cMid', 0.4], ['cNet', 0.5]] as [string, number][]).forEach(([k, d]) => { const e = q(sl, k); if (e) e.style.strokeDashoffset = String(1 - P(t, d, 0.9)); });
    const dim = P(t, 2.2, 0.7, E.inout); const court = q(sl, 'court'); if (court) court.style.opacity = String(1 - 0.65 * dim);
    const glass = q(sl, 'glass'); if (glass) glass.style.opacity = String((0.05 + (t >= 0.95 ? 0.5 * Math.max(0, 1 - (t - 0.95) / 0.35) : 0)) * (1 - dim));
    const kin = P(t, 0.05, 0.3), sw = P(t, 0.1, 0.42), ft = P(t, 0.52, 0.55);
    put(q(sl, 'racket'), { x: -110 * (1 - kin) - 150 * P(t, 0.8, 0.5, E.inout), y: 30 * P(t, 0.8, 0.5, E.inout), r: t < 0.52 ? lerp(-75, 18, sw) : lerp(18, 42, ft), op: (1 - P(t, 0.9, 0.4, E.lin)) * Math.min(1, kin * 3) });
    let x = 112, y = 290, sx = 1, sy = 1, op = 1;
    if (t < 0.45) op = 0;
    else if (t < 0.95) [x, y] = quad([112, 290], [210, 120], [287, 120], (t - 0.45) / 0.5);
    else if (t < 1.45) [x, y] = quad([287, 120], [250, 40], [195, 255], (t - 0.95) / 0.5);
    else if (t < 1.85) { const k = (t - 1.45) / 0.4; x = 195; y = 255 - 80 * 4 * k * (1 - k); }
    else if (t < 2.1) { const k = (t - 1.85) / 0.25; x = 195; y = 255 - 18 * 4 * k * (1 - k); }
    else { x = 195; y = 255; }
    const imp = (ti: number, w = 0.09) => Math.max(0, 1 - Math.abs(t - ti) / w);
    const g = imp(0.95); sx -= 0.3 * g; sy += 0.2 * g; const f1 = imp(1.45) + 0.6 * imp(1.85, 0.07); sx += 0.25 * f1; sy -= 0.25 * f1;
    const shrink = P(t, 2.05, 0.25, E.inout); op *= 1 - shrink;
    const b = q(sl, 'ball'); if (b) { b.style.transform = `translate(${x}px,${y}px) scale(${sx * (1 - 0.6 * shrink)},${sy * (1 - 0.6 * shrink)}) rotate(${t * 720}deg)`; b.style.opacity = String(op); }
    const h = clamp((268 - y) / 160, 0, 1), sh = q(sl, 'shadow'); if (sh) { sh.style.transform = `translate(${x}px,268px) scale(${1 - 0.6 * h})`; sh.style.opacity = String(t > 1.15 ? 0.5 * (1 - 0.7 * h) * (1 - shrink) : 0); }
    const drift = t > 3 ? Math.sin((t - 3) * 1.4) * 4 : 0;
    put(q(sl, 'logo'), { y: lerp(45, 0, P(t, 2.25, 0.6, E.inout)) + drift, s: t < 2.05 ? 0.001 : P(t, 2.05, 0.5, E.back), op: clamp((t - 2.05) / 0.1, 0, 1) });
  } },
  Markup: () => (
    <>
      <svg className="i-a" data-el="court" width="390" height="452" viewBox="0 0 390 452" fill="none" style={{ left: 0, top: 0 }}>
        <rect data-el="cOut" x="95" y="40" width="200" height="380" rx="2" pathLength={1} stroke="var(--fg)" strokeOpacity=".16" strokeWidth="2" strokeDasharray="1" />
        <path data-el="cSvc" d="M95 107H295M95 353H295" pathLength={1} stroke="var(--fg)" strokeOpacity=".12" strokeWidth="2" strokeDasharray="1" />
        <path data-el="cMid" d="M195 107V353" pathLength={1} stroke="var(--fg)" strokeOpacity=".12" strokeWidth="2" strokeDasharray="1" />
        <path data-el="cNet" d="M89 230H301" pathLength={1} stroke="#e5322a" strokeOpacity=".8" strokeWidth="3.5" strokeDasharray="1" />
      </svg>
      <div className="i-a" data-el="glass" style={{ left: 296, top: 60, width: 9, height: 170, borderRadius: 3, background: 'var(--fg)', opacity: 0.05 }} />
      <svg className="i-a" data-el="racket" width="96" height="220" viewBox="0 0 130 300" style={{ left: 36, top: 250, transformOrigin: '48px 213px' }}>
        <ellipse cx="65" cy="78" rx="58" ry="72" fill="#e5322a" /><ellipse cx="65" cy="78" rx="52" ry="66" fill="var(--bg)" />
        <g fill="#e5322a" opacity=".9"><circle cx="45" cy="45" r="4" /><circle cx="65" cy="40" r="4" /><circle cx="85" cy="45" r="4" /><circle cx="35" cy="68" r="4" /><circle cx="55" cy="65" r="4" /><circle cx="75" cy="65" r="4" /><circle cx="95" cy="68" r="4" /><circle cx="35" cy="92" r="4" /><circle cx="55" cy="90" r="4" /><circle cx="75" cy="90" r="4" /><circle cx="95" cy="92" r="4" /><circle cx="45" cy="114" r="4" /><circle cx="65" cy="117" r="4" /><circle cx="85" cy="114" r="4" /></g>
        <path d="M48 146 L58 196 H72 L82 146 Z" fill="#c92a22" /><rect x="55" y="194" width="20" height="96" rx="7" fill="#fafafa" /><path d="M55 212h20M55 232h20M55 252h20M55 272h20" stroke="#cfcfcf" strokeWidth="2" />
      </svg>
      <div className="i-a" data-el="shadow" style={{ left: 0, top: 0, width: 32, height: 8, margin: '-4px 0 0 -16px', borderRadius: '50%', background: '#000', filter: 'blur(3px)', opacity: 0 }} />
      <Ball style={{ left: 0, top: 0, width: 28, height: 28, margin: '-14px 0 0 -14px', opacity: 0 }} />
      <div className="i-a" data-el="logo" style={{ left: 153, top: 188, width: 84, height: 84, borderRadius: 24, background: '#e5322a', display: 'grid', placeItems: 'center', boxShadow: '0 20px 50px -14px rgb(229 50 42 / .65)', opacity: 0 }}>
        <svg width="50" height="50" viewBox="0 0 22 22" fill="none"><rect x="2.5" y="4.5" width="17" height="13" rx="1" stroke="#fff" strokeWidth="1.5" /><path d="M11 4.5v13" stroke="#fff" strokeWidth="1.9" /><path d="M6.5 4.5v13M15.5 4.5v13M6.5 11h9" stroke="#fff" strokeWidth="1" opacity=".6" /></svg>
      </div>
    </>
  ),
};
