import type { Coach, Skill } from './types';

export const RATING = ['', 'Learning', 'Developing', 'Solid', 'Strong', 'Weapon'];
export const MOODS: [string, string][] = [['great', 'Great session'], ['good', 'Good session'], ['tough', 'Tough day']];
export const WD = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
export const WDL = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
export const TIMES: string[] = (() => {
  const t: string[] = [];
  for (let h = 6; h <= 22; h++) { const hh = String(h).padStart(2, '0'); t.push(hh + ':00'); if (h < 22) t.push(hh + ':30'); }
  return t;
})();

// ---------- dates (all calendar dates are plain YYYY-MM-DD in the coach's time zone) ----------
export const D = (s: string) => { const [y, m, d] = s.split('-').map(Number); return new Date(y, m - 1, d); };
export const iso = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
export const addDays = (s: string, n: number) => { const d = D(s); d.setDate(d.getDate() + n); return iso(d); };
export const todayIn = (tz: string) => new Intl.DateTimeFormat('en-CA', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
export const nowKeyIn = (tz: string) => {
  const p = new Intl.DateTimeFormat('en-GB', { timeZone: tz, hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(new Date());
  return todayIn(tz) + ' ' + p;
};
export const fmt = (s: string) => D(s).toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short' });
export const short = (s: string) => D(s).toLocaleDateString('en-GB', { day: 'numeric', month: 'short' });
export const fmtDT = (isoTs: string) => {
  const d = new Date(isoTs);
  return d.toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short' }) + ', ' +
    d.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' });
};
export function rel(s: string, today: string) {
  const n = Math.round((D(today).getTime() - D(s).getTime()) / 864e5);
  if (n <= 0) return n === 0 ? 'today' : 'upcoming';
  if (n === 1) return 'yesterday';
  if (n < 14) return n + ' days ago';
  return Math.round(n / 7) + ' weeks ago';
}
export const daysBetween = (a: string, b: string) => Math.round((D(b).getTime() - D(a).getTime()) / 864e5);
export const weekOf = (date: string): [string, string] => {
  const d = D(date), wd = d.getDay(); d.setDate(d.getDate() - (wd === 0 ? 6 : wd - 1));
  const mon = iso(d); return [mon, addDays(mon, 6)];
};
export const hm = (t: string) => t.slice(0, 5);
export const toMin = (t: string) => { const [h, m] = t.split(':').map(Number); return h * 60 + m; };
// start times inside a place's opening hours, for a session of `len` minutes
export const timesFor = (p: { open_time: string; close_time: string } | null, len = 60) =>
  p ? TIMES.filter((t) => t >= p.open_time.slice(0, 5) && toMin(t) + len <= toMin(p.close_time.slice(0, 5))) : TIMES;
// whole hours a timetable should draw, [first, last)
export const hoursOf = (p: { open_time: string; close_time: string } | null): [number, number] =>
  p ? [Math.floor(toMin(p.open_time) / 60), Math.ceil(toMin(p.close_time) / 60)] : [6, 23];

// ---------- names, numbers ----------
export const initials = (n: string) => n.trim().split(/\s+/).map((w) => w[0]).slice(0, 2).join('').toUpperCase();
export const first = (n: string) => n.trim().split(/\s+/)[0];
export const lv = (v: number) => { const t = (Math.round(Number(v) * 100) / 100).toFixed(2); return t.endsWith('0') ? t.slice(0, -1) : t; };
export const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

// ---------- level test (Hassan's sheet) ----------
// Weighted total, scaled to the 10–50 range, mapped to the coach's bands, plus `step` per point
// above the band floor, max 7.0. Weakest link: a skill 2+ below the average of the others costs 0.5.
export type LevelResult = { total: number; max: number; base: number; level: number; weak: string | null };
export function levelFrom(scores: Record<string, number>, skills: Skill[], coach: Pick<Coach, 'bands' | 'band_step'>): LevelResult {
  const tw = skills.reduce((t, s) => t + s.weight, 0), min = tw, max = tw * 5;
  const total = skills.reduce((t, s) => t + (scores[s.name] || 0) * s.weight, 0);
  const norm = max > min ? 10 + ((total - min) / (max - min)) * 40 : 10;
  const B = coach.bands; let b = 0;
  B.forEach((lo, i) => { if (norm >= lo - 1e-9) b = i; });
  let level = Math.min(7, b + 1 + Number(coach.band_step) * (norm - B[b]));
  const vals = skills.map((s) => scores[s.name] || 0); let weak: string | null = null;
  skills.forEach((s, i) => {
    const o = vals.filter((_, j) => j !== i); if (!o.length) return;
    const avg = o.reduce((x, y) => x + y, 0) / o.length;
    if (avg - vals[i] >= 2 && (!weak || vals[i] < (scores[weak] || 0))) weak = s.name;
  });
  if (weak) level = Math.max(1, level - 0.5);
  return { total, max, base: b + 1, level: Math.round(level * 100) / 100, weak };
}

// Suggested 1–5 score from a block: how many of the 10 came back, and how well (1 weak, 2 ok, 3 good).
// Pressure counts more than fed balls; quality more than quantity. Null until a block has both.
export function suggestScore(fed: number | undefined, fedQ: number | undefined, press: number | undefined, pressQ: number | undefined, balls = 10): number | null {
  const block = (n: number | undefined, q: number | undefined) => (n == null || !q ? null : 0.4 * (Math.min(n, balls) / balls) + 0.6 * ((q - 1) / 2));
  const f = block(fed, fedQ), p = block(press, pressQ);
  const x = f != null && p != null ? 0.35 * f + 0.65 * p : p ?? f;
  return x == null ? null : Math.max(1, Math.min(5, 1 + Math.round(x * 4)));
}

export const errMsg = (e: unknown) => {
  const m = (e as { message?: string })?.message || String(e);
  return m.replace(/^.*?ERROR:\s*/, '');
};

export const COUNTRIES: [string, string][] = [['CH', 'Switzerland'], ['DE', 'Germany'], ['AT', 'Austria'], ['ES', 'Spain'], ['IT', 'Italy'], ['FR', 'France'], ['NL', 'Netherlands'], ['GB', 'United Kingdom'], ['SE', 'Sweden'], ['PT', 'Portugal']];
