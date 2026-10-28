import { FingerLayer, Phone, rel, row } from './bits';
import type { SceneMod } from './bits';
import { E, P, clamp, cls, finger, pop, put, q } from '../engine';

// 2 · The coach adds a draft slot, releases the drafts, and confirms one of two requests.
// Mirrors the real Calendar: "Add slot" selects, "Release new slots", labels "Draft · not released" / "Offered",
// a red request count on the slot, and the Requests sheet with Confirm per requester.
export const calendar: SceneMod = {
  scene: { key: 'calendar', D: 5.6, loop: true, draw(sl, t) {
    // 1) the coach adds a 19:00 slot (time, length and court picked, then Add)
    const nb = P(t, 1.1, 0.4, E.back); put(q(sl, 'sb'), { s: t < 1.1 ? 0.001 : 0.92 + 0.08 * nb, op: clamp((t - 1.1) / 0.12, 0, 1) });
    const pk = 1 - P(t, 1.4, 0.3, E.inout); put(q(sl, 'pick'), { op: pk, y: -4 * (1 - pk) });
    // 2) releases both drafts to app players
    const open = t >= 2.05, booked = t >= 4.1;
    const reln = q(sl, 'reln'); if (reln) reln.textContent = open ? '' : t >= 1.1 ? '\u00a0(2)' : '\u00a0(1)';
    const rl = q(sl, 'rel'); if (rl) rl.style.opacity = open ? '0.35' : '1';
    ['sa', 'sb'].forEach((k) => { cls(q(sl, k), 'draft', !open); cls(q(sl, k), 'open', open); });
    cls(q(sl, 'sa'), 'booked', booked); cls(q(sl, 'sa'), 'open', open && !booked);
    const rq = t >= 2.8 && !booked;
    const sal = q(sl, 'sal'); if (sal) sal.textContent = booked ? 'Lena' : rq ? '2 requests' : open ? 'Offered' : 'Draft · not released';
    const sbl = q(sl, 'sbl'); if (sbl) sbl.textContent = open ? 'Offered' : 'Draft · not released';
    // 3) two requests on 17:30; the coach confirms Lena and Marco is told
    pop(q(sl, 'cnt'), t, 2.8, 0.35); if (booked) { const c = q(sl, 'cnt'); if (c) c.style.opacity = '0'; }
    const lk = P(t, 3.4, 0.35), li = q(sl, 'list');
    if (li) { li.style.maxHeight = 84 * lk + 'px'; li.style.paddingTop = li.style.paddingBottom = 6 * lk + 'px'; li.style.borderColor = lk ? '' : 'transparent'; li.style.marginBottom = (lk - 1) * 7 + 'px'; put(li, { op: lk }); }
    const cf = q(sl, 'cf'); if (cf) cf.style.opacity = booked ? '0' : '1';
    const dc = q(sl, 'dc'); if (dc) dc.style.opacity = booked ? '0' : '1';
    pop(q(sl, 'cfd'), t, 4.1, 0.3);
    const tk = P(t, 4.3, 0.3); put(q(sl, 'told'), { op: tk, x: 6 * (1 - tk) });
    finger(sl, t, { pts: [[0.45, [300, 420]], [0.9, '[data-el=add]'], [2.0, '[data-el=rel]'], [3.3, '[data-el=sa]'], [4.0, '[data-el=cf]']], taps: [0.95, 2.05, 3.35, 4.05], out: 4.4 });
  } },
  Markup: () => (
    <>
      <Phone who="HH">
        <div className="i-pg">
          <div style={{ ...row, alignItems: 'flex-end' }}><div><div className="i-st">Calendar</div><div className="i-m" style={{ fontSize: 8.5, marginTop: 1 }}>Thu 29 Oct</div></div><span className="i-btn" data-el="rel">Release new slots<span data-el="reln">&nbsp;(1)</span></span></div>
          <div className="i-slot draft" data-el="sa"><span className="num">17:30</span><span className="i-sl" data-el="sal">Draft · not released</span><span className="i-ct">C2</span><span className="i-cnt i-a" data-el="cnt" style={{ position: 'absolute', right: -5, top: -7, opacity: 0 }}>2</span></div>
          <div className="i-c i-a" data-el="list" style={{ ...rel, opacity: 0, padding: '0 8px', overflow: 'hidden', maxHeight: 0 }}>
            <div className="i-lb" style={{ marginTop: 0, marginBottom: 2 }}>Requests · Thu 29 Oct, 17:30</div>
            <div className="i-req"><span className="i-sav">LH</span><span style={{ flex: 1 }}>Lena <span className="i-m">· Private</span></span><span className="i-btn" data-el="cf" style={{ height: 19 }}>Confirm</span><span className="i-btn ghost" data-el="dc" style={{ height: 19 }}>Decline</span><span className="i-pill ok i-a" data-el="cfd" style={{ position: 'absolute', right: 8, opacity: 0, height: 19 }}>Confirmed</span></div>
            <div className="i-req" style={{ borderTop: '1px solid var(--line)' }}><span className="i-sav">MB</span><span style={{ flex: 1 }}>Marco <span className="i-m">· Private</span></span><span className="i-m i-a" data-el="told" style={{ ...rel, fontSize: 8, opacity: 0 }}>told it went to someone else</span></div>
          </div>
          <div className="i-slot draft i-a" data-el="sb" style={{ ...rel, opacity: 0 }}><span className="num">19:00</span><span className="i-sl" data-el="sbl">Draft · not released</span><span className="i-ct">C4</span></div>
          <div className="i-c i-a" data-el="pick" style={{ ...rel, padding: 8 }}>
            <div className="i-lb" style={{ marginTop: 0 }}>Add slot</div>
            <div className="i-sels"><span className="i-sel num">19:00 ▾</span><span className="i-sel">60 min ▾</span><span className="i-sel">Court 4 ▾</span></div>
            <div style={{ display: 'flex', gap: 5, marginTop: 6 }}><span className="i-btn" data-el="add">Add</span><span className="i-btn ghost">Cancel</span></div>
          </div>
        </div>
      </Phone>
      <FingerLayer />
    </>
  ),
};
