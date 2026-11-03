// Tournament data: loaded on the Tournaments tab only (desk, coach and player), separate from the main Data object.
import { useCallback, useEffect, useState } from 'react';
import { supabase } from './supabase';
import type { Competitor, CompetitorCard, Division, Entry, Match, Place, Provider, Tournament } from './types';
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
};

async function rows<T>(q: PromiseLike<{ data: unknown; error: unknown }>, fallback: T): Promise<T> {
  const { data, error } = await q;
  if (error) throw error;
  return (data ?? fallback) as T;
}

type NameRow = { kind: 'provider' | 'place' | 'court'; id: string; name: string; parent: string | null };
export async function loadTournaments(): Promise<TData> {
  await supabase.rpc('tidy_entries');   // invitations past their 48 hours are dropped before we read
  const [meRows, tournaments, divisions, entries, matches, names] = await Promise.all([
    rows<Competitor[]>(supabase.from('competitors').select('*').limit(1), []),
    rows<Tournament[]>(supabase.from('tournaments').select('*'), []),
    rows<Division[]>(supabase.from('divisions').select('*').order('position'), []),
    rows<Entry[]>(supabase.from('entries').select('*'), []),
    rows<Match[]>(supabase.from('matches').select('*').order('day').order('start_time'), []),
    rows<NameRow[]>(supabase.rpc('tournament_names'), []),   // providers, places and courts behind the tournaments I may see
  ]);
  const providers: Provider[] = names.filter((n) => n.kind === 'provider').map((n) => ({ id: n.id, name: n.name }));
  const places = names.filter((n) => n.kind === 'place').map((n) => ({ id: n.id, name: n.name, provider_id: n.parent || '' } as Place));
  const courts = names.filter((n) => n.kind === 'court').map((n) => ({ id: n.id, name: n.name, place_id: n.parent || '' }));
  const ids = [...new Set(entries.flatMap((e) => [e.p1, e.p2]))];
  const cardRows = ids.length ? await rows<CompetitorCard[]>(supabase.from('competitor_cards').select('*').in('id', ids), []) : [];
  const me = meRows[0] ? { ...meRows[0], rating: Number(meRows[0].rating) } : null;
  if (me && !cardRows.some((c) => c.id === me.id)) cardRows.push({ id: me.id, tag: me.tag, name: me.name, country: me.country, city: me.city, rating: Math.round(me.rating), matches_played: me.matches_played });
  tournaments.sort((a, b) => a.days[0].localeCompare(b.days[0]) || a.name.localeCompare(b.name));
  return { me, tournaments, divisions, entries, matches, cards: Object.fromEntries(cardRows.map((c) => [c.id, c])), providers, places, courts };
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
      .on('postgres_changes', { event: '*', schema: 'public', table: 'matches' }, soon).subscribe();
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
