// Tournament data: loaded on the Tournaments tab only (desk, coach and player), separate from the main Data object.
import { useCallback, useEffect, useState } from 'react';
import { supabase } from './supabase';
import type { Competitor, CompetitorCard, Delta, Division, Entry, Match, Place, Provider, RankRow, RatingEvent, Tournament } from './types';
import { errMsg } from './util';

export type TData = {
  me: Competitor | null;                 // my profile, once I have one
  tournaments: Tournament[];             // every tournament I may see, soonest first
  divisions: Division[];
  entries: Entry[];                      // mine, and the accepted ones of tournaments I may see
  matches: Match[];
  cards: Record<string, CompetitorCard>; // everyone who appears in an entry
  providers: Provider[];
  places: Place[];
  courts: { id: string; name: string; place_id: string }[];
  events: RatingEvent[];                 // my rating history, oldest first
  deltas: Record<string, Delta[]>;       // finished tournament id → how everyone's points moved
  ranking: RankRow[];                    // top 100 of my country
  myRank: number | null;
};

async function rows<T>(q: PromiseLike<{ data: unknown; error: unknown }>, fallback: T): Promise<T> {
  const { data, error } = await q;
  if (error) throw error;
  return (data ?? fallback) as T;
}

// part-2 tables and functions (0018): before that migration is applied they fail, and the tab must still work
async function soft<T>(q: PromiseLike<{ data: unknown; error: unknown }>, fallback: T): Promise<T> {
  const { data, error } = await q;
  if (error) { console.warn('tournaments: part-2 data unavailable', error); return fallback; }
  return (data ?? fallback) as T;
}

type NameRow = { kind: 'provider' | 'place' | 'court'; id: string; name: string; parent: string | null };
export async function loadTournaments(): Promise<TData> {
  await supabase.rpc('tidy_entries');   // invitations past their 48 hours are dropped before we read
  const [meRows, tournaments, divisions, entries, matches, names, eventRows] = await Promise.all([
    rows<Competitor[]>(supabase.from('competitors').select('*').limit(1), []),
    rows<Tournament[]>(supabase.from('tournaments').select('*'), []),
    rows<Division[]>(supabase.from('divisions').select('*').order('position'), []),
    rows<Entry[]>(supabase.from('entries').select('*'), []),
    rows<Match[]>(supabase.from('matches').select('*').order('day').order('start_time'), []),
    rows<NameRow[]>(supabase.rpc('tournament_names'), []),   // providers, places and courts behind the tournaments I may see
    soft<RatingEvent[]>(supabase.from('rating_events').select('*').order('seq'), []),   // only my own rows are readable
  ]);
  const me = meRows[0] ? { ...meRows[0], rating: Number(meRows[0].rating) } : null;
  const finished = tournaments.filter((t) => t.status === 'finished');
  const [deltaLists, rankRows, rankMe] = await Promise.all([
    Promise.all(finished.map((t) => soft<Delta[]>(supabase.rpc('tournament_deltas', { p_tournament: t.id }), []))),
    me ? soft<RankRow[]>(supabase.rpc('country_ranking', { p_country: me.country, p_limit: 100 }), []) : Promise.resolve([] as RankRow[]),
    me ? supabase.rpc('my_rank').then((r) => (r.data == null ? null : Number(r.data))) : Promise.resolve(null),
  ]);
  const deltas: Record<string, Delta[]> = {};
  finished.forEach((t, i) => { deltas[t.id] = deltaLists[i].map((x) => ({ ...x, delta: Number(x.delta), after: Number(x.after) })); });
  const events = eventRows.map((e) => ({ ...e, before: Number(e.before), after: Number(e.after), delta: Number(e.delta) }));
  const providers: Provider[] = names.filter((n) => n.kind === 'provider').map((n) => ({ id: n.id, name: n.name }));
  const places = names.filter((n) => n.kind === 'place').map((n) => ({ id: n.id, name: n.name, provider_id: n.parent || '' } as Place));
  const courts = names.filter((n) => n.kind === 'court').map((n) => ({ id: n.id, name: n.name, place_id: n.parent || '' }));
  const ids = [...new Set(entries.flatMap((e) => [e.p1, e.p2]))];
  const cardRows = ids.length ? await rows<CompetitorCard[]>(supabase.from('competitor_cards').select('*').in('id', ids), []) : [];
  if (me && !cardRows.some((c) => c.id === me.id)) cardRows.push({ id: me.id, tag: me.tag, name: me.name, country: me.country, city: me.city, rating: Math.round(me.rating), matches_played: me.matches_played });
  tournaments.sort((a, b) => a.days[0].localeCompare(b.days[0]) || a.name.localeCompare(b.name));
  return { me, tournaments, divisions, entries, matches, cards: Object.fromEntries(cardRows.map((c) => [c.id, c])), providers, places, courts, events, deltas, ranking: rankRows, myRank: rankMe };
}

// state + reload + live updates for the tables above
export function useTournaments() {
  const [td, setTd] = useState<TData | null>(null);
  const [err, setErr] = useState('');
  const reload = useCallback(async () => { try { setTd(await loadTournaments()); setErr(''); } catch (e) { setErr(errMsg(e)); } }, []);
  useEffect(() => {
    reload();
    let t = 0;
    const soon = () => { window.clearTimeout(t); t = window.setTimeout(reload, 400); };
    const ch = supabase.channel('tournaments').on('postgres_changes', { event: '*', schema: 'public', table: 'entries' }, soon)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'tournaments' }, soon)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'matches' }, soon)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'rating_events' }, soon).subscribe();
    return () => { supabase.removeChannel(ch); window.clearTimeout(t); };
  }, [reload]);
  return { td, err, reload };
}

// ---------- helpers ----------
export const divisionsOf = (td: TData, t: Tournament) => td.divisions.filter((d) => d.tournament_id === t.id).sort((a, b) => a.position - b.position);
// pairs that count for the division: accepted ones (an invitation binds nobody until it is accepted)
export const entriesOf = (td: TData, div: Division) => td.entries.filter((e) => e.division_id === div.id && e.status === 'accepted');
export const pendingOf = (td: TData, div: Division) => td.entries.filter((e) => e.division_id === div.id && e.status === 'pending');
export const nameOf = (td: TData, cid: string) => td.cards[cid]?.name || 'Player';
export const firstOf = (td: TData, cid: string) => nameOf(td, cid).split(/\s+/)[0];
export const pairName = (td: TData, e: Entry | undefined) => (e ? `${firstOf(td, e.p1)} & ${firstOf(td, e.p2)}` : '?');
export const entryById = (td: TData, id: string) => td.entries.find((e) => e.id === id);
export const myEntryIn = (td: TData, t: Tournament) => {
  const me = td.me?.id; if (!me) return undefined;
  const divIds = divisionsOf(td, t).map((d) => d.id);
  return td.entries.find((e) => divIds.includes(e.division_id) && (e.p1 === me || e.p2 === me) && (e.status === 'pending' || e.status === 'accepted'));
};
export const placeName = (td: TData, t: Tournament) => td.places.find((p) => p.id === t.place_id)?.name || '';
export const providerName = (td: TData, t: Tournament) => td.providers.find((p) => p.id === t.provider_id)?.name || '';
export const courtName = (td: TData, id: string) => td.courts.find((c) => c.id === id)?.name || 'Court';
export const regOpen = (t: Tournament) => t.status === 'open' && new Date(t.registration_until).getTime() > Date.now();
// why I can't enter a division, or nothing when I can (partner rating known or not)
// Without a partner only the floor and the room count; the ceiling is on the pair's average, so it waits for the partner.
export function eligibility(td: TData, div: Division, partnerRating?: number): string | null {
  const me = td.me; if (!me) return 'Get your player ID first.';
  if (me.rating < div.min_rating) return `You need ${div.min_rating} points for ${div.name}.`;
  if (partnerRating !== undefined) {
    if (partnerRating < div.min_rating) return `Your partner needs ${div.min_rating} points for ${div.name}.`;
    if ((me.rating + partnerRating) / 2 > div.max_rating) return `Together you are above ${div.max_rating}. Pick a higher division.`;
  }
  if (entriesOf(td, div).length >= div.max_pairs) return `${div.name} is full.`;
  return null;
}
// a timestamp as the value of a datetime-local input, in the browser's time zone
export const toLocalInput = (ts: string) => { const d = new Date(ts); const p = (n: number) => String(n).padStart(2, '0'); return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`; };
export const fmtDays = (days: string[], fmt: (s: string) => string) => (days.length === 1 ? fmt(days[0]) : `${fmt(days[0])} – ${fmt(days[days.length - 1])}`);

// ---------- scores and results ----------
export const scoreText = (score: number[][] | null) => (score ? score.map((s) => `${s[0]}-${s[1]}`).join(' ') : '');
// my entry in a match, or undefined when I'm not playing it
export const pairOfMe = (td: TData, m: Match) => { const me = td.me?.id; if (!me) return undefined; return [m.entry_a, m.entry_b].find((id) => { const e = entryById(td, id); return e && (e.p1 === me || e.p2 === me); }); };
export const matchStarted = (m: Match) => new Date(`${m.day}T${m.start_time}`).getTime() <= Date.now();
export const canReport = (td: TData, m: Match) => !!pairOfMe(td, m) && (m.status === 'scheduled' || m.status === 'reported') && matchStarted(m);
export const canConfirm = (td: TData, m: Match) => { const mine = pairOfMe(td, m); if (!mine || m.status !== 'reported' || !m.reported_by) return false; const rep = entryById(td, mine); return !(rep && (rep.p1 === m.reported_by || rep.p2 === m.reported_by)); };
export function matchStatusText(td: TData, m: Match): string {
  if (m.status === 'scheduled') return matchStarted(m) ? 'waiting for the score' : 'scores open after the match';
  if (m.status === 'reported') return m.note ? `disputed: ${m.note}` : `${firstOf(td, m.reported_by || '')} reported ${scoreText(m.score)}, waiting for the other pair`;
  if (m.status === 'confirmed') return `${scoreText(m.score)} · confirmed`;
  return m.status;   // walkover | void
}
export type ResultRow = { entry: Entry; wins: number; played: number; sets: number; games: number };
// standings of a division: wins, then set difference, then game difference
export function standings(td: TData, div: Division): ResultRow[] {
  const rows = new Map<string, ResultRow>();
  td.entries.filter((e) => e.division_id === div.id && e.status === 'accepted').forEach((e) => rows.set(e.id, { entry: e, wins: 0, played: 0, sets: 0, games: 0 }));
  td.matches.filter((m) => m.division_id === div.id && (m.status === 'confirmed' || m.status === 'walkover')).forEach((m) => {
    const a = rows.get(m.entry_a), b = rows.get(m.entry_b); if (!a || !b) return;
    a.played++; b.played++;
    if (m.winner === m.entry_a) a.wins++; else if (m.winner === m.entry_b) b.wins++;
    (m.score || []).forEach(([x0, y0], i) => { const tb = i === 2 && Math.max(x0, y0) >= 10; const x = tb ? Number(x0 > y0) : x0, y = tb ? Number(y0 > x0) : y0;   // a super tie-break counts as one game
      a.games += x - y; b.games += y - x; if (x > y) { a.sets++; b.sets--; } else if (y > x) { b.sets++; a.sets--; } });
  });
  return [...rows.values()].sort((p, q) => q.wins - p.wins || q.sets - p.sets || q.games - p.games);
}
export const deltaOf = (td: TData, t: Tournament, cid: string) => td.deltas[t.id]?.find((d) => d.competitor_id === cid)?.delta;
export const signed = (n: number) => { const r = Math.round(n); return r > 0 ? `+${r}` : r < 0 ? `−${-r}` : '0'; };
