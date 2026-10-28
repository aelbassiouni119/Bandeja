import { useEffect, useMemo, useRef, useState } from 'react';
import { BrandMark } from '../ui/kit';
import { COPY, type Role, type SlideKey } from './copy';
import { P, W, H, clamp, lerp, reduceMotion, renderSlide } from './engine';
import type { SceneMod } from './scenes/bits';
import { welcome } from './scenes/welcome';
import { calendar } from './scenes/calendar';
import { request } from './scenes/request';
import { together } from './scenes/together';
import { review } from './scenes/review';
import { courts } from './scenes/courts';
import { install } from './scenes/install';
import { choose, ChooseBall } from './scenes/choose';

// The welcome slides: a swipeable intro shown once before sign-in (and from Settings → Replay intro).
// Layout is a 390×844 canvas scaled to the screen; every illustration is drawn per frame by its scene (engine.ts).

const ALL: SceneMod[] = [welcome, calendar, request, together, review, courts, install, choose];
const SEEN_KEY = 'bandeja-intro-seen';
const REPLAY_EVENT = 'bandeja-replay-intro';
const TURN = 0.38;

export const introSeen = () => { try { return localStorage.getItem(SEEN_KEY) === '1'; } catch { return false; } };
export const markIntroSeen = () => { try { localStorage.setItem(SEEN_KEY, '1'); } catch { /* ignore */ } };
export const isStandalone = () => (typeof matchMedia === 'function' && matchMedia('(display-mode: standalone)').matches) || (navigator as Navigator & { standalone?: boolean }).standalone === true;
export const replayIntro = () => window.dispatchEvent(new Event(REPLAY_EVENT));
export function useIntroReplay() {
  const [on, setOn] = useState(false);
  useEffect(() => { const h = () => setOn(true); window.addEventListener(REPLAY_EVENT, h); return () => window.removeEventListener(REPLAY_EVENT, h); }, []);
  return [on, () => setOn(false)] as const;
}

// "Replay intro" for the three Settings pages.
export function IntroPanel() {
  return (
    <div className="panel"><h3>Welcome tour</h3>
      <div className="srow-set"><div className="muted" style={{ fontSize: 13.5 }}>{COPY.replayHint}</div><button type="button" className="btn" onClick={replayIntro}>{COPY.replay}</button></div>
    </div>
  );
}

const clock = () => performance.now() / 1000;
// The launch animation (index.html) removes #splash when it's done; the slides' clocks start after that.
function whenSplashGone(cb: () => void) {
  if (!document.getElementById('splash')) { cb(); return () => {}; }
  let done = false;
  const fire = () => { if (done) return; done = true; mo.disconnect(); clearTimeout(to); cb(); };
  const mo = new MutationObserver(() => { if (!document.getElementById('splash')) fire(); });
  mo.observe(document.body, { childList: true });
  const to = setTimeout(fire, 15000);
  return () => { done = true; mo.disconnect(); clearTimeout(to); };
}

type St = { idx: number; pos: number; from: number; pageT0: number; startedAt: number; hiddenAt: number; drag: { x: number; y: number; p0: number } | null };

export function Intro({ onDone, signedIn = false }: { onDone: (role: Role | null) => void; signedIn?: boolean }) {
  const scenes = useMemo(() => ALL.filter((m) => m.scene.key !== 'install' || !isStandalone()), []);
  const N = scenes.length;
  const reduce = useMemo(reduceMotion, []);
  const [idx, setIdx] = useState(0);
  const [chosen, setChosen] = useState<Role | null>(null);
  const [live, setLive] = useState('');
  const [fit, setFit] = useState({ s: 1, phone: true });
  const fitRef = useRef<HTMLDivElement>(null);
  const track = useRef<HTMLDivElement>(null);
  const roots = useRef<(HTMLElement | null)[]>([]);
  const st = useRef<St>({ idx: 0, pos: 0, from: 0, pageT0: 0, startedAt: 0, hiddenAt: 0, drag: null });
  const last = idx === N - 1;

  const go = (i: number) => {
    i = clamp(i, 0, N - 1); const s = st.current;
    if (i === s.idx && !s.drag) return;
    scenes.forEach((m, j) => { const r = roots.current[j]; if (j !== i && r) renderSlide(r, m.scene, reduce ? Infinity : 0, reduce); });
    s.from = s.pos; s.pageT0 = clock(); s.idx = i; s.startedAt = clock(); s.drag = null;
    if (i === N - 1) markIntroSeen();
    setIdx(i);
  };
  const finish = () => { markIntroSeen(); onDone(chosen); };
  const skip = () => { markIntroSeen(); go(N - 1); };

  // page turn: announce the headline and move focus to it
  useEffect(() => {
    const r = roots.current[idx]; const h = r?.querySelector<HTMLElement>('h2');
    setLive(h?.textContent || '');
    const id = requestAnimationFrame(() => h?.focus({ preventScroll: true }));
    return () => cancelAnimationFrame(id);
  }, [idx]);

  // fit the 390×844 canvas to the screen (full width on phones, boxed on larger screens)
  useEffect(() => {
    const el = fitRef.current; if (!el) return;
    const measure = () => {
      const cw = el.clientWidth, ch = el.clientHeight, phone = cw <= 430;
      setFit({ s: phone ? Math.min(cw / W, ch / H) : Math.min(1, (ch - 32) / H, (cw - 32) / W), phone });
    };
    measure();
    const ro = new ResizeObserver(measure); ro.observe(el);
    return () => ro.disconnect();
  }, []);

  // the one animation loop: only the active slide is drawn each frame
  useEffect(() => {
    scenes.forEach((m, j) => { const r = roots.current[j]; if (r) renderSlide(r, m.scene, reduce ? Infinity : 0, reduce); });
    let raf = 0, running = false;
    const frame = () => {
      const s = st.current, now = clock();
      if (!s.drag) { const k = reduce ? 1 : P(now - s.pageT0, 0, TURN); s.pos = lerp(s.from, s.idx, k); }
      if (track.current) track.current.style.transform = `translateX(${-s.pos * W}px)`;
      const r = roots.current[s.idx]; if (r) renderSlide(r, scenes[s.idx].scene, now - s.startedAt, reduce);
      raf = requestAnimationFrame(frame);
    };
    const start = () => { if (running) return; running = true; raf = requestAnimationFrame(frame); };
    const stop = () => { running = false; cancelAnimationFrame(raf); };
    let begun = false;
    const vis = () => {
      if (!begun) return;
      if (document.hidden) { st.current.hiddenAt = clock(); stop(); }
      else { const d = clock() - st.current.hiddenAt; st.current.startedAt += d; st.current.pageT0 += d; start(); }
    };
    document.addEventListener('visibilitychange', vis);
    // ?render=1: no loop; window.__introRender(i, t) draws slide i at clock t (for frame-by-frame checks)
    if (new URLSearchParams(window.location.search).has('render')) {
      window.__introRender = (i: number, t: number) => {
        const s = st.current; s.idx = clamp(i, 0, N - 1); s.pos = s.from = s.idx; setIdx(s.idx);
        if (track.current) track.current.style.transform = `translateX(${-s.idx * W}px)`;
        scenes.forEach((m, j) => { const r = roots.current[j]; if (r) renderSlide(r, m.scene, j === s.idx ? t : 0, reduce); });
      };
      return () => { delete window.__introRender; document.removeEventListener('visibilitychange', vis); };
    }
    const cancel = whenSplashGone(() => { begun = true; st.current.startedAt = st.current.pageT0 = clock(); if (!document.hidden) start(); });
    return () => { stop(); cancel(); document.removeEventListener('visibilitychange', vis); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // keys and swipe
  useEffect(() => {
    const key = (e: KeyboardEvent) => { if (e.key === 'ArrowRight') go(st.current.idx + 1); if (e.key === 'ArrowLeft') go(st.current.idx - 1); };
    const move = (e: PointerEvent) => { const d = st.current.drag; if (!d) return; const dx = (e.clientX - d.x) / fit.s; st.current.pos = clamp(d.p0 - dx / W, -0.15, N - 0.85); };
    const up = (e: PointerEvent) => {
      const s = st.current, d = s.drag; if (!d) return;
      const dx = (e.clientX - d.x) / fit.s; s.drag = null;
      const target = Math.abs(dx) > 60 ? s.idx + (dx < 0 ? 1 : -1) : s.idx;
      s.from = s.pos; s.pageT0 = clock();
      if (target !== s.idx && target >= 0 && target < N) { s.drag = d; go(target); }
    };
    window.addEventListener('keydown', key); window.addEventListener('pointermove', move); window.addEventListener('pointerup', up); window.addEventListener('pointercancel', up);
    return () => { window.removeEventListener('keydown', key); window.removeEventListener('pointermove', move); window.removeEventListener('pointerup', up); window.removeEventListener('pointercancel', up); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [fit.s, N]);

  const headingId = 'intro-hd-' + (N - 1);
  return (
    <div className={'intro' + (fit.phone ? ' phone' : '')} aria-roledescription="carousel" aria-label={COPY.carousel}>
      <div className="intro-fit" ref={fitRef}>
        <div className="intro-holder" style={{ width: W * fit.s, height: H * fit.s }}>
          <div className="intro-app" style={{ transform: `scale(${fit.s})` }}
            onPointerDown={(e) => { if ((e.target as Element).closest('button')) return; st.current.drag = { x: e.clientX, y: e.clientY, p0: st.current.pos }; }}>
            <div className="intro-top">
              <span className="brand"><BrandMark /><b>{COPY.brand}</b></span>
              <button type="button" className="intro-skip" onClick={skip} style={{ visibility: last ? 'hidden' : 'visible' }} tabIndex={last ? -1 : 0}>{COPY.skip}</button>
            </div>
            <div className="intro-track" ref={track}>
              {scenes.map((m, j) => {
                const k = m.scene.key as SlideKey, c = COPY.slides[k], isChoose = k === 'choose', active = j === idx;
                const inert = active ? {} : { inert: '' };
                return (
                  <section key={k} ref={(el) => { roots.current[j] = el; }} className="intro-slide" role="group" aria-roledescription="slide" aria-label={COPY.slideOf(j + 1, N)} aria-hidden={!active} {...inert}>
                    {isChoose
                      ? <div className="intro-ill short" aria-hidden="true"><ChooseBall /></div>
                      : <div className={'intro-ill' + (k === 'welcome' || k === 'install' ? '' : ' fadebot')} role="img" aria-label={c.label}><div className="intro-stage" aria-hidden="true">{m.Markup({ chosen, onPick: setChosen, headingId })}</div></div>}
                    <div className={'intro-copy' + (isChoose ? ' top' : '')}>
                      <span className="intro-eb"><i aria-hidden="true" />{c.eyebrow}</span>
                      <h2 className="intro-hd" id={'intro-hd-' + j} tabIndex={-1}>{c.headline[0]}<span className="intro-mk"><span className="intro-hl" aria-hidden="true" />{c.headline[1]}</span>{c.headline[2]}</h2>
                      <p className="intro-sn">{c.sentence}</p>
                    </div>
                    {isChoose && m.Markup({ chosen, onPick: setChosen, headingId })}
                  </section>
                );
              })}
            </div>
            <div className="intro-bottom">
              <div className="intro-dots">
                {scenes.map((m, j) => <button key={m.scene.key} type="button" className={'intro-dot' + (j === idx ? ' on' : '')} aria-label={COPY.goTo(j + 1)} aria-current={j === idx ? 'true' : undefined} onClick={() => go(j)} />)}
              </div>
              <button type="button" className="intro-next" disabled={last && !chosen} onClick={() => (last ? finish() : go(idx + 1))}>{last ? (signedIn ? COPY.close : COPY.continue) : COPY.next}</button>
            </div>
            <div className="intro-sr" aria-live="polite">{live}</div>
          </div>
        </div>
      </div>
    </div>
  );
}
