import { createContext, useContext, useEffect, useRef, useState, type ReactNode } from 'react';
import { photoUrl } from '../lib/supabase';
import { initials, lv, RATING, short, fmt, MOODS, rel } from '../lib/util';
import type { Option, Review } from '../lib/types';

// ---------- icons ----------
const ICONS: Record<string, string> = {
  players: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>',
  groups: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
  calendar: '<rect x="3" y="4" width="18" height="18" rx="2.5"/><path d="M16 2v4M8 2v4M3 10h18"/>',
  asks: '<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>',
  settings: '<path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6"/>',
  home: '<path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>',
  reviews: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6M8 13h8M8 17h5"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  trophy: '<path d="M8 21h8M12 17v4M7 4h10v5a5 5 0 0 1-10 0z"/><path d="M17 6h3a2 2 0 0 1-2 4h-1M7 6H4a2 2 0 0 0 2 4h1"/>',
};
export const Icon = ({ n }: { n: string }) => (
  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"
    dangerouslySetInnerHTML={{ __html: ICONS[n] || '' }} />
);
export const BrandMark = () => (
  <span className="brand-mark" aria-hidden="true">
    <svg width="20" height="20" viewBox="0 0 22 22" fill="none"><rect x="2.5" y="4.5" width="17" height="13" rx="1" stroke="#fff" strokeWidth="1.6" /><path d="M11 4.5v13" stroke="#fff" strokeWidth="2" /><path d="M6.5 4.5v13M15.5 4.5v13M6.5 11h9" stroke="#fff" strokeWidth="1" opacity=".6" /></svg>
  </span>
);

// ---------- avatar + photo picker ----------
export function Avatar({ name, path, size }: { name: string; path?: string | null; size?: 'lg' | 'xl' }) {
  const src = photoUrl(path);
  return <span className={'av' + (size ? ' ' + size : '')} aria-hidden="true">{src ? <img src={src} alt="" /> : initials(name)}</span>;
}
export function PhotoPick({ name, path, size, label, onFile }: { name: string; path?: string | null; size: 'lg' | 'xl'; label: string; onFile: (f: File) => void }) {
  return (
    <label className="photo" title={label}>
      <Avatar name={name} path={path} size={size} />
      <input type="file" accept="image/*" aria-label={label} onChange={(e) => { const f = e.target.files?.[0]; if (f) onFile(f); e.target.value = ''; }} />
      <span className="cam">{path ? 'Change photo' : 'Add photo'}</span>
    </label>
  );
}

// ---------- form bits ----------
export function Pick<T extends string>({ options, value, onChange, cls = '' }: { options: [T, string][]; value: T | T[]; onChange: (v: T) => void; cls?: string }) {
  const on = (v: T) => (Array.isArray(value) ? value.includes(v) : value === v);
  return (
    <div className={'pick ' + cls}>
      {options.map(([v, l]) => <button key={v} type="button" aria-pressed={on(v)} onClick={() => onChange(v)}>{l}</button>)}
    </div>
  );
}
// Taps show at once; the new value is saved 300 ms after the last tap, so two quick taps count as two.
export function Stepper({ label, value, onChange, display, min, max, step = 1 }: { label?: string; value: number; onChange: (v: number) => void; display?: string; min: number; max: number; step?: number }) {
  const [local, setLocal] = useState<number | null>(null);
  const timer = useRef(0);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  const shown = local ?? value;
  const set = (v: number) => {
    const next = Math.min(max, Math.max(min, Math.round(v * 100) / 100));
    setLocal(next);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => { setLocal(null); if (next !== value) onChange(next); }, 300);
  };
  return (
    <div className="stepper">
      {label && <span className="eyebrow">{label}</span>}
      <button type="button" className="icon-btn" aria-label={'Lower ' + (label || 'value')} onClick={() => set(shown - step)}>−</button>
      <span className="big" style={display && isNaN(Number(display)) ? { fontSize: 14, minWidth: 74 } : undefined}>{local === null ? display ?? value : local}</span>
      <button type="button" className="icon-btn" aria-label={'Raise ' + (label || 'value')} onClick={() => set(shown + step)}>+</button>
    </div>
  );
}
export const Switch = ({ on, label, onChange }: { on: boolean; label: string; onChange: (v: boolean) => void }) => (
  <button type="button" className="switch" role="switch" aria-checked={on} aria-label={label} onClick={() => onChange(!on)} />
);

// ---------- sheet (side panel / full screen on phones) ----------
export function Sheet({ onClose, children, labelledBy }: { onClose: () => void; children: ReactNode; labelledBy: string }) {
  useEffect(() => {
    const k = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose(); };
    document.addEventListener('keydown', k); document.body.style.overflow = 'hidden';
    return () => { document.removeEventListener('keydown', k); document.body.style.overflow = ''; };
  }, [onClose]);
  return (
    <div className="scrim" onClick={(e) => { if (e.target === e.currentTarget) onClose(); }}>
      <div className="sheet" role="dialog" aria-modal="true" aria-labelledby={labelledBy}>{children}</div>
    </div>
  );
}
export const SheetHead = ({ eyebrow, title, id, onClose, avatar }: { eyebrow?: string; title: string; id: string; onClose: () => void; avatar?: ReactNode }) => (
  <div className="sheet-head">
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10, flex: 1, minWidth: 0 }}>
      {eyebrow && <span className="eyebrow">{eyebrow}</span>}
      <div className="who-c">{avatar}<h2 id={id} style={{ fontSize: 24 }}>{title}</h2></div>
    </div>
    <button type="button" className="icon-btn" aria-label="Close" onClick={onClose}>×</button>
  </div>
);

// ---------- skills + chart ----------
export function SkillBars({ rows, empty }: { rows: { k: string; cur: number; prev: number }[]; empty: string }) {
  if (!rows.length) return <p className="empty">{empty}</p>;
  return (
    <div className="skills">
      {rows.map((s) => {
        const d = s.prev ? s.cur - s.prev : 0;
        return (
          <div className="srow" key={s.k}>
            <span>{s.k}</span>
            <span className="segs" aria-label={`${s.cur} of 5`}>{[1, 2, 3, 4, 5].map((i) => <i key={i} className={i <= s.cur ? 'on' : ''} />)}</span>
            <span className="lab">{d > 0 && <span className="up">▲{d} </span>}{d < 0 && <span className="down">▼{-d} </span>}{RATING[s.cur]}</span>
          </div>
        );
      })}
    </div>
  );
}
export function Breakdown({ scores, weights, coach }: { scores: Record<string, number>; weights: Record<string, number>; coach: boolean }) {
  return (
    <div className="skills">
      {Object.keys(scores).map((k) => {
        const v = scores[k] || 0, w = weights[k] || 1;
        return (
          <div className="srow" key={k}>
            <span>{k}{coach && w > 1 && <> <span className="wt x2">×{w}</span></>}</span>
            <span className="segs" aria-label={`${v} of 5`}>{[1, 2, 3, 4, 5].map((i) => <i key={i} className={i <= v ? 'on' : ''} />)}</span>
            <span className="lab num">{coach ? `${v} × ${w} = ${v * w}` : `${v} / 5`}</span>
          </div>
        );
      })}
    </div>
  );
}
export function LevelChart({ hist }: { hist: [string, number][] }) {
  if (hist.length < 2) return <p className="empty">The progress line appears once the level changes for the first time.</p>;
  const W = 560, H = 200, pl = 34, pr = 26, pt = 22, pb = 28, ls = hist.map((h) => h[1]);
  const lo = Math.floor((Math.min(...ls) - 0.2) * 2) / 2, hi = Math.ceil((Math.max(...ls) + 0.2) * 2) / 2;
  const x = (i: number) => pl + (i * (W - pl - pr)) / (hist.length - 1), y = (v: number) => pt + ((hi - v) * (H - pt - pb)) / (hi - lo);
  const ticks: number[] = []; for (let v = lo; v <= hi + 1e-9; v += 0.5) ticks.push(v);
  const pts = hist.map((h, i) => [x(i), y(h[1])]);
  const line = 'M' + pts.map((p) => p.join(',')).join(' L');
  const area = line + ` L${x(hist.length - 1)},${H - pb} L${pl},${H - pb} Z`;
  const last = pts[pts.length - 1];
  return (
    <svg className="chart" viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`Level from ${lv(ls[0])} to ${lv(ls[ls.length - 1])}`}>
      {ticks.map((v) => <g key={v}><line className="grid" x1={pl} x2={W - pr} y1={y(v)} y2={y(v)} /><text className="axis" x={pl - 8} y={y(v) + 4} textAnchor="end">{lv(v)}</text></g>)}
      <path className="area" d={area} /><path className="line" d={line} />
      {pts.slice(0, -1).map((p, i) => <circle key={i} className="pt" cx={p[0]} cy={p[1]} r="3.5" />)}
      <circle className="end" cx={last[0]} cy={last[1]} r="6" />
      <text className="endlab" x={last[0]} y={last[1] - 12} textAnchor="end">{lv(ls[ls.length - 1])}</text>
      {hist.map((h, i) => (hist.length <= 6 || i === 0 || i === hist.length - 1) && (
        <text key={'x' + i} className="axis" x={x(i)} y={H - 8} textAnchor={i === 0 ? 'start' : i === hist.length - 1 ? 'end' : 'middle'}>{short(h[0])}</text>
      ))}
    </svg>
  );
}

// ---------- a reviewed session ----------
export function SessCard({ r, coach, focusTips, groupName, flags, today }: { r: Review; coach: boolean; focusTips: Record<string, string>; groupName?: string; flags?: string[]; today: string }) {
  const m = MOODS.find((x) => x[0] === r.mood);
  const rat = Object.entries(r.ratings);
  return (
    <article className="sess">
      <div className="sess-top">
        <span style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap' }}>
          <b>{fmt(r.day)}</b>{m && <span className={'mood ' + m[0]}>{m[1]}</span>}{groupName && <span className="gtag">Group · {groupName}</span>}
        </span>
        <span className="muted">{r.duration} min · {rel(r.day, today)}</span>
      </div>
      {rat.length > 0 && <div className="blk"><span className="eyebrow">Skills rated</span><div className="chips">{rat.map(([k, v]) => <span className="chip" key={k}>{k}<span className="num">{v}</span></span>)}</div></div>}
      {r.went_well.length > 0 && <div className="blk"><span className="eyebrow">Went well</span><div className="chips">{r.went_well.map((w) => <span className="chip good" key={w}>{w}</span>)}</div></div>}
      {r.work_on.length > 0 && <div className="blk"><span className="eyebrow">Work on next</span>
        {coach ? <div className="chips">{r.work_on.map((w) => <span className="chip" key={w}>{w}</span>)}</div>
          : r.work_on.map((w) => <div className="hint" key={w}><b>{w}</b>{focusTips[w] || ''}</div>)}
      </div>}
      {coach && flags && flags.length > 0 && <div className="note">🔒 Only you: {flags.join(' · ')}</div>}
    </article>
  );
}
export const tipsOf = (opts: Option[]) => Object.fromEntries(opts.filter((o) => o.kind === 'focus').map((o) => [o.label, o.tip || '']));

// ---------- theme ----------
export type ThemePref = 'dark' | 'light' | 'system';
export function useTheme(): [ThemePref, (t: ThemePref) => void] {
  const [t, setT] = useState<ThemePref>(() => { try { return (localStorage.getItem('bandeja-theme') as ThemePref) || 'dark'; } catch { return 'dark'; } });
  useEffect(() => {
    const mq = window.matchMedia('(prefers-color-scheme: light)');
    const apply = () => {
      const light = t === 'light' || (t === 'system' && mq.matches);
      document.body.classList.toggle('light', light);
      document.querySelector('meta[name="theme-color"]')?.setAttribute('content', light ? '#f6f6f6' : '#0a0a0a');
    };
    apply(); mq.addEventListener('change', apply); return () => mq.removeEventListener('change', apply);
  }, [t]);
  return [t, (v) => { setT(v); try { localStorage.setItem('bandeja-theme', v); } catch { /* ignore */ } }];
}
export const ThemeCtx = createContext<[ThemePref, (t: ThemePref) => void]>(['dark', () => {}]);
export function Appearance() {
  const [theme, setTheme] = useContext(ThemeCtx);
  return (
    <div className="panel"><h3>Appearance</h3>
      <div className="theme-pick">
        {([['dark', 'Dark', 'd'], ['light', 'Light', 'l'], ['system', 'Match device', 's']] as [ThemePref, string, string][]).map(([v, l, c]) => (
          <button key={v} type="button" aria-pressed={theme === v} onClick={() => setTheme(v)}><span className={'sw ' + c} aria-hidden="true" />{l}</button>
        ))}
      </div>
      <p className="muted" style={{ margin: '12px 0 0', fontSize: 12.5, display: 'flex', justifyContent: 'space-between', gap: 8, flexWrap: 'wrap' }}>
        <span>Version {__BUILD__}</span>
        <button className="linkbtn" onClick={() => window.location.reload()}>Check for a newer version</button>
      </p>
    </div>
  );
}

// ---------- pick title ----------
// A heading that is also a picker: with one option it is plain text; with more it shows a chevron and opens a sheet.
export function PickTitle({ options, value, onChange, as = 'h2', label }: {
  options: { id: string; name: string; detail?: string }[]; value: string | null; onChange: (id: string) => void; as?: 'h2' | 'eyebrow'; label: string;
}) {
  const [open, setOpen] = useState(false);
  const cur = options.find((o) => o.id === value) || options[0];
  if (!cur) return null;
  if (options.length < 2) return as === 'h2' ? <h2 className="h2">{cur.name}</h2> : <span className="eyebrow">{cur.name}</span>;
  return (
    <>
      <button type="button" className={'ptitle ' + as} aria-haspopup="dialog" aria-label={`${label}: ${cur.name}. Change`} onClick={() => setOpen(true)}>{cur.name} <span aria-hidden="true">⌄</span></button>
      {open && (
        <Sheet onClose={() => setOpen(false)} labelledBy="pt-h">
          <SheetHead id="pt-h" title={label} onClose={() => setOpen(false)} />
          <div className="plist">{options.map((o) => (
            <button key={o.id} type="button" aria-pressed={o.id === cur.id} onClick={() => { onChange(o.id); setOpen(false); }}>
              <b>{o.name}</b>{o.detail && <span className="muted">{o.detail}</span>}
            </button>
          ))}</div>
        </Sheet>
      )}
    </>
  );
}

// ---------- rating curve (tournament points over time) ----------
export function RatingChart({ hist }: { hist: [string, number][] }) {
  if (hist.length < 2) return <p className="empty">Your curve starts after your first tournament.</p>;
  const W = 560, H = 200, pl = 42, pr = 26, pt = 22, pb = 28, vs = hist.map((h) => h[1]);
  const span = Math.max(...vs) - Math.min(...vs);
  const step = span > 400 ? 100 : span > 150 ? 50 : 25;
  const lo = Math.floor((Math.min(...vs) - 5) / step) * step, hi = Math.ceil((Math.max(...vs) + 5) / step) * step;
  const x = (i: number) => pl + (i * (W - pl - pr)) / (hist.length - 1), y = (v: number) => pt + ((hi - v) * (H - pt - pb)) / (hi - lo || 1);
  const ticks: number[] = []; for (let v = lo; v <= hi; v += step) ticks.push(v);
  const pts = hist.map((h, i) => [x(i), y(h[1])]);
  const line = 'M' + pts.map((p) => p.join(',')).join(' L');
  const area = line + ` L${x(hist.length - 1)},${H - pb} L${pl},${H - pb} Z`;
  const last = pts[pts.length - 1];
  return (
    <svg className="chart" viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`Points from ${Math.round(vs[0])} to ${Math.round(vs[vs.length - 1])}`}>
      {ticks.map((v) => <g key={v}><line className="grid" x1={pl} x2={W - pr} y1={y(v)} y2={y(v)} /><text className="axis" x={pl - 8} y={y(v) + 4} textAnchor="end">{v}</text></g>)}
      <path className="area" d={area} /><path className="line" d={line} />
      {pts.slice(0, -1).map((p, i) => <circle key={i} className="pt" cx={p[0]} cy={p[1]} r="3.5" />)}
      <circle className="end" cx={last[0]} cy={last[1]} r="6" />
      <text className="endlab" x={last[0]} y={last[1] - 12} textAnchor="end">{Math.round(vs[vs.length - 1])}</text>
      {hist.map((h, i) => (hist.length <= 6 || i === 0 || i === hist.length - 1) && (
        <text key={'x' + i} className="axis" x={x(i)} y={H - 8} textAnchor={i === 0 ? 'start' : i === hist.length - 1 ? 'end' : 'middle'}>{short(h[0])}</text>
      ))}
    </svg>
  );
}
