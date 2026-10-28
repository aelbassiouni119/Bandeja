import { FingerLayer, row } from './bits';
import type { SceneMod } from './bits';
import { E, P, clamp, finger, fly, put, q } from '../engine';

// 6 · The desk's Courts day grid: five fixed courts. Tap an empty cell, fill the rental, Rent.
// Court 2 is taken at 17:30, so Rent is refused ("That court is taken then by Hassan's session."); Court 3 works.
const COLS = 5, W = 100 / COLS;
const col = (c: number) => ({ left: `calc(${c * W}% + 2px)`, width: `calc(${W}% - 4px)` });

export const courts: SceneMod = {
  scene: { key: 'courts', D: 5.4, loop: true, draw(sl, t) {
    // the tapped cell lights up briefly
    const gk = t >= 1.0 && t < 1.5 ? 1 - P(t, 1.2, 0.3, E.lin) : 0; const g = q(sl, 'cell'); if (g) g.style.opacity = String(0.9 * gk);
    // the sheet comes up at 1.1 and leaves at 3.9
    const sk = P(t, 1.1, 0.35), sOut = P(t, 3.9, 0.3, E.inout);
    put(q(sl, 'sheet'), { y: 200 * (1 - sk) + 200 * sOut, op: t >= 1.05 && t < 4.25 ? 1 : 0 });
    const two = t >= 2.1 && t < 3.3;
    const ct = q(sl, 'court'); if (ct) { ct.textContent = two ? 'Court 2 ▾' : 'Court 3 ▾'; ct.classList.toggle('bad', two && t >= 2.7); }
    const err = t >= 2.7 && t < 3.3; const er = q(sl, 'err');
    if (er) { fly(er, t, 2.7, 0.3, { y: -4 }); if (!err) er.style.opacity = '0'; }
    // the rental lands on Court 3
    const rk = P(t, 4.0, 0.45, E.back);
    put(q(sl, 'rent'), { y: -30 * (1 - rk), s: t < 4.0 ? 0.001 : 0.9 + 0.1 * rk, op: clamp((t - 4.0) / 0.1, 0, 1) });
    const sum = q(sl, 'sum'); if (sum) sum.textContent = t >= 4.0 ? '3 sessions · 1 rental' : '3 sessions · 0 rentals';
    finger(sl, t, { pts: [[0.5, [330, 430]], [0.95, '[data-el=cell]'], [2.0, '[data-el=court]'], [2.55, '[data-el=rent-btn]'], [3.2, '[data-el=court]'], [3.7, '[data-el=rent-btn]']], taps: [1.0, 2.1, 2.6, 3.3, 3.8], out: 4.0 });
  } },
  Markup: () => (
    <>
      <div className="i-desk">
        <div className="i-hdr"><span>Courts <span className="i-m" data-el="sum" style={{ fontSize: 9.5, fontWeight: 500 }}>3 sessions · 0 rentals</span></span><span className="i-m" style={{ fontSize: 10, fontWeight: 500 }}>‹ Thu 29 Oct ›</span></div>
        <div className="i-hours"><span style={{ top: -6 }}>16:00</span><span style={{ top: 50 }}>17:00</span><span style={{ top: 106 }}>18:00</span><span style={{ top: 162 }}>19:00</span><span style={{ top: 218 }}>20:00</span></div>
        <div className="i-tt">
          {[0, 1, 2, 3, 4].map((c) => <div key={c} className="i-col" style={{ left: c * W + '%' }} />)}
          {[0, 1, 2, 3, 4].map((c) => <span key={c} className="i-ch" style={{ left: c * W + '%', width: W + '%' }}>Court {c + 1}</span>)}
          <div className="i-blk coach" style={{ ...col(1), top: 84, height: 84 }}>17:30 · Hassan<small>Lena</small></div>
          <div className="i-blk coach" style={{ ...col(0), top: 168, height: 56 }}>19:00 · Alex<small>Group session</small></div>
          <div className="i-blk coach" style={{ ...col(3), top: 168, height: 84 }}>19:00 · Hassan<small>Group session</small></div>
          <div className="i-blk cell i-a" data-el="cell" style={{ ...col(2), top: 84, height: 56, opacity: 0 }} />
          <div className="i-blk rent i-a" data-el="rent" style={{ ...col(2), top: 84, height: 56, opacity: 0 }}>17:30 · Ali<small>Rental</small></div>
        </div>
        <div className="i-a i-sheet2" data-el="sheet" style={{ opacity: 0 }}>
          <div style={row}><b style={{ fontSize: 11 }}>Rent a court</b><span className="i-m" style={{ fontSize: 9.5 }}>Thu 29 Oct</span></div>
          <div className="i-frow"><span className="i-m">Name</span><span className="i-fld">Ali</span></div>
          <div className="i-frow2"><span className="i-frow"><span className="i-m">Court</span><span className="i-fld" data-el="court">Court 3 ▾</span></span><span className="i-frow"><span className="i-m">Start</span><span className="i-fld num">17:30 ▾</span></span></div>
          <div className="i-chips"><span className="i-chip">30 min</span><span className="i-chip on">60 min</span><span className="i-chip">90 min</span><span className="i-chip">120 min</span></div>
          <div style={{ ...row, fontSize: 10 }}><span>Paid</span><span className="i-swt on"><i /></span></div>
          <div className="i-err i-a" data-el="err" style={{ position: 'relative', opacity: 0 }}>That court is taken then by Hassan's session.</div>
          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 6 }}><span className="i-btn ghost" style={{ height: 24, fontSize: 10 }}>Cancel</span><span className="i-btn" data-el="rent-btn" style={{ height: 24, fontSize: 10 }}>Rent</span></div>
        </div>
      </div>
      <FingerLayer />
    </>
  ),
};
