import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { supabase } from './supabase';
import type { Data, Coach, Player } from './types';
import { addDays, errMsg, nowKeyIn, todayIn } from './util';

type Ctx = {
  d: Data;
  today: string;
  nowKey: string;
  reload: () => Promise<void>;
  toast: (msg: string) => void;
  /** run a write, toast the error if it fails, reload on success */
  run: (fn: () => PromiseLike<{ error: unknown } | unknown>, ok?: string) => Promise<boolean>;
};
const DataCtx = createContext<Ctx | null>(null);
export const useApp = () => { const c = useContext(DataCtx); if (!c) throw new Error('no data'); return c; };

async function must<T>(p: PromiseLike<{ data: unknown; error: unknown }>): Promise<T> {
  const { data, error } = await p;
  if (error) throw error;
  return (data ?? []) as T;
}

export type LoadResult = { kind: 'ok'; data: Data } | { kind: 'none' };

export async function loadData(uid: string): Promise<LoadResult> {
  const coachRows = await must<Coach[]>(supabase.from('coaches').select('*').eq('user_id', uid));
  let role: 'coach' | 'player'; let coach: Coach; let me: Player | null = null;
  if (coachRows.length) { role = 'coach'; coach = coachRows[0]; }
  else {
    const mine = await must<Player[]>(supabase.from('players').select('*').eq('user_id', uid));
    if (!mine.length) return { kind: 'none' };
    me = mine[0]; role = 'player';
    const c = await must<Coach[]>(supabase.from('coaches').select('*').eq('id', me.coach_id));
    coach = c[0];
  }
  const cid = coach.id, today = todayIn(coach.timezone || 'Europe/Zurich'), since = addDays(today, -28);
  const q = <T,>(table: string, cols = '*') => must<T[]>(supabase.from(table).select(cols).eq('coach_id', cid));
  const [players, cards, history, groups, members, skills, options, workDays, releases, slots, slotParty, requests, reqParty,
    reviews, reviewPrivate, assessments, asks, counts] = await Promise.all([
    role === 'coach' ? q<Player>('players') : Promise.resolve([me!]),
    q<Data['cards'][number]>('player_cards'),
    q<Data['history'][number]>('level_history'),
    q<Data['groups'][number]>('groups'),
    q<Data['members'][number]>('group_members'),
    must<Data['skills']>(supabase.from('test_skills').select('*').eq('coach_id', cid).order('position')),
    must<Data['options']>(supabase.from('review_options').select('*').eq('coach_id', cid).order('position')),
    q<{ day: string }>('work_days', 'day'),
    q<Data['releases'][number]>('releases'),
    must<Data['slots']>(supabase.from('slots').select('*').eq('coach_id', cid).gte('day', since)),
    q<Data['slotParty'][number]>('slot_party'),
    must<Data['requests']>(supabase.from('booking_requests').select('*').eq('coach_id', cid).gte('day', since)),
    q<Data['reqParty'][number]>('request_party'),
    must<Data['reviews']>(supabase.from('reviews').select('*').eq('coach_id', cid).order('day', { ascending: false })),
    role === 'coach' ? q<Data['reviewPrivate'][number]>('review_private') : Promise.resolve([]),
    q<Data['assessments'][number]>('assessments'),
    q<Data['asks'][number]>('asks'),
    must<{ day: string; n: number }[]>(supabase.rpc('day_request_counts', { p_from: today, p_to: addDays(today, 21) })),
  ]);
  const num = (v: unknown) => Number(v);
  return {
    kind: 'ok',
    data: {
      role, coach: { ...coach, band_step: num(coach.band_step) }, me: me ? { ...me, level: num(me.level) } : null,
      players: players.map((p) => ({ ...p, level: num(p.level) })), cards,
      history: history.map((h) => ({ ...h, level: num(h.level) })), groups, members, skills, options,
      workDays: workDays.map((w) => w.day), releases, slots, slotParty, requests, reqParty, reviews, reviewPrivate,
      assessments: assessments.map((a) => ({ ...a, level: num(a.level) })), asks,
      dayCounts: Object.fromEntries(counts.map((c) => [c.day, c.n])),
    },
  };
}

export function DataProvider({ initial, uid, children }: { initial: Data; uid: string; children: ReactNode }) {
  const [d, setD] = useState(initial);
  const [msg, setMsg] = useState<string | null>(null);
  const timer = useRef<number>();
  const tz = d.coach.timezone || 'Europe/Zurich';
  const [clock, setClock] = useState(0);
  useEffect(() => { const t = window.setInterval(() => setClock((c) => c + 1), 60_000); return () => clearInterval(t); }, []);
  const today = useMemo(() => todayIn(tz), [tz, clock]);
  const nowKey = useMemo(() => nowKeyIn(tz), [tz, clock]);

  const toast = useCallback((m: string) => {
    setMsg(m); window.clearTimeout(timer.current); timer.current = window.setTimeout(() => setMsg(null), 2800);
  }, []);
  const reload = useCallback(async () => {
    try { const r = await loadData(uid); if (r.kind === 'ok') setD(r.data); } catch (e) { toast(errMsg(e)); }
  }, [uid, toast]);
  const run = useCallback<Ctx['run']>(async (fn, ok) => {
    try {
      const r = (await fn()) as { error?: unknown } | undefined;
      if (r && r.error) throw r.error;
      await reload(); if (ok) toast(ok); return true;
    } catch (e) { toast(errMsg(e)); return false; }
  }, [reload, toast]);
  // refresh when the app comes back to the foreground (common on phones)
  useEffect(() => {
    const on = () => { if (document.visibilityState === 'visible') reload(); };
    document.addEventListener('visibilitychange', on); return () => document.removeEventListener('visibilitychange', on);
  }, [reload]);

  return (
    <DataCtx.Provider value={{ d, today, nowKey, reload, toast, run }}>
      {children}
      {msg && <div className="toast" role="status">{msg}</div>}
    </DataCtx.Provider>
  );
}
