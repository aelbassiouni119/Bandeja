// Read-only helpers that combine the loaded rows.
import type { Court, Data, PartyStatus, Place, Request, Slot } from './types';
import { addDays, first, hm, weekOf } from './util';

export const nameOf = (d: Data, pid: string | null) => {
  if (!pid) return '';
  return d.players.find((p) => p.id === pid)?.name || d.cards.find((c) => c.id === pid)?.name || 'Player';
};
export const photoOf = (d: Data, pid: string) => d.players.find((p) => p.id === pid)?.photo_path ?? d.cards.find((c) => c.id === pid)?.photo_path ?? null;
export const courtName = (d: { courts: { id: string; name: string }[] }, id: string | null) => (id ? d.courts.find((c) => c.id === id)?.name : undefined);
export const courtsAt = (d: { courts: Court[] }, placeId: string | null) => (placeId ? d.courts.filter((c) => c.place_id === placeId) : d.courts);
export const placeOfCourt = (d: { courts: Court[]; places: Place[] }, courtId: string | null) => { const c = d.courts.find((x) => x.id === courtId); return c ? d.places.find((p) => p.id === c.place_id) : undefined; };
export const groupName = (d: Data, gid: string | null) => (gid ? d.groups.find((g) => g.id === gid)?.name : undefined);
export const groupsOf = (d: Data, pid: string) => d.groups.filter((g) => d.members.some((m) => m.group_id === g.id && m.player_id === pid));
export const membersOf = (d: Data, gid: string) => d.members.filter((m) => m.group_id === gid).map((m) => m.player_id);
export const reviewsOf = (d: Data, pid: string) => d.reviews.filter((r) => r.player_id === pid).sort((a, b) => b.day.localeCompare(a.day) || b.created_at.localeCompare(a.created_at));
export const assessOf = (d: Data, pid: string) => d.assessments.filter((a) => a.player_id === pid).sort((a, b) => b.day.localeCompare(a.day) || b.created_at.localeCompare(a.created_at));
export const historyOf = (d: Data, pid: string): [string, number][] =>
  d.history.filter((h) => h.player_id === pid).sort((a, b) => a.day.localeCompare(b.day)).map((h) => [h.day, h.level]);
export const flagsOf = (d: Data, reviewId: string) => d.reviewPrivate.find((x) => x.review_id === reviewId)?.flags || [];
export const openAsks = (d: Data) => d.asks.filter((a) => a.status === 'open');

// Latest score per skill across reviews and level tests, with the one before it.
export function snapshot(d: Data, pid: string) {
  const src = [
    ...reviewsOf(d, pid).map((r) => ({ day: r.day, t: r.created_at, r: r.ratings })),
    ...assessOf(d, pid).map((a) => ({ day: a.day, t: a.created_at, r: a.scores })),
  ].sort((a, b) => b.day.localeCompare(a.day) || b.t.localeCompare(a.t));
  return d.skills.map((s) => {
    const v = src.filter((x) => x.r[s.name]).map((x) => x.r[s.name]);
    return { k: s.name, cur: v[0] || 0, prev: v[1] || 0 };
  }).filter((x) => x.cur);
}
export const testState = (d: Data, pid: string, today: string) => {
  const a = assessOf(d, pid)[0];
  if (!a) return 'none';
  return (new Date(today).getTime() - new Date(a.day).getTime()) / 864e5 >= 70 ? 'due' : 'ok';
};

// ---------- calendar ----------
export const isWork = (d: Data, day: string) => d.workDays.includes(day);
export const slotsOn = (d: Data, day: string) => d.slots.filter((s) => s.day === day).sort((a, b) => a.start_time.localeCompare(b.start_time));
export const reqsOn = (d: Data, day: string) => d.requests.filter((r) => r.day === day && r.status === 'open').sort((a, b) => a.start_time.localeCompare(b.start_time));
export const slotKey = (s: { day: string; start_time: string }) => s.day + ' ' + hm(s.start_time);
export const releaseOf = (d: Data, s: Slot) => d.releases.find((r) => r.id === s.release_id);
export const inPriority = (d: Data, s: Slot) => { const r = releaseOf(d, s); return !!r && Date.now() < new Date(r.priority_until).getTime(); };
export function offState(d: Data, day: string) {
  // coach sees all open requests; players get counts from the server
  const n = d.role === 'coach' ? reqsOn(d, day).length : d.dayCounts[day] || 0;
  const min = d.coach.off_day_min;
  return { n, min, ready: n >= min, lapse: addDays(day, -d.coach.cutoff_days) };
}
export const slotParty = (d: Data, sid: string) => d.slotParty.filter((p) => p.slot_id === sid);
export const reqParty = (d: Data, rid: string) => d.reqParty.filter((p) => p.request_id === rid);
export const partySize = (party: { status: PartyStatus }[], guests: string[]) => party.filter((p) => p.status !== 'declined').length + guests.length;
// "With …" as seen by the viewer: the host first (unless that is me), then the others, never me.
export function partyText(d: Data, party: { player_id: string; status: PartyStatus }[], guests: string[], me?: string, host?: string | null) {
  const bits = [
    ...(host && host !== me ? [first(nameOf(d, host))] : []),
    ...party.filter((m) => m.player_id !== me).map((m) => first(nameOf(d, m.player_id)) + (m.status === 'joined' ? '' : m.status === 'declined' ? ' (declined)' : ' (invited)')),
    ...guests.map((g) => g + ' (guest)'),
  ];
  return bits.length ? 'With ' + bits.join(', ') : '';
}
// Who is in a group request, for the coach: host, then each invitee with their answer, then guests.
export function peopleText(d: Data, r: Request) {
  const bits = [first(nameOf(d, r.player_id)) + ' (made it)',
    ...reqParty(d, r.id).map((m) => first(nameOf(d, m.player_id)) + (m.status === 'joined' ? ' (confirmed)' : m.status === 'declined' ? ' (declined)' : ' (invited)')),
    ...r.guests.map((g) => g + ' (guest)')];
  const free = r.seats - seatsTaken(d, r);
  if (free > 0) bits.push(free === 1 ? '1 open seat' : `${free} open seats`);
  return bits.join(' · ');
}
export function slotLabel(d: Data, s: Slot) {
  if (s.kind === 'group') return groupName(d, s.group_id) || 'Group session';
  if (s.status === 'booked') {
    const seats = seatsOfSlot(d, s), n = partySize(slotParty(d, s.id), s.guests);
    return first(nameOf(d, s.booked_by)) + (seats ? ` · ${seats.taken} of ${seats.of}` : n ? ` +${n}` : '');
  }
  if (s.status === 'draft') return 'Draft · not released';
  const rq = requestsOnSlot(d, s.id).length;
  if (rq) return `${rq} request${rq === 1 ? '' : 's'}`;
  return inPriority(d, s) ? 'Offered · players first' : 'Offered';
}

// ---------- requests ----------
// players I may invite: everyone of my coach who allows invites (names + photos only)
export const matesOf = (d: Data) => d.cards.filter((c) => c.id !== d.me?.id && c.allow_invites).sort((a, b) => a.name.localeCompare(b.name));
export const inRequest = (d: Data, r: Request, pid: string) => r.player_id === pid || reqParty(d, r.id).some((p) => p.player_id === pid);
// my open request for an offered slot, as requester or invitee
export const myRequestFor = (d: Data, slotId: string, pid: string) =>
  d.requests.find((r) => r.slot_id === slotId && r.status === 'open' && (r.player_id === pid || reqParty(d, r.id).some((p) => p.player_id === pid && p.status !== 'declined')));
export const requestsOnSlot = (d: Data, slotId: string) => d.requests.filter((r) => r.slot_id === slotId && r.status === 'open').sort((a, b) => a.created_at.localeCompare(b.created_at));
// seats taken on a group request: requester + invited or joined party + guests (same rule as the database)
export const seatsTaken = (d: Data, r: Request) => 1 + reqParty(d, r.id).filter((p) => p.status !== 'declined').length + r.guests.length;
// open group requests of my coach that I'm not in and that still have a free seat
export const openGroupRequests = (d: Data, pid: string, nowKey: string) =>
  d.requests.filter((r) => r.status === 'open' && r.kind === 'group' && slotKey(r) > nowKey && !inRequest(d, r, pid) && seatsTaken(d, r) < r.seats)
    .sort((a, b) => slotKey(a).localeCompare(slotKey(b)));
export const unreadCount = (d: Data) => d.notifications.filter((n) => !n.read_at).length;
// "2 of 3" for a booked slot that came from a group request
export function seatsOfSlot(d: Data, s: Slot): { taken: number; of: number } | null {
  const r = s.request_id ? d.requests.find((x) => x.id === s.request_id) : undefined;
  if (!r || r.kind !== 'group') return null;
  return { taken: 1 + slotParty(d, s.id).filter((p) => p.status === 'joined').length + s.guests.length, of: r.seats };
}
export const mineSlot = (d: Data, s: Slot, pid: string) =>
  s.booked_by === pid || slotParty(d, s.id).some((p) => p.player_id === pid && p.status === 'joined') ||
  (s.kind === 'group' && !!s.group_id && d.members.some((m) => m.group_id === s.group_id && m.player_id === pid));
export const upcomingFor = (d: Data, pid: string, nowKey: string) =>
  d.slots.filter((s) => s.status === 'booked' && slotKey(s) > nowKey && mineSlot(d, s, pid)).sort((a, b) => slotKey(a).localeCompare(slotKey(b)));

// Client-side copy of the database limits, so players see "Limit reached" before tapping.
// The database enforces the same rules in request_session / join_group_request / respond_invite.
function countFor(d: Data, pid: string, from: string, to: string) {
  const inR = (day: string) => day >= from && day <= to;
  const slots = d.slots.filter((s) => s.kind === 'private' && s.status === 'booked' && inR(s.day) &&
    (s.booked_by === pid || slotParty(d, s.id).some((p) => p.player_id === pid && p.status === 'joined'))).length;
  const reqs = d.requests.filter((r: Request) => r.status === 'open' && inR(r.day) &&
    (r.player_id === pid || reqParty(d, r.id).some((p) => p.player_id === pid && p.status === 'joined'))).length;
  return slots + reqs;
}
export function limitHit(d: Data, pid: string, day: string) {
  const c = d.coach, [mon, sun] = weekOf(day);
  if (c.max_day && countFor(d, pid, day, day) >= c.max_day) return `You can have up to ${c.max_day} session${c.max_day === 1 ? '' : 's'} a day, and that day is full for you.`;
  if (c.max_week && countFor(d, pid, mon, sun) >= c.max_week) return `You can have up to ${c.max_week} session${c.max_week === 1 ? '' : 's'} a week, and that week is full for you.`;
  return null;
}
export const weekUsed = (d: Data, pid: string, day: string) => { const [mon, sun] = weekOf(day); return countFor(d, pid, mon, sun); };

// Past booked sessions from the last week that still have players without a review.
// Sessions waiting for a review stay until reviewed or dismissed; they do not expire.
export function pendingReviews(d: Data, nowKey: string, _today: string) {
  return d.slots.filter((s) => s.status === 'booked' && slotKey(s) < nowKey).map((s) => {
    const people = s.kind === 'group' && s.group_id ? membersOf(d, s.group_id)
      : [s.booked_by!, ...slotParty(d, s.id).filter((p) => p.status === 'joined').map((p) => p.player_id)].filter(Boolean);
    const todo = people.filter((pid) => !d.reviews.some((r) => r.slot_id === s.id && r.player_id === pid));
    return { slot: s, people, todo };
  }).filter((x) => x.todo.length && x.people.length).sort((a, b) => slotKey(b.slot).localeCompare(slotKey(a.slot)));
}

// ---------- court availability (times only, from court_busy_times)
const mins = (t: string) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5));
export const courtFree = (d: Data, courtId: string, day: string, time: string, len: number) =>
  !d.busy.some((b) => b.court_id === courtId && b.day === day && mins(b.start_time) < mins(time) + len && mins(time) < mins(b.start_time) + b.duration);
// is any court free at this time?
export const anyCourtFree = (d: Data, day: string, time: string, len: number, placeId?: string | null) => courtsAt(d, placeId ?? null).some((c) => courtFree(d, c.id, day, time, len));
