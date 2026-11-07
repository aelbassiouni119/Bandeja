import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { supabase } from './supabase';
import type { Customer, VenueAdmin, Data, DeskData, Coach, Place, Player, Provider, ProviderCoach, Slot, TestDraft, View } from './types';
import { addDays, errMsg, nowKeyIn, todayIn } from './util';

type AnyData = Data | DeskData;
type Ctx = {
  d: AnyData;
  today: string;
  nowKey: string;
  reload: () => Promise<void>;
  /** the place new things go to (coach) or the place being looked at (desk); remembered per device */
  place: Place | null;
  setPlace: (id: string) => void;
  toast: (msg: string) => void;
  /** run a write, toast the error if it fails, reload on success */
  run: (fn: () => PromiseLike<{ error: unknown } | unknown>, ok?: string) => Promise<boolean>;
  /** switch between the coach and player side (only when d.canSwitch) */
  setView: (v: View) => void;
};
const DataCtx = createContext<Ctx | null>(null);
function useCtx() { const c = useContext(DataCtx); if (!c) throw new Error('no data'); return c; }
/** coach and player screens */
export const useApp = () => useCtx() as Omit<Ctx, 'd'> & { d: Data };
/** desk screens */
export const useDesk = () => useCtx() as Omit<Ctx, 'd'> & { d: DeskData };

async function must<T>(p: PromiseLike<{ data: unknown; error: unknown }>): Promise<T> {
  const { data, error } = await p;
  if (error) throw error;
  return (data ?? []) as T;
}
// for tables/functions from a migration that may not be applied yet: the app keeps working without them
async function maybe<T>(p: PromiseLike<{ data: unknown; error: unknown }>, fallback: T): Promise<T> {
  try { const { data, error } = await p; return error ? fallback : ((data ?? fallback) as T); } catch { return fallback; }
}

const PLACE_KEY = 'bandeja-place';
// courts by position, then name (position exists from 0016 on)
const sortCourts = <T extends { name: string; position?: number }>(cs: T[]) => [...cs].sort((a, b) => (a.position ?? 0) - (b.position ?? 0) || a.name.localeCompare(b.name));

export type LoadResult = { kind: 'ok'; data: AnyData } | { kind: 'none' };

// `view` is the preferred side when the login can act as both (coach or admin, and player of the same coach).
export async function loadData(uid: string, view: View = 'coach'): Promise<LoadResult> {
  // coaches I own or administer (see my_coach_ids in the migration), and player rows linked to me
  const [coachIds, mine, isDesk] = await Promise.all([
    must<string[]>(supabase.rpc('my_coach_ids')),
    must<Player[]>(supabase.from('players').select('*').eq('user_id', uid)),
    maybe<boolean>(supabase.rpc('is_venue_admin'), false).then((v) => v === true),
  ]);
  const coachRows = coachIds.length ? await must<Coach[]>(supabase.from('coaches').select('*').in('id', coachIds).order('created_at').order('id')) : [];
  const asPlayer = mine[0];   // a coach may also be a player of another coach (or of themselves, for testing)
  const views: View[] = [];
  if (coachRows.length) views.push('coach');
  if (asPlayer || (!coachRows.length && mine.length)) views.push('player');
  if (isDesk) views.push('desk');
  if (!views.length) return { kind: 'none' };
  // the desk side: everything per court and coach, nothing per player beyond names
  if (isDesk && (view === 'desk' || views.length === 1)) return { kind: 'ok', data: await loadDesk(uid, views) };
  let role: 'coach' | 'player'; let coach: Coach; let me: Player | null = null;
  if (coachRows.length && !(views.includes('player') && view === 'player')) { role = 'coach'; coach = coachRows[0]; }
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
    reviews, reviewPrivate, assessments, asks, counts, notifications, providers, places, links, courts, moves, busy, drafts] = await Promise.all([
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
    maybe<Provider[]>(supabase.from('providers').select('id,name').order('name'), []),
    maybe<Place[]>(supabase.from('places').select('*').order('position').order('name'), []),
    role === 'coach' ? maybe<ProviderCoach[]>(supabase.from('provider_coaches').select('provider_id,coach_id,status').eq('coach_id', cid), []) : Promise.resolve([] as ProviderCoach[]),
    maybe<Data['courts']>(supabase.from('courts').select('*').order('name'), []).then(sortCourts),   // select * : works before 0016 adds place_id/position
    role === 'coach' ? maybe<Data['moves']>(supabase.from('moves').select('*').eq('coach_id', cid).eq('status', 'open'), []) : Promise.resolve([] as Data['moves']),
    maybe<Data['busy']>(supabase.from('court_busy_times').select('*').gte('day', today).lte('day', addDays(today, 42)), []),
    role === 'coach' ? maybe<TestDraft[]>(supabase.from('test_drafts').select('*').eq('coach_id', cid), []) : Promise.resolve([] as TestDraft[]),
  ]);
  const num = (v: unknown) => Number(v);
  return {
    kind: 'ok',
    data: {
      role, views, coach: { ...coach, band_step: num(coach.band_step) }, me: me ? { ...me, level: num(me.level) } : null,
      players: players.map((p) => ({ ...p, level: num(p.level) })), cards,
      history: history.map((h) => ({ ...h, level: num(h.level) })), groups, members, skills, options,
      workDays: workDays.map((w) => w.day), releases, slots, slotParty, requests, reqParty, reviews, reviewPrivate,
      assessments: assessments.map((a) => ({ ...a, level: num(a.level) })), asks,
      dayCounts: Object.fromEntries(counts.map((c) => [c.day, c.n])),
      notifications, providers, places, links, courts, moves, busy, drafts,
    },
  };
}

async function loadDesk(uid: string, views: View[]): Promise<DeskData> {
  // one week back, nine weeks ahead; the desk looks at days, not history
  const firstPlace = await maybe<{ timezone: string }[]>(supabase.from('places').select('timezone').order('position').limit(1), []);
  const today = todayIn(firstPlace[0]?.timezone || 'Europe/Zurich'), from = addDays(today, -7), to = addDays(today, 63);
  const [user, admins, providers, places, coaches, players, customers, courts, pending, slots, rentals, moves, blocks] = await Promise.all([
    supabase.auth.getUser().then((r) => r.data.user),
    maybe<VenueAdmin[]>(supabase.from('venue_admins').select('*').order('email'), []),
    maybe<Provider[]>(supabase.from('providers').select('*').order('name'), []),
    maybe<Place[]>(supabase.from('places').select('*').order('position').order('name'), []),
    must<Coach[]>(supabase.from('coaches').select('*').order('created_at')),
    must<Player[]>(supabase.from('players').select('*').order('name')),
    maybe<Customer[]>(supabase.from('provider_players').select('*').order('name'), []),
    must<DeskData['courts']>(supabase.from('courts').select('*').order('name')).then(sortCourts),
    maybe<DeskData['pending']>(supabase.from('pending_coaches').select('coach_id,name,created_at').order('created_at'), []),
    must<Slot[]>(supabase.from('slots').select('*').gte('day', from).lte('day', to)),
    must<DeskData['rentals']>(supabase.from('rentals').select('*').gte('day', from).lte('day', to)),
    must<DeskData['moves']>(supabase.from('moves').select('*').order('created_at', { ascending: false }).limit(100)),
    maybe<DeskData['blocks']>(supabase.from('court_busy_times').select('court_id,day,start_time,duration').eq('kind', 'tournament').gte('day', from).lte('day', to), []),
  ]);
  const ids = slots.map((s) => s.id);
  const slotParty = ids.length ? must<DeskData['slotParty']>(supabase.from('slot_party').select('*').in('slot_id', ids)) : Promise.resolve([] as DeskData['slotParty']);
  return { role: 'desk', views, me: { name: 'Desk', email: user?.email || '' }, admin: admins.find((a) => a.user_id === uid) || { provider_id: '', place_id: null }, admins, providers, places, pending, coaches: coaches.map((c) => ({ ...c, band_step: Number(c.band_step) })),
    players: players.map((p) => ({ ...p, level: Number(p.level) })), customers, courts, slots, slotParty: await slotParty, rentals, moves, blocks };
}

export function DataProvider({ initial, uid, view, setView, children }: { initial: AnyData; uid: string; view: View; setView: (v: View) => void; children: ReactNode }) {
  const [d, setD] = useState(initial);
  const [msg, setMsg] = useState<string | null>(null);
  const timer = useRef<number>();
  const tz = (d.role === 'desk' ? d.places[0]?.timezone : d.coach.timezone) || 'Europe/Zurich';
  const [clock, setClock] = useState(0);
  useEffect(() => { const t = window.setInterval(() => setClock((c) => c + 1), 60_000); return () => clearInterval(t); }, []);
  const today = useMemo(() => todayIn(tz), [tz, clock]);
  const nowKey = useMemo(() => nowKeyIn(tz), [tz, clock]);
  // the selected place: remembered per device; falls back to the first place I may see
  const [placeId, setPlaceId] = useState<string | null>(() => { try { return localStorage.getItem(PLACE_KEY); } catch { return null; } });
  // 'all' (desk main admin) means no single place
  const place = useMemo(() => (placeId === 'all' || (placeId === null && d.role === 'desk' && d.admin.place_id === null) ? null : d.places.find((p) => p.id === placeId) || d.places[0] || null), [d, placeId]);
  const setPlace = useCallback((id: string) => { setPlaceId(id); try { localStorage.setItem(PLACE_KEY, id); } catch { /* ignore */ } }, []);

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
    <DataCtx.Provider value={{ d, today, nowKey, reload, toast, run, setView, place, setPlace }}>
      {children}
      {msg && <div className="toast" role="status">{msg}</div>}
    </DataCtx.Provider>
  );
}
