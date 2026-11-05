import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';
import type { Request, Slot } from '../lib/types';
import { addDays, D, first, fmt, fmtDT, hm, short, timesFor, WD, WDL, weekOf } from '../lib/util';
import { anyCourtFree, courtFree, courtsAt, courtName, groupName, placeOfCourt, inPriority, isWork, limitHit, matesOf, myRequestFor, nameOf, offState, openGroupRequests, partyText, photoOf, releaseOf, reqParty, seatsTaken, slotKey, slotParty, upcomingFor, weekUsed } from '../lib/derive';
import { Avatar, Pick, Sheet, SheetHead } from '../ui/kit';
import { CourtsSheet } from '../ui/CourtsSheet';

type Party = { party: string[]; guests: string[] };

function PartyPicker({ value, onChange }: { value: Party; onChange: (v: Party) => void }) {
  const { d, toast } = useApp();
  const [open, setOpen] = useState(false); const [guest, setGuest] = useState('');
  const ms = matesOf(d), n = value.party.length + value.guests.length;
  const full = () => { toast('A session is you and up to 2 others. The coach plays too.'); };
  const addGuest = () => { const g = guest.trim(); if (!g) return; if (n >= 2) { full(); return; } onChange({ ...value, guests: [...value.guests, g] }); setGuest(''); setOpen(false); };
  return (
    <div className="field"><span className="lbl">Who else is playing? <span className="help">Up to 2 others. The coach plays too. Players you pick get an invite.</span></span>
      <div className="pick">
        {ms.map((m) => <button key={m.id} type="button" aria-pressed={value.party.includes(m.id)} onClick={() => {
          if (value.party.includes(m.id)) onChange({ ...value, party: value.party.filter((x) => x !== m.id) });
          else if (n >= 2) full(); else onChange({ ...value, party: [...value.party, m.id] });
        }}><Avatar name={m.name} path={m.photo_path} />{m.name}</button>)}
        {value.guests.map((g, k) => <button key={g + k} type="button" className="guest" aria-pressed="true" aria-label={'Remove ' + g} onClick={() => onChange({ ...value, guests: value.guests.filter((_, j) => j !== k) })}>{g}</button>)}
        {!open && <button type="button" className="add" disabled={n >= 2} onClick={() => setOpen(true)}>+ Someone else</button>}
      </div>
      {open && <span className="addrow"><input type="text" autoFocus placeholder="Their name" aria-label="Guest name" value={guest} onChange={(e) => setGuest(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); addGuest(); } }} />
        <button type="button" className="btn sm primary" onClick={addGuest}>Add</button><button type="button" className="btn sm" onClick={() => { setOpen(false); setGuest(''); }}>Cancel</button></span>}
      {!ms.length && <span className="muted" style={{ fontSize: 13 }}>Players who allow invites show up here. Anyone else you can add by name.</span>}
      {value.guests.length > 0 && <span className="muted" style={{ fontSize: 13 }}>Tell {first(d.coach.name)} who's coming.</span>}
    </div>
  );
}

// Seats on a group request: the people picked, or 3 when the host wants the coach or other players to fill the rest.
const seatsFor = (party: Party, open: boolean) => open ? 3 : 1 + party.party.length + party.guests.length;
function OpenPick({ value, onChange, n }: { value: boolean; onChange: (v: boolean) => void; n: number }) {
  const { d } = useApp();
  if (n >= 2) return null;
  return (
    <div className="field"><span className="lbl">Still room for {2 - n === 1 ? 'one more' : 'two more'}</span>
      <Pick options={[['no', 'Just us'], ['yes', 'Anyone can join']]} value={value ? 'yes' : 'no'} onChange={(v) => onChange(v === 'yes')} />
      {value && <span className="muted" style={{ fontSize: 13 }}>Other players can join, or {first(d.coach.name)} can add someone.</span>}
    </div>
  );
}

// Request an offered slot. The coach confirms one request per slot.
function RequestSheet({ slot, onClose }: { slot: Slot; onClose: () => void }) {
  const { d, run } = useApp();
  const [kind, setKind] = useState<'solo' | 'others'>('solo');
  const [party, setParty] = useState<Party>({ party: [], guests: [] });
  const [openTo, setOpenTo] = useState(false);
  const n = party.party.length + party.guests.length;
  const confirm = async () => {
    const grp = kind === 'others';
    const ok = await run(() => supabase.rpc('request_session', {
      p_coach: d.coach.id, p_day: null, p_time: null, p_kind: grp ? 'group' : 'private',
      p_party: grp ? party.party : [], p_guests: grp ? party.guests : [], p_slot: slot.id, p_seats: grp ? seatsFor(party, openTo) : 1,
    }), `Requested ${fmt(slot.day)}, ${hm(slot.start_time)}. ${first(d.coach.name)} confirms it.`);
    if (ok) onClose();
  };
  return (
    <Sheet onClose={onClose} labelledBy="rq-h">
      <SheetHead id="rq-h" eyebrow="Request a session" title={`${fmt(slot.day)}, ${hm(slot.start_time)}`} onClose={onClose} />
      <p className="muted" style={{ margin: 0 }}>{slot.duration} min with {first(d.coach.name)}. They confirm every request.</p>
      <div className="field"><span className="lbl">Who's playing?</span><Pick options={[['solo', 'Just me'], ['others', 'Me and others']]} value={kind} onChange={(v) => setKind(v)} /></div>
      {kind === 'others' && <><PartyPicker value={party} onChange={setParty} /><OpenPick value={openTo} onChange={setOpenTo} n={n} /></>}
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" onClick={confirm}>Send request</button></div></div>
    </Sheet>
  );
}

export function InvitesPanel() {
  const { d, nowKey, run } = useApp();
  const me = d.me!.id;
  const inv = [
    ...d.slots.filter((s) => s.status === 'booked' && slotKey(s) > nowKey && slotParty(d, s.id).some((p) => p.player_id === me && p.status === 'pending')).map((o) => ({ k: 'slot' as const, o: o as Slot | Request, host: (o as Slot).booked_by! })),
    ...d.requests.filter((r) => r.status === 'open' && reqParty(d, r.id).some((p) => p.player_id === me && p.status === 'pending')).map((o) => ({ k: 'request' as const, o: o as Slot | Request, host: (o as Request).player_id })),
  ].sort((a, b) => slotKey(a.o).localeCompare(slotKey(b.o)));
  if (!inv.length) return null;
  const respond = (k: 'slot' | 'request', id: string, join: boolean, when: string) =>
    run(() => supabase.rpc('respond_invite', { p_kind: k, p_id: id, p_join: join }), join ? `You're in. ${when}` : 'Invitation declined');
  return (
    <div className="panel"><h3>Invitations <span className="pill open">{inv.length}</span></h3>
      {inv.map(({ k, o, host }) => {
        const when = `${fmt(o.day)}, ${hm(o.start_time)}`;
        return (
          <div className="req" key={k + o.id}><Avatar name={nameOf(d, host)} path={photoOf(d, host)} />
            <div className="body"><b>{first(nameOf(d, host))}</b> invited you to play
              <div className="muted" style={{ fontSize: 13 }}>{when} · {k === 'slot' ? 'booked with the coach' : 'waiting for the coach to confirm'}</div>
              <div className="acts"><button className="btn sm primary" onClick={() => respond(k, o.id, true, when)}>Join</button><button className="btn sm" onClick={() => respond(k, o.id, false, when)}>Decline</button></div>
            </div>
          </div>
        );
      })}
    </div>
  );
}

export function BookPage() {
  const { d, today, nowKey, run } = useApp();
  const me = d.me!.id, c = d.coach;
  const [booking, setBooking] = useState<Slot | null>(null);
  const [courts, setCourts] = useState(false);
  const og = openGroupRequests(d, me, nowKey);
  // offered times at my provider only (a court I cannot see belongs to another provider)
  const open = d.slots.filter((s) => s.status === 'open' && slotKey(s) > nowKey && (!s.court_id || d.courts.some((c) => c.id === s.court_id))).sort((a, b) => slotKey(a).localeCompare(slotKey(b)));
  const multi = d.places.length > 1;   // the coach works at several places: say where each session is
  const placeTag = (courtId: string | null) => (multi && placeOfCourt(d, courtId) ? ` · ${placeOfCourt(d, courtId)!.name}` : '');
  const days = [...new Set(open.map((s) => s.day))];
  const mine = upcomingFor(d, me, nowKey);
  const myReqs = d.requests.filter((r) => r.day >= today && r.status !== 'cancelled' && (r.player_id === me || reqParty(d, r.id).some((p) => p.player_id === me && p.status === 'joined'))).sort((a, b) => slotKey(a).localeCompare(slotKey(b)));
  const [mon] = weekOf(addDays(today, 1)), used = weekUsed(d, me, mon);
  const limits = [c.max_day ? `${c.max_day} a day` : '', c.max_week ? `${c.max_week} a week` : ''].filter(Boolean).join(' and ');
  return (
    <div className="stack-v">
      <div><h2 className="h2">Book a session</h2><p className="muted sub">Pick a time and send a request. {first(c.name)} confirms it. Offered times show up here before the WhatsApp group.</p></div>
      {limits && <p className="infoline">You can book up to {limits}.{c.max_week ? ` Week of ${short(mon)}: ${used} of ${c.max_week} used.` : ''}</p>}
      <div className="pgrid" style={{ marginTop: 0 }}>
        <div className="col">
          <div className="panel"><h3>Offered times</h3>
            {open.length ? days.map((day) => (
              <div className="bday" key={day}><span className="eyebrow">{fmt(day)}</span>
                {open.filter((s) => s.day === day).map((s) => (
                  <div className="brow" key={s.id}>
                    <span><span className="num">{hm(s.start_time)}</span> <span className="muted">· {s.duration} min{placeTag(s.court_id)}</span>{inPriority(d, s) && <> <span className="due" title={'Until ' + fmtDT(releaseOf(d, s)!.priority_until)}>Players first</span></>}</span>
                    {myRequestFor(d, s.id, me) ? <span className="pill planned">Requested</span> : limitHit(d, me, s.day) ? <span className="muted" style={{ fontSize: 12.5 }}>Limit reached</span> : <button className="btn sm primary" onClick={() => setBooking(s)}>Request</button>}
                  </div>
                ))}
              </div>
            )) : <p className="empty">No offered times right now. New ones appear here before anyone else sees them.</p>}
          </div>
          {og.length > 0 && <div className="panel"><h3>Open group sessions</h3>
            <p className="muted" style={{ margin: '0 0 8px', fontSize: 13 }}>Other players looking for someone to join. {first(c.name)} confirms the session.</p>
            {og.map((r) => { const t = seatsTaken(d, r); return (
              <div className="brow" key={r.id} style={{ padding: '6px 0' }}>
                <span><b>{fmt(r.day)}</b> <span className="num">{hm(r.start_time)}</span> <span className="muted">· {first(nameOf(d, r.player_id))} · {t} of {r.seats}</span></span>
                {limitHit(d, me, r.day) ? <span className="muted" style={{ fontSize: 12.5 }}>Limit reached</span>
                  : <button className="btn sm primary" onClick={() => run(() => supabase.rpc('join_group_request', { p_id: r.id }), `You're in. ${first(c.name)} still has to confirm.`)}>Join</button>}
              </div>); })}
          </div>}
          <div className="panel"><h3>Request another time <button className="btn sm" onClick={() => setCourts(true)}>Courts</button></h3><RequestForm /></div>
        </div>
        <div className="col">
          <InvitesPanel />
          <div className="panel"><h3>Your upcoming sessions</h3>
            {mine.length ? mine.map((s) => {
              const pt = s.kind === 'private' ? partyText(d, slotParty(d, s.id), s.guests, me, s.booked_by) : '';
              return (
                <div className="uprow" key={s.id}><b>{fmt(s.day)}</b> <span className="num">{hm(s.start_time)}</span>
                  <div className="muted" style={{ fontSize: 13 }}>{s.kind === 'group' ? groupName(d, s.group_id) || 'Group session' : s.booked_by !== me ? `${first(nameOf(d, s.booked_by))}'s session` : pt ? 'Your session' : 'Private session'} · {s.duration} min{courtName(d, s.court_id) ? ` · ${courtName(d, s.court_id)}` : ''}{placeTag(s.court_id)}</div>
                  {pt && <div className="party">{pt}</div>}
                </div>
              );
            }) : <p className="empty">Nothing booked yet.</p>}
          </div>
          <div className="panel"><h3>Your requests</h3>{myReqs.length ? myReqs.map((r) => <RequestRow key={r.id} r={r} />) : <p className="empty">No requests yet.</p>}</div>
        </div>
      </div>
      {booking && <RequestSheet slot={booking} onClose={() => setBooking(null)} />}
      {courts && <CourtsSheet onClose={() => setCourts(false)} />}
    </div>
  );
}

function RequestRow({ r }: { r: Request }) {
  const { d, run } = useApp();
  const me = d.me!.id, o = offState(d, r.day), pt = partyText(d, reqParty(d, r.id), r.guests, me, r.player_id);
  let pill: JSX.Element, txt = '';
  if (r.status === 'accepted') pill = <span className="pill planned">Confirmed</span>;
  else if (r.status === 'cancelled') pill = <span className="pill dec">Cancelled</span>;
  else if (r.status === 'declined') { pill = <span className="pill dec">Declined</span>; txt = r.decline_reason === 'filled' ? 'That time went to someone else' : "Your coach can't do that time"; }
  else if (!r.slot_id && !isWork(d, r.day) && !o.ready) { pill = <span className="pill open">{o.n} of {o.min}</span>; txt = `Coach isn't working that day yet · needs ${o.min - o.n} more request${o.min - o.n === 1 ? '' : 's'} by ${short(o.lapse)}`; }
  else { pill = <span className="pill planned">With coach</span>; txt = 'Waiting for your coach to confirm'; }
  const seats = r.kind === 'group' ? ` · ${seatsTaken(d, r)} of ${r.seats}` : '';
  const cancel = () => run(() => supabase.rpc('cancel_request', { p_id: r.id }), 'Request cancelled');
  const leave = () => run(() => supabase.rpc('leave_request', { p_id: r.id }), 'You left that session request');
  return (
    <div className="req"><div className="body">
      <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8, flexWrap: 'wrap' }}><span><b>{fmt(r.day)}</b> <span className="num">{hm(r.start_time)}</span> <span className="muted">· {r.duration} min · {r.kind === 'group' ? 'Group' : 'Private'}{seats}</span></span>{pill}</div>
      {pt && <div className="party">{pt}</div>}
      {txt && <div className="muted" style={{ fontSize: 13, marginTop: 2 }}>{txt}</div>}
      {r.status === 'open' && <div className="acts">{r.player_id === me ? <button className="btn sm" onClick={cancel}>Cancel request</button> : <button className="btn sm" onClick={leave}>Leave</button>}</div>}
    </div></div>
  );
}

function RequestForm() {
  const { d, today, run } = useApp();
  const me = d.me!.id, multi = d.places.length > 1;
  const [day, setDay] = useState<string | null>(null);
  const [placeId, setPlaceId] = useState(d.places[0]?.id || '');
  const courtsHere = courtsAt(d, placeId || null);
  const placeHere = d.places.find((p) => p.id === placeId) || null;
  const [mins, setMins] = useState<'60' | '90' | '120'>('90');
  const len = Number(mins);
  const times = timesFor(placeHere, len);   // inside the place's opening hours
  const [time, setTime] = useState(times.includes('18:00') ? '18:00' : times[Math.max(0, times.length - 3)] || '18:00');
  const [courtId, setCourtId] = useState('');   // '' = any free court at the place, the coach picks
  const fit = (pid: string, l: number) => { const tt = timesFor(d.places.find((p) => p.id === pid) || null, l); if (!tt.includes(time)) setTime(tt[tt.length - 1] || time); };
  const pickPlace = (id: string) => { setPlaceId(id); setCourtId(''); fit(id, len); };
  const pickMins = (m: '60' | '90' | '120') => { setMins(m); fit(placeId, Number(m)); };
  const free = (t: string) => !day || (courtId ? courtFree(d, courtId, day, t, len) : anyCourtFree(d, day, t, len, placeId || null));
  const [kind, setKind] = useState<'private' | 'group'>('private');
  const [party, setParty] = useState<Party>({ party: [], guests: [] });
  const [openTo, setOpenTo] = useState(false);
  const n = party.party.length + party.guests.length;
  const days = [...Array(14)].map((_, k) => addDays(today, k + 1));
  const hit = day ? limitHit(d, me, day) : null;
  let info: JSX.Element | null = null;
  if (day) {
    const dn = WDL[D(day).getDay()];
    if (hit) info = <p className="infoline off">{hit}</p>;
    else if (isWork(d, day)) info = <p className="infoline">{first(d.coach.name)} is working on {dn}. They confirm the request.</p>;
    else if (offState(d, day).lapse < today) info = <p className="infoline off">It's too late to open {dn}: {first(d.coach.name)} needs the requests {d.coach.cutoff_days} day{d.coach.cutoff_days === 1 ? '' : 's'} ahead. Pick another day.</p>;
    else {
      const o = offState(d, day), after = o.n + 1;
      info = <p className="infoline off">{first(d.coach.name)} isn't working on {dn} yet. They open a day once {o.min} sessions are requested for it. {after >= o.min ? `Yours would make ${after}, enough for them to confirm.` : `With yours it would be ${after} of ${o.min}.`} If it isn't full by {fmt(o.lapse)}, the request lapses.</p>;
    }
  }
  const send = async () => {
    if (!day) return;
    const o = offState(d, day), dn = WDL[D(day).getDay()];
    // other players' requests may not be on this device yet, so don't promise a count
    const msg = isWork(d, day) ? 'Request sent to your coach' : o.n + 1 >= o.min ? `Request sent. ${dn} now has enough requests.` : `Request sent. ${first(d.coach.name)} opens ${dn} once ${o.min} are requested.`;
    const ok = await run(() => supabase.rpc('request_session', { p_coach: d.coach.id, p_day: day, p_time: time, p_kind: kind, p_party: kind === 'group' ? party.party : [], p_guests: kind === 'group' ? party.guests : [], p_slot: null, p_seats: kind === 'group' ? seatsFor(party, openTo) : 1, p_court: courtId || null, p_place: placeId || null, p_minutes: len }), msg);
    if (ok) { setDay(null); setParty({ party: [], guests: [] }); setOpenTo(false); }
  };
  return (
    <div className="tp">
      <div className="field"><span className="lbl">Day</span>
        <div className="daychips">{days.map((x) => (
          <button key={x} type="button" aria-pressed={day === x} onClick={() => setDay(x)}><span>{WD[D(x).getDay()]}</span><b>{D(x).getDate()}</b>{!isWork(d, x) && <span className="o">off</span>}</button>
        ))}</div></div>
      {(multi || courtsHere.length > 1) && <div className="row2">
        {multi && <div className="field"><label htmlFor="r-place">Place</label><select id="r-place" value={placeId} onChange={(e) => pickPlace(e.target.value)}>{d.places.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}</select></div>}
        {courtsHere.length > 1 && <div className="field"><label htmlFor="r-court">Court</label><select id="r-court" value={courtId} onChange={(e) => setCourtId(e.target.value)}><option value="">Any free court</option>{courtsHere.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></div>}
      </div>}
      <div className="row2">
        <div className="field"><label htmlFor="r-time">Start time <span className="help">{courtId ? 'only times when that court is free' : 'only times with a free court'}</span></label><select id="r-time" value={time} onChange={(e) => setTime(e.target.value)}>{times.map((t) => { const ok = free(t); return <option key={t} disabled={!ok}>{t}{ok ? '' : courtId ? ' · court taken' : ' · courts taken'}</option>; })}</select></div>
        <div className="field"><span className="lbl">How long</span><Pick options={[['60', '60 min'], ['90', '90 min'], ['120', '120 min']]} value={mins} onChange={pickMins} /></div>
      </div>
      <div className="field"><span className="lbl">Type</span><Pick options={[['private', 'Private'], ['group', 'Group']]} value={kind} onChange={(v) => { setKind(v); if (v === 'private') setParty({ party: [], guests: [] }); }} /></div>
      {kind === 'group' && <><PartyPicker value={party} onChange={setParty} /><OpenPick value={openTo} onChange={setOpenTo} n={n} /></>}
      {info}
      <div style={{ display: 'flex', justifyContent: 'flex-end' }}><button className="btn primary" disabled={!day || !!hit || (!isWork(d, day) && offState(d, day).lapse < today) || !free(time)} onClick={send}>Send request</button></div>
    </div>
  );
}
