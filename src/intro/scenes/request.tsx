import { FingerLayer, Phone, Toast, rel, row } from './bits';
import type { SceneMod } from './bits';
import { E, P, finger, fly, put, q, toast } from '../engine';

// 3 · A player requests an offered time; the request waits "With coach"; an in-app update confirms it.
// Offered rows show time and length (the court is assigned when the coach confirms). "Courts" opens the timetable.
export const request: SceneMod = {
  scene: { key: 'request', D: 4.4, loop: true, draw(sl, t) {
    fly(q(sl, 'h'), t, 0.1, 0.4, { y: 10 });
    ['d1', 'r1', 'r2', 'd2', 'r3'].forEach((k, i) => fly(q(sl, k), t, 0.25 + i * 0.09, 0.45, { x: 40 }, E.back));
    fly(q(sl, 'cb'), t, 0.7, 0.4, { y: 10 });
    const req = t >= 1.7, ok = t >= 3.1;
    const b1 = q(sl, 'b1'); if (b1) b1.style.opacity = req ? '0' : '1';
    put(q(sl, 'p1'), { s: req ? P(t, 1.7, 0.3, E.back) : 1, op: req ? 1 : 0 });
    const r1 = q(sl, 'r1'); if (r1 && req) r1.style.opacity = String(ok ? 0.35 : 1);
    // "Your requests" shows the request with its state
    const rk = P(t, 1.75, 0.35); put(q(sl, 'rq'), { y: 8 * (1 - rk), op: t >= 1.7 ? rk : 0 });
    put(q(sl, 'w1'), { s: 1, op: req && !ok ? 1 : 0 });
    put(q(sl, 'p2'), { s: ok ? P(t, 3.1, 0.35, E.back) : 1, op: ok ? 1 : 0 });
    const w = q(sl, 'wait'); if (w) { w.style.opacity = String(req && !ok ? P(t, 1.8, 0.25, E.lin) : 0); w.style.transform = 'none'; }
    toast(q(sl, 'toast'), t, 2.9, 99);
    finger(sl, t, { pts: [[1.1, [300, 420]], [1.6, '[data-el=b1]']], taps: [1.65], out: 2.1 });
  } },
  Markup: () => (
    <>
      <Phone who="LH">
        <div className="i-pg">
          <div className="i-a" data-el="h" style={rel}><div className="i-st">Book a session</div><div className="i-m" style={{ fontSize: 8.5, marginTop: 1 }}>Pick a time and send a request. Hassan confirms it.</div></div>
          <div className="i-c" style={{ paddingTop: 6 }}>
            <div className="i-lb" style={{ marginTop: 0 }}>Offered times</div>
            <div className="i-day i-a" data-el="d1" style={rel}>Thu 29 Oct</div>
            <div className="i-row first i-a" data-el="r1" style={rel}><span><span className="num">17:30</span> <span className="i-m">· 60 min</span> <span className="i-due">Players first</span></span>
              <span style={{ position: 'relative', display: 'inline-flex' }}><span className="i-btn" data-el="b1">Request</span><span className="i-pill i-a" data-el="p1" style={{ position: 'absolute', right: 0, top: 1 }}>Requested</span></span></div>
            <div className="i-row i-a" data-el="r2" style={rel}><span><span className="num">19:00</span> <span className="i-m">· 60 min</span> <span className="i-due">Players first</span></span><span className="i-btn">Request</span></div>
            <div className="i-day i-a" data-el="d2" style={{ ...rel, marginTop: 6 }}>Sat 31 Oct</div>
            <div className="i-row first i-a" data-el="r3" style={rel}><span><span className="num">10:30</span> <span className="i-m">· 60 min</span></span><span className="i-btn">Request</span></div>
          </div>
          <div className="i-c i-a" data-el="rq" style={{ ...rel, opacity: 0 }}>
            <div className="i-lb" style={{ marginTop: 0 }}>Your requests</div>
            <div style={row}><span><b style={{ fontWeight: 600 }}>Thu 29 Oct</b> <span className="num">17:30</span> <span className="i-m">· Private</span></span>
              <span style={{ position: 'relative', display: 'inline-flex', minWidth: 54, justifyContent: 'flex-end' }}><span className="i-pill i-a" data-el="w1" style={rel}>With coach</span><span className="i-pill ok i-a" data-el="p2" style={{ position: 'absolute', right: 0, top: 0 }}>Confirmed</span></span></div>
            <div className="i-m i-a" data-el="wait" style={{ ...rel, fontSize: 8, marginTop: 3 }}>Waiting for your coach to confirm</div>
          </div>
          <div className="i-c i-a" data-el="cb" style={{ ...rel, ...row, fontSize: 9 }}><span>Request another time</span><span className="i-btn ghost">Courts</span></div>
        </div>
        <Toast text="Confirmed: Thu 29 Oct, 17:30 with Hassan." />
      </Phone>
      <FingerLayer />
    </>
  ),
};
