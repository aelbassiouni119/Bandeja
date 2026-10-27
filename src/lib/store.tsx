import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { supabase } from './supabase';
import type { Data, Coach, InvitedCoach, Player, View } from './types';
import { addDays, errMsg, nowKeyIn, todayIn } from './util';

type Ctx = {
  d: Data;
  today: string;
  nowKey: string;
  reload: () => Promise<void>;
  toast: (msg: string) => void;
  /** run a write, toast the error if it fails, reload on success */
  run: (fn: () => PromiseLike<{ error: unknown } | unknown>, ok?: string) => Promise<boolean>;
  /** switch between the coach and player side (only when d.canSwitch) */
  setView: (v: View) => void;
};
const DataCtx = createContext<Ctx | null>(null);
export const useApp = () => { const c = useContext(DataCtx); if (!c) throw new Error('no data'); return c; };

async function must<T>(p: PromiseLike<{ data: unknown; error: unknown }>): Promise<T> {
  const { data, error } = await p;
  if (error) throw error;
  return (data ?? []) as T;
}

export type LoadResult = { kind: 'ok'; data: Data } | { kind: 'none' };

// `view` is the preferred side when the login can act as both (coach or admin, and player of the same coach).
export async function loadData(uid: string, view: View = 'coach'): Promise<LoadResult> {
  // coaches I own or administer (see my_coach_ids in the migration), and player rows linked to me
  const [coachIds, mine] = await Promise.all([
    must<string[]>(supabase.rpc('my_coach_ids')),
    must<Player[]>(supabase.from('players').select('*').eq('user_id', uid)),
  ]);
  const coachRows = coachIds.length ? await must<Coach[]>(supabase.from('coaches').select('*').in('id', coachIds).order('created_at').order('id')) : [];
  const asPlayer = coachRows.length ? mine.find((p) => p.coach_id === coachRows[0].id) : mine[0];
  const canSwitch = coachRows.length > 0 && !!asPlayer;
  let role: View; let coach: Coach; let me: Player | null = null;
  if (coachRows.length && !(canSwitch && view === 'player')) { role = 'coach'; coach = coachRows[0]; }
  else {
    if (!mine.length) return { kind: 'none' };
    me = asPlayer || mine[0]; role = 'player';
    me = { ...me, name: me.own_name || me.name };
    const c = await must<Coach[]>(supabase.from('coaches').select('*').eq('id', me.coach_id));
    coach = c[0];
  }
  const cid = coach.id, today = todayIn(coach.timezone || 'Europe/Zurich'), since = addDays(today, -28);
  const q = <T,>(table: string, cols = '*') => must<T[]>(supabase.from(table).select(cols).eq('coach_id', cid));
  const [players, cards, history, groups, members, skills, options, workDays, releases, slots, slotParty, requests, reqParty,
    reviews, reviewPrivate, assessments, asks, counts, notifications, invitedCoaches] = await Promise.all([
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
    role === 'player' ? must<Data['notifications']>(supabase.from('notifications').select('*').eq('player_id', me!.id).order('created_at', { ascending: false }).limit(50)) : Promise.resolve([]),
    role === 'coach' ? must<InvitedCoach[]>(supabase.from('invited_coaches').select('*').eq('invited_by', cid).order('created_at')) : Promise.resolve([] as InvitedCoach[]),
  ]);
  const num = (v: unknown) => Number(v);
  return {
    kind: 'ok',
    data: {
      role, canSwitch, coach: { ...coach, band_step: num(coach.band_step) }, me: me ? { ...me, level: num(me.level) } : null,
      players: players.map((p) => ({ ...p, level: num(p.level) })), cards,
      history: history.map((h) => ({ ...h, level: num(h.level) })), groups, members, skills, options,
      workDays: workDays.map((w) => w.day), releases, slots, slotParty, requests, reqParty, reviews, reviewPrivate,
      assessments: assessments.map((a) => ({ ...a, level: num(a.level) })), asks,
      dayCounts: Object.fromEntries(counts.map((c) => [c.day, c.n])),
      notifications, invitedCoaches,
    },
  };
}

export function DataProvider({ initial, uid, view, setView, children }: { initial: Data; uid: string; view: View; setView: (v: View) => void; children: ReactNode }) {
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
    try { const r = await loadData(uid, view); if (r.kind === 'ok') setD(r.data); } catch (e) { toast(errMsg(e)); }
  }, [uid, view, toast]);
  const run = useCallback<Ctx['run']>(async (fn, ok) => {
    try {
      const r = (await fn()) as { error?: unknown } | undefined;
      if (r && r.error) throw r.error;
      await reload(); if (ok) toast(ok); return true;
    } catch (e) { toast(errMsg(e)); return false; }
  }, [reload, toast]);
  // Live updates: the database tells us when a row we may read changes, and we reload (a short delay merges bursts).
  // Also refresh on returning to the foreground, and every 2 minutes as a fallback if the socket dropped.
  useEffect(() => {
    let t = 0;
    const soon = () => { window.clearTimeout(t); t = window.setTimeout(() => reload(), 400); };
    const ch = supabase.channel('live-' + uid).on('postgres_changes', { event: '*', schema: 'public' }, soon).subscribe();
    const on = () => { if (document.visibilityState === 'visible') reload(); };
    document.addEventListener('visibilitychange', on);
    const poll = window.setInterval(() => { if (document.visibilityState === 'visible') reload(); }, 120_000);
    return () => { supabase.removeChannel(ch); document.removeEventListener('visibilitychange', on); clearInterval(poll); window.clearTimeout(t); };
  }, [reload, uid]);

  return (
    <DataCtx.Provider value={{ d, today, nowKey, reload, toast, run, setView }}>
      {children}
      {msg && <div className="toast" role="status">{msg}</div>}
    </DataCtx.Provider>
  );
}
