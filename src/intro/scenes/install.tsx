import { FingerLayer, Mark, Phone } from './bits';
import type { SceneMod } from './bits';
import { E, P, clamp, finger, fly, put, q } from '../engine';

// 7 · Safari: Share → Add to Home Screen → the icon lands on the home screen.
export const install: SceneMod = {
  scene: { key: 'install', D: 3.4, loop: true, draw(sl, t) {
    const toHome = P(t, 2.05, 0.3, E.inout);
    const sf = q(sl, 'safari'); if (sf) sf.style.opacity = String(1 - toHome);
    const up = P(t, 1.0, 0.38); put(q(sl, 'sheet'), { y: 300 * (1 - up), op: t >= 0.95 ? 1 - toHome : 0 });
    const ios = q(sl, 'ios'); if (ios) ios.style.opacity = String(toHome);
    const ik = P(t, 2.4, 0.5, E.back); put(q(sl, 'icon'), { y: -110 * (1 - ik), s: t < 2.4 ? 0.001 : 0.6 + 0.4 * ik, op: clamp((t - 2.4) / 0.1, 0, 1) });
    fly(q(sl, 'ilbl'), t, 2.8, 0.3, { y: 5 });
    finger(sl, t, { pts: [[0.35, [300, 420]], [0.8, '[data-el=share]'], [1.85, '[data-el=a2hs]']], taps: [0.9, 1.95], out: 2.3 });
  } },
  Markup: () => (
    <>
      <Phone style={{ top: 8, transform: 'scale(.84)', transformOrigin: '50% 0' }} barStyle={{ zIndex: 6 }}>
        <div className="i-pg" style={{ opacity: 0.45, top: 44 }}><div className="i-c" style={{ height: 80 }} /><div className="i-c" style={{ height: 110 }} /><div className="i-c" style={{ height: 70 }} /></div>
        <div className="i-a" data-el="safari" style={{ position: 'absolute', inset: 0, zIndex: 5 }}>
          <div className="i-url">🔒 bandeja</div>
          <div className="i-sfbar"><span>‹</span><span style={{ opacity: 0.4 }}>›</span><span data-el="share"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M12 3v12M8 7l4-4 4 4" /><path d="M6 11H5a1 1 0 0 0-1 1v8a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-8a1 1 0 0 0-1-1h-1" /></svg></span><span>▭</span><span>⧉</span></div>
        </div>
        <div className="i-a i-share" data-el="sheet" style={{ opacity: 0 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 7, padding: '2px 3px 6px', borderBottom: '1px solid #3a3a3c' }}><Mark size={14} cls="i-bm lg" /><b style={{ fontSize: 10, fontWeight: 600 }}>Bandeja</b></div>
          <div className="i-grp"><div>Copy<span>⧉</span></div><div>Add to Reading List<span>◎</span></div></div>
          <div className="i-grp"><div data-el="a2hs" style={{ fontWeight: 600 }}>Add to Home Screen<span style={{ display: 'grid', placeItems: 'center', width: 16, height: 16, border: '1.5px solid #f2f2f2', borderRadius: 4, fontSize: 11, lineHeight: 1 }}>+</span></div><div>Find on Page<span>⌕</span></div></div>
        </div>
        <div className="i-a i-ios" data-el="ios" style={{ opacity: 0 }}>
          <div className="i-grid">{['Photos', 'Maps', 'Notes', 'Clock', 'Music', 'Mail', 'Wallet'].map((n) => <span className="i-app" key={n}><i />{n}</span>)}
            <span className="i-app"><span className="i-bm i-a" data-el="icon" style={{ position: 'relative', width: 40, height: 40, borderRadius: 11 }}><svg width="22" height="22" viewBox="0 0 22 22" fill="none"><rect x="2.5" y="4.5" width="17" height="13" rx="1" stroke="#fff" strokeWidth="1.6" /><path d="M11 4.5v13" stroke="#fff" strokeWidth="2" /></svg></span><span className="i-a" data-el="ilbl" style={{ position: 'relative' }}>Bandeja</span></span></div>
        </div>
      </Phone>
      <FingerLayer />
    </>
  ),
};
