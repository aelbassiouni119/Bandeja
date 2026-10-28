import { FingerLayer, Phone, Rate, rel } from './bits';
import type { SceneMod } from './bits';
import { E, P, cls, finger, pop, q, rate } from '../engine';

// 5 · The review form: mood, two skill ratings, a focus with its tip, the level stepper, Save. Then what the player sees.
// The level only moves when the coach raises it here; the player's Home shows the level and "+0.1 since you started".
export const review: SceneMod = {
  scene: { key: 'review', D: 5.5, loop: true, draw(sl, t) {
    cls(q(sl, 'mg'), 'on', t >= 0.95);
    rate(q(sl, 'rw'), t >= 1.55 ? 3 : 0); rate(q(sl, 'rv'), t >= 2.1 ? 4 : 0);
    cls(q(sl, 'fo'), 'on', t >= 2.65);
    const up = t >= 3.2; const lvc = q(sl, 'lvc'); if (lvc) lvc.textContent = up ? '3.2' : '3.1'; cls(q(sl, 'lvp'), 'on', up && t < 3.45);
    const sw = P(t, 3.8, 0.35, E.inout);
    const c = q(sl, 'coach'); if (c) c.style.opacity = String(1 - sw);
    const p = q(sl, 'player'); if (p) { p.style.opacity = String(sw); p.style.transform = `translateY(${8 * (1 - sw)}px)`; }
    const lvl = q(sl, 'lvl'); if (lvl) lvl.textContent = (3.1 + 0.1 * P(t, 4.4, 0.5)).toFixed(1);
    pop(q(sl, 'up'), t, 4.7, 0.35);
    finger(sl, t, { pts: [[0.5, [300, 420]], [0.9, '[data-el=mg]'], [1.5, '[data-el=rw] span:nth-child(3)'], [2.05, '[data-el=rv] span:nth-child(4)'], [2.6, '[data-el=fo]'], [3.15, '[data-el=lvp]'], [3.65, '[data-el=save]']], taps: [0.95, 1.55, 2.1, 2.65, 3.2, 3.7], out: 3.95 });
  } },
  Markup: () => (
    <>
      <Phone who="HH">
        <div className="i-pg" data-el="coach">
          <div><div className="i-m" style={{ fontSize: 8.5 }}>Session review</div><div className="i-st">Lena Hofmann</div></div>
          <div className="i-c">
            <div className="i-lb" style={{ marginTop: 0 }}>How did it go?</div>
            <div className="i-chips"><span className="i-chip" data-el="mg">Great session</span><span className="i-chip">Good session</span><span className="i-chip">Tough day</span></div>
            <div className="i-lb">Skills trained</div>
            <div className="i-srow"><span>Wall play</span><Rate el="rw" /></div>
            <div className="i-srow"><span>Volleys & net play</span><Rate el="rv" /></div>
            <div className="i-key"><span>1 Learning</span><span>3 Solid</span><span>5 Weapon</span></div>
            <div className="i-lb">Work on next</div>
            <div className="i-chips"><span className="i-chip" data-el="fo">Move up as a pair</span><span className="i-chip">Split-step every shot</span></div>
            <div className="i-lb">Level after this session</div>
            <span className="i-stp"><span>−</span><b className="num" data-el="lvc">3.1</b><span data-el="lvp">+</span></span>
          </div>
          <span className="i-btn wide" data-el="save">Save review</span>
        </div>
        <div className="i-pg i-a" data-el="player" style={{ opacity: 0 }}>
          <div className="i-m" style={{ fontSize: 8.5 }}>What Lena sees</div>
          <div className="i-c i-hero"><div><div className="i-m" style={{ fontSize: 8 }}>Your level</div><div data-el="lvl" style={{ fontSize: 26, fontWeight: 600, letterSpacing: '-.04em', lineHeight: 1.05 }}>3.1</div></div><span className="i-bdg i-a" data-el="up" style={rel}>+0.1 since you started</span></div>
          <div className="i-c">
            <div style={{ display: 'flex', gap: 5, alignItems: 'center' }}><b style={{ fontWeight: 600, fontSize: 10 }}>Thu 29 Oct</b><span className="i-pill ok" style={{ height: 16, fontSize: 7.5 }}>Great session</span></div>
            <div className="i-lb">Skills rated</div>
            <div className="i-chips"><span className="i-chip">Wall play <span className="n">3</span></span><span className="i-chip">Volleys & net play <span className="n">4</span></span></div>
            <div className="i-lb">Work on next</div>
            <div className="i-hint"><b>Move up as a pair</b>When your partner goes up, you go up. Imagine a rope between you.</div>
          </div>
        </div>
      </Phone>
      <FingerLayer />
    </>
  ),
};
