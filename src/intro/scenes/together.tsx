import { FingerLayer, Phone, Toast, rel, row } from './bits';
import type { SceneMod } from './bits';
import { E, P, cls, finger, pop, put, q, toast } from '../engine';

// 4 · The request sheet: "Me and others", pick Marco, let anyone join the last seat, send; Nora joins.
// A session is the host plus up to two others (the coach plays too), so the demo shows an invite and an open seat.
export const together: SceneMod = {
  scene: { key: 'together', D: 5.6, loop: true, draw(sl, t) {
    const withO = t >= 1.0, marco = t >= 1.65, any = t >= 2.25;
    cls(q(sl, 'solo'), 'on', !withO); cls(q(sl, 'withc'), 'on', withO);
    const mk = P(t, 1.05, 0.35); put(q(sl, 'more'), { y: 8 * (1 - mk), op: mk });
    cls(q(sl, 'pm'), 'on', marco);
    const lb = q(sl, 'roomlb'); if (lb) lb.textContent = marco ? 'Still room for one more' : 'Still room for two more';
    cls(q(sl, 'ju'), 'on', !any); cls(q(sl, 'any'), 'on', any);
    const nt = q(sl, 'note'); if (nt) nt.style.opacity = any ? '1' : '0';
    const sent = P(t, 3.55, 0.3, E.inout);
    const form = q(sl, 'form'); if (form) form.style.opacity = String(1 - sent);
    const done = q(sl, 'done'); if (done) { done.style.opacity = String(sent); done.style.transform = `translateY(${8 * (1 - sent)}px)`; }
    const joined = t >= 4.4;
    const seats = q(sl, 'seats'); if (seats) seats.textContent = joined ? '3 of 3' : '2 of 3';
    const nora = q(sl, 'nora'); if (nora) { nora.style.display = joined ? '' : 'none'; pop(nora, t, 4.4, 0.35); }
    toast(q(sl, 'toast'), t, 4.5, 99);
    finger(sl, t, { pts: [[0.5, [300, 420]], [0.95, '[data-el=withc]'], [1.6, '[data-el=pm]'], [2.2, '[data-el=any]'], [3.4, '[data-el=send]']], taps: [1.0, 1.65, 2.25, 3.45], out: 3.7 });
  } },
  Markup: () => (
    <>
      <Phone who="LH">
        <div className="i-pg" data-el="form">
          <div><div className="i-m" style={{ fontSize: 8.5 }}>Request a session</div><div className="i-st">Thu 29 Oct, 17:30</div><div className="i-m" style={{ fontSize: 8.5, marginTop: 1 }}>60 min with Hassan. They confirm every request.</div></div>
          <div className="i-c">
            <div className="i-lb" style={{ marginTop: 0 }}>Who's playing?</div>
            <div className="i-chips"><span className="i-chip" data-el="solo">Just me</span><span className="i-chip" data-el="withc">Me and others</span></div>
            <div className="i-a" data-el="more" style={rel}>
              <div className="i-lb">Who else is playing?</div>
              <div className="i-m" style={{ fontSize: 8, margin: '-2px 0 4px' }}>A session is you and up to 2 others. The coach plays too.</div>
              <div className="i-chips"><span className="i-chip" data-el="pm"><i className="i-sav xs">MB</i>Marco</span><span className="i-chip"><i className="i-sav xs">SK</i>Sofia</span><span className="i-chip"><i className="i-sav xs">EK</i>Elias</span><span className="i-chip off">+ Someone else</span></div>
              <div className="i-lb" data-el="roomlb">Still room for two more</div>
              <div className="i-chips"><span className="i-chip on" data-el="ju">Just us</span><span className="i-chip" data-el="any">Anyone can join</span></div>
              <div className="i-m" data-el="note" style={{ fontSize: 8, marginTop: 5, opacity: 0 }}>Other players can join, or Hassan can add someone.</div>
            </div>
          </div>
          <span className="i-btn wide" data-el="send">Send request</span>
        </div>
        <div className="i-pg i-a" data-el="done" style={{ opacity: 0 }}>
          <div className="i-st">Your requests</div>
          <div className="i-c"><div style={row}><b style={{ fontWeight: 600, fontSize: 10 }}>Thu 29 Oct <span className="num" style={{ fontWeight: 500 }}>17:30</span></b><span className="i-pill">With coach</span></div>
            <div className="i-m" style={{ fontSize: 8.5, margin: '3px 0 0' }}>Group · <span data-el="seats">2 of 3</span></div>
            <div style={{ fontSize: 8.5, margin: '5px 0 0' }}>With Marco (invited)<span className="i-a" data-el="nora" style={{ ...rel, display: 'none' }}>, Nora</span></div>
            <div className="i-m" style={{ fontSize: 8, marginTop: 3 }}>Waiting for your coach to confirm</div>
          </div>
        </div>
        <Toast text="Nora joined your group session on Thu 29 Oct, 17:30." />
      </Phone>
      <FingerLayer />
    </>
  ),
};
