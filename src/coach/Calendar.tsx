import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';
import type { Move, Place, Request, Release, Slot } from '../lib/types';
import { addDays, D, first, fmt, fmtDT, hm, short, timesFor, toMin, WD, WDL } from '../lib/util';
import { anyCourtFree, courtFree, courtName, courtsAt, groupName, inRequest, isWork, nameOf, offState, peopleText, photoOf, placeOfCourt, reqsOn, requestsOnSlot, seatsTaken, slotKey, slotLabel, slotsOn } from '../lib/derive';
import { CourtsSheet } from '../ui/CourtsSheet';
import { Avatar, PickTitle, Sheet, SheetHead } from '../ui/kit';

const baseMonday = (today: string) => { const wd = D(today).getDay(); return addDays(today, wd === 0 ? 1 : 1 - wd); };

// Places the coach works at (active providers only); more than one means sessions carry a place tag.
const myPlaces = (d: { places: Place[]; links: { status: string; provider_id: string }[] }): Place[] =>
  d.places.filter((p) => d.links.some((l) => l.status === 'active' && l.provider_id === p.provider_id));

export function CoachCalendar() {
  const { d, today, nowKey, run, place, setPlace } = useApp();
  const active = d.links.filter((l) => l.status === 'active').map((l) => l.provider_id);
  const providers = d.providers.filter((p) => active.includes(p.id));
  const providerId = place ? place.provider_id : providers[0]?.id || null;
  const pickProvider = (pid: string) => { const firstPlace = d.places.find((p) => p.provider_id === pid); if (firstPlace) setPlace(firstPlace.id); };
  const plural = (n: number, w: string) => `${n} ${w}${n === 1 ? '' : 's'}`;
  const [off, setOff] = useState(0);
  const [adding, setAdding] = useState<string | null>(null);
  const [relOpen, setRelOpen] = useState(false);
  const [courts, setCourts] = useState(false);
  const [wa, setWa] = useState<Release | null>(null);
  const start = addDays(baseMonday(today), 7 * off), days = [...Array(7)].map((_, k) => addDays(start, k));
  const drafts = d.slots.filter((s) => s.status === 'draft');
  // a release needs attention only while some of its slots are still offered and still ahead
  const live = d.releases.filter((r) => !r.posted && d.slots.some((s) => s.release_id === r.id && s.status === 'open' && slotKey(s) > nowKey));

  const toggleDay = (day: string) => isWork(d, day)
    ? run(() => supabase.from('work_days').delete().eq('coach_id', d.coach.id).eq('day', day), `${WDL[D(day).getDay()]} ${short(day)} removed${slotsOn(d, day).length ? '. Its slots are still there' : ''}`)
    : run(() => supabase.from('work_days').insert({ coach_id: d.coach.id, day }), `${WDL[D(day).getDay()]} ${short(day)} added as a work day`);

  return (
    <div className="stack-v">
      <div className="cal-head">
        <div>
          {providers.length > 1 && <PickTitle as="eyebrow" label="Provider" value={providerId} onChange={pickProvider}
            options={providers.map((p) => ({ id: p.id, name: p.name, detail: plural(d.places.filter((x) => x.provider_id === p.id).length, 'place') }))} />}
          <h2 className="h2">Calendar</h2>
          <p className="muted sub">Every week is different: tap a day's label to add it as a work day or remove it. Adding a slot also marks the day.</p>
        </div>
        <div className="tools" style={{ alignItems: 'center' }}>
          <div className="weeknav">
            <button className="icon-btn" aria-label="Previous week" disabled={off <= 0} onClick={() => { setOff(off - 1); setAdding(null); }}>‹</button>
            <span className="rng">{short(days[0])} – {short(days[6])}</span>
            <button className="icon-btn" aria-label="Next week" onClick={() => { setOff(off + 1); setAdding(null); }}>›</button>
          </div>
          <button className="btn" onClick={() => setCourts(true)}>Courts</button>
          <button className={'btn' + (drafts.length ? ' primary' : '')} disabled={!drafts.length} onClick={() => setRelOpen(true)}>Release new slots{drafts.length ? ` (${drafts.length})` : ''}</button>
        </div>
      </div>
      {d.moves.map((m) => <MoveBanner key={m.id} m={m} />)}
      {live.map((r) => <ReleaseBanner key={r.id} r={r} onPost={() => setWa(r)} />)}
      <div className="legend">
        <span><i style={{ borderStyle: 'dashed' }} />Draft</span><span><i />Offered</span>
        <span><i style={{ background: 'var(--raise)', borderColor: 'var(--raise)' }} />Booked</span>
        <span><i style={{ borderLeft: '3px solid var(--fg)' }} />Group</span>
        <span><i style={{ background: 'repeating-linear-gradient(135deg,var(--surface) 0 3px,var(--bg) 3px 6px)' }} />Off day</span>
      </div>
      <div className="week">{days.map((day) => <DayCol key={day} day={day} adding={adding === day} setAdding={setAdding} toggle={() => toggleDay(day)} />)}</div>
      {courts && <CourtsSheet onClose={() => setCourts(false)} />}
      {relOpen && <ReleaseSheet onClose={() => setRelOpen(false)} />}
      {wa && <WhatsAppSheet r={wa} onClose={() => setWa(null)} />}
    </div>
  );
}

// Another provider added this coach. Nothing changes until they accept.
export function ProviderInviteBanner({ providerId }: { providerId: string }) {
  const { d, run } = useApp();
  const name = d.providers.find((p) => p.id === providerId)?.name || 'A padel provider';
  const [busy, setBusy] = useState(false);
  const answer = async (ok: boolean) => { if (busy) return; setBusy(true); await run(() => supabase.rpc(ok ? 'accept_provider' : 'decline_provider', { p_provider: providerId }), ok ? `You now coach at ${name}.` : 'Declined'); setBusy(false); };
  return (
    <div className="banner"><span className="pulse" aria-hidden="true" />
      <div className="b-body"><b>{name} added you as a coach</b><div className="muted" style={{ fontSize: 13.5 }}>Accept to see their places and courts and plan sessions there.</div></div>
      <button className="btn" disabled={busy} onClick={() => answer(false)}>Decline</button>
      <button className="btn primary" disabled={busy} onClick={() => answer(true)}>Accept</button>
    </div>
  );
}

function DayCol({ day, adding, setAdding, toggle }: { day: string; adding: boolean; setAdding: (d: string | null) => void; toggle: () => void }) {
  const { d, today, run } = useApp();
  const multi = myPlaces(d).length > 1;
  const work = isWork(d, day), past = day < today, ss = slotsOn(d, day), rs = reqsOn(d, day).filter((r) => !r.slot_id), o = offState(d, day);
  const [sheet, setSheet] = useState<Slot | null>(null);
  const [assign, setAssign] = useState<Request | null>(null);
  const [court, setCourt] = useState<string[] | null>(null);  // request ids waiting for a court
  const accept = (ids: string[]) => setCourt(ids);
  const confirmOn = (ids: string[], cid: string) => run(() => supabase.rpc('accept_requests', { p_ids: ids, p_court: cid }), ids.length > 1 ? `${ids.length} sessions confirmed` : 'Confirmed');
  const decline = (r: Request) => run(() => supabase.rpc('decline_request', { p_id: r.id }), 'Request declined');
  const reqRow = (r: Request, can: boolean) => {
    const t = seatsTaken(d, r), grp = r.kind === 'group';
    return (
      <div className="rqb" key={r.id}>
        <div className="rq">
          <span className="trunc"><span className="num">{hm(r.start_time)}</span> {first(nameOf(d, r.player_id))} <span className="muted">· {r.duration} min</span>{grp ? ` · Group of ${r.seats}` : ''}{r.court_id ? <span className="muted"> · {courtName(d, r.court_id)}</span> : null}</span>
          <span className="acts">{can && <button className="mini ok" aria-label={'Accept ' + nameOf(d, r.player_id)} onClick={() => accept([r.id])}>✓</button>}
            {grp && t < r.seats && <button className="mini" aria-label={'Add a player to ' + nameOf(d, r.player_id) + "'s session"} onClick={() => setAssign(r)}>+</button>}
            <button className="mini" aria-label={'Decline ' + nameOf(d, r.player_id)} onClick={() => decline(r)}>×</button></span>
        </div>
        {grp && <div className="muted">{peopleText(d, r)}</div>}
      </div>
    );
  };
  return (
    <section className={'day' + (work ? '' : ' off') + (past ? ' past' : '') + (day === today ? ' today' : '')}>
      <div className="dh"><b>{WD[D(day).getDay()]} {D(day).getDate()}</b>
        {!past && <button className={'dtog' + (work ? ' on' : '')} onClick={toggle} aria-label={work ? 'Work day. Tap to remove it' : 'Not a work day. Tap to add it'}>{work ? 'Work day ✓' : '+ Work day'}</button>}</div>
      <div className="db">
        {ss.length ? ss.map((s) => {
          const rq = s.status === 'open' ? requestsOnSlot(d, s.id).length : 0;
          return (
          <div key={s.id} className={'slot ' + s.status + (s.kind === 'group' ? ' group' : '') + (rq ? ' has-rq' : '')} onClick={rq ? () => setSheet(s) : undefined} role={rq ? 'button' : undefined} tabIndex={rq ? 0 : undefined}
            onKeyDown={rq ? (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); setSheet(s); } } : undefined} aria-label={rq ? `${hm(s.start_time)}: ${rq} request${rq === 1 ? '' : 's'}. Open` : undefined}>
            <span className="t">{hm(s.start_time)}</span><span className="l" title={slotLabel(d, s) + (courtName(d, s.court_id) ? ' · ' + courtName(d, s.court_id) : '')}>{slotLabel(d, s)}{s.court_id && <span className="ct">{courtName(d, s.court_id)?.replace('Court ', 'C')}</span>}{multi && <span className="pl">{placeOfCourt(d, s.court_id)?.name}</span>}</span>
            {rq > 0 && <span className="n">{rq}</span>}
            {!past && !rq && !(s.status === 'booked' && s.kind === 'private') && <button className="x" aria-label={`Remove ${hm(s.start_time)} slot`} onClick={() => { if (s.kind === 'group' && !window.confirm('Remove this group session? The players are told.')) return; run(() => supabase.from('slots').delete().eq('id', s.id), 'Slot removed'); }}>×</button>}
          </div>
        ); }) : <p className="empty" style={{ fontSize: 12.5, padding: 2 }}>{work ? 'No slots yet' : 'Not working'}</p>}
        {rs.length > 0 && !past && (work ? (
          <div className="dreq"><span className="eyebrow">Requests</span>{rs.map((r) => reqRow(r, true))}</div>
        ) : (
          <div className="dreq"><span className="eyebrow">Requests</span>
            {rs.map((r) => reqRow(r, o.ready))}
            {o.ready ? <button className="btn sm light" onClick={() => accept(rs.map((r) => r.id))}>Accept all {o.n}</button>
              : <span className="muted">Off day · {o.n} of {o.min} requested, lapses {short(o.lapse)}. Tap Work day to accept now.</span>}
          </div>
        ))}
      </div>
      {!past && (adding ? <AddSlot day={day} onDone={() => setAdding(null)} /> : <div className="dadd"><button className="linkbtn" onClick={() => setAdding(day)}>+ Add slot</button></div>)}
      {sheet && <SlotRequestsSheet slot={sheet} onClose={() => setSheet(null)} />}
      {assign && <AssignSheet r={assign} onClose={() => setAssign(null)} />}
      {court && <CourtSheet reqs={court.map((id) => d.requests.find((r) => r.id === id)).filter(Boolean) as Request[]} onPick={async (cid) => { if (await confirmOn(court, cid)) setCourt(null); }} onClose={() => setCourt(null)} />}
    </section>
  );
}

// Who asked for an offered slot. Confirming one gives them the slot and tells the others.
function SlotRequestsSheet({ slot, onClose }: { slot: Slot; onClose: () => void }) {
  const { d, run } = useApp();
  const rq = requestsOnSlot(d, slot.id);
  const [assign, setAssign] = useState<Request | null>(null);
  const accept = async (r: Request) => { if (await run(() => supabase.rpc('accept_requests', { p_ids: [r.id] }), `Confirmed for ${first(nameOf(d, r.player_id))}. The others were told.`)) onClose(); };
  const decline = (r: Request) => run(() => supabase.rpc('decline_request', { p_id: r.id }), 'Request declined');
  return (
    <Sheet onClose={onClose} labelledBy="sr-h">
      <SheetHead id="sr-h" eyebrow="Requests" title={`${fmt(slot.day)}, ${hm(slot.start_time)}`} onClose={onClose} />
      {rq.length === 0 && <p className="empty">No requests yet.</p>}
      {rq.map((r) => { const t = seatsTaken(d, r); return (
        <div className="req" key={r.id}><Avatar name={nameOf(d, r.player_id)} path={photoOf(d, r.player_id)} />
          <div className="body"><b>{nameOf(d, r.player_id)}</b> <span className="muted">· {r.kind === 'group' ? `Group of ${r.seats}` : 'Private'}</span>
            {r.kind === 'group' && <div className="party">{peopleText(d, r)}</div>}
            <div className="acts"><button className="btn sm primary" onClick={() => accept(r)}>Confirm</button>
              {r.kind === 'group' && t < r.seats && <button className="btn sm" onClick={() => setAssign(r)}>Add player</button>}
              <button className="btn sm" onClick={() => decline(r)}>Decline</button></div>
          </div></div>); })}
      {assign && <AssignSheet r={assign} onClose={() => setAssign(null)} />}
    </Sheet>
  );
}

// Which court a confirmed off-calendar session goes on.
function CourtSheet({ reqs, onPick, onClose }: { reqs: Request[]; onPick: (cid: string) => Promise<void>; onClose: () => void }) {
  const { d, place, setPlace } = useApp();
  const n = reqs.length, first0 = reqs[0];
  // only places of the player's provider; the place and court the player asked for come first
  const prov = first0 ? d.players.find((p) => p.id === first0.player_id)?.provider_id : null;
  const places = myPlaces(d).filter((p) => !prov || p.provider_id === prov);
  const asked = first0?.court_id ? d.courts.find((c) => c.id === first0.court_id) : null;
  const askedPlace = first0?.place_id || asked?.place_id || null;
  const [pl, setPl] = useState(askedPlace && places.some((p) => p.id === askedPlace) ? askedPlace : place && places.some((p) => p.id === place.id) ? place.id : places[0]?.id || '');
  const courts = courtsAt(d, pl || null);
  const [busy, setBusy] = useState(false);
  const pick = async (cid: string) => { if (busy) return; setBusy(true); if (pl) setPlace(pl); await onPick(cid); setBusy(false); };
  return (
    <Sheet onClose={onClose} labelledBy="ct-h">
      <SheetHead id="ct-h" eyebrow={n > 1 ? `${n} sessions` : 'Confirm'} title={places.length > 1 ? 'Where?' : 'Which court?'} onClose={onClose} />
      {first0 && (asked || first0.place_id) && <p className="muted" style={{ margin: 0, fontSize: 13 }}>{first(nameOf(d, first0.player_id))} asked for {asked ? `${asked.name} at ${d.places.find((p) => p.id === asked.place_id)?.name || ''}` : d.places.find((p) => p.id === first0.place_id)?.name || 'a place'}.</p>}
      {places.length > 1 && <PlacePick places={places} value={pl} onChange={setPl} />}
      <div className="pick">{courts.map((c) => { const free = first0 ? courtFree(d, c.id, first0.day, first0.start_time, first0.duration) : true; return <button key={c.id} type="button" disabled={busy} aria-pressed={asked ? c.id === asked.id : c.id === d.coach.last_court_id} onClick={() => pick(c.id)}>{c.name}{free ? '' : ' · taken'}</button>; })}</div>
      {!courts.length && <p className="empty">No courts set up yet.</p>}
    </Sheet>
  );
}

// Place buttons, grouped by provider name when the coach works for more than one.
function PlacePick({ places, value, onChange }: { places: Place[]; value: string; onChange: (id: string) => void }) {
  const { d } = useApp();
  const provs = [...new Set(places.map((p) => p.provider_id))];
  const name = (pid: string) => d.providers.find((p) => p.id === pid)?.name || '';
  return (
    <div className="field"><span className="lbl">Place</span>
      <div className="pick">{places.map((p) => <button key={p.id} type="button" aria-pressed={p.id === value} onClick={() => onChange(p.id)}>{provs.length > 1 ? `${name(p.provider_id)} · ${p.name}` : p.name}</button>)}</div>
    </div>
  );
}

// Coach fills a free seat on a group request from the player list.
function AssignSheet({ r, onClose }: { r: Request; onClose: () => void }) {
  const { d, run } = useApp();
  const ps = d.players.filter((p) => !inRequest(d, r, p.id)).sort((a, b) => a.name.localeCompare(b.name));
  const add = async (pid: string, name: string) => { if (await run(() => supabase.rpc('assign_to_request', { p_id: r.id, p_player: pid }), `${first(name)} added`)) onClose(); };
  return (
    <Sheet onClose={onClose} labelledBy="as-h">
      <SheetHead id="as-h" eyebrow={`${fmt(r.day)}, ${hm(r.start_time)} · ${seatsTaken(d, r)} of ${r.seats}`} title="Add a player" onClose={onClose} />
      <div className="pick">{ps.map((p) => <button key={p.id} type="button" onClick={() => add(p.id, p.name)}><Avatar name={p.name} path={p.photo_path} />{p.name}</button>)}</div>
      {!ps.length && <p className="empty">Everyone is already in.</p>}
    </Sheet>
  );
}

function AddSlot({ day, onDone }: { day: string; onDone: () => void }) {
  const { d, run, place: lastPlace, setPlace } = useApp();
  // starts that would overlap one of my sessions that day (any place)
  const mine = slotsOn(d, day);
  const overlaps = (t: string, l: number) => mine.some((s) => toMin(hm(s.start_time)) < toMin(t) + l && toMin(t) < toMin(hm(s.start_time)) + s.duration);
  const places = myPlaces(d);
  const [pl, setPl] = useState(lastPlace && places.some((p) => p.id === lastPlace.id) ? lastPlace.id : places[0]?.id || '');
  const place = places.find((p) => p.id === pl) || null;
  const courts = courtsAt(d, pl || null);
  const [len, setLen] = useState(String(d.coach.slot_len));
  const times = timesFor(place, Number(len));
  const firstFree = (cs: typeof courts, t: string, l: number) => { const last = d.coach.last_court_id && cs.some((c) => c.id === d.coach.last_court_id) ? d.coach.last_court_id : null; const free = (id: string) => courtFree(d, id, day, t, l); return (last && free(last) ? last : cs.find((c) => free(c.id))?.id) || last || cs[0]?.id || ''; };
  const [time, setTime] = useState(times.find((t) => t >= '17:00' && !overlaps(t, d.coach.slot_len)) || times[0] || '17:00');
  const [kind, setKind] = useState('private');
  const [court, setCourt] = useState(() => firstFree(courts, time, d.coach.slot_len));
  const pickLen = (v: string) => { setLen(v); const tt = timesFor(place, Number(v)); if (!tt.includes(time)) setTime(tt[tt.length - 1] || time); };
  const pickPlace = (id: string) => { setPl(id); const cs = courtsAt(d, id); const tt = timesFor(places.find((p) => p.id === id) || null, Number(len)); const t = tt.includes(time) ? time : tt[0] || time; setTime(t); setCourt(firstFree(cs, t, Number(len))); };
  async function save() {
    const priv = kind === 'private';
    if (pl) setPlace(pl);   // remembered as the default for the next slot
    const ok = await run(async () => {
      const a = await supabase.from('slots').insert({ coach_id: d.coach.id, day, start_time: time, duration: Number(len), kind: priv ? 'private' : 'group', group_id: priv ? null : kind, status: priv ? 'draft' : 'booked', court_id: court || null });
      if (a.error) return a;
      return supabase.from('work_days').upsert({ coach_id: d.coach.id, day }, { onConflict: 'coach_id,day', ignoreDuplicates: true });
    }, priv ? "Draft slot added. Release it when you're ready." : 'Group session added');
    if (ok) onDone();
  }
  return (
    <div className="dadd">
      {places.length > 1 && <select aria-label="Place" value={pl} onChange={(e) => pickPlace(e.target.value)}>{places.map((p) => <option key={p.id} value={p.id}>{d.providers.length > 1 ? `${d.providers.find((x) => x.id === p.provider_id)?.name} · ` : ''}{p.name}</option>)}</select>}
      <select aria-label="Start time" value={time} onChange={(e) => setTime(e.target.value)}>{times.map((t) => { const free = !court || courtFree(d, court, day, t, Number(len)); const ov = overlaps(t, Number(len)); return <option key={t} disabled={ov || !free}>{t}{ov ? ' · you have a session' : free ? '' : ' · taken'}</option>; })}</select>
      <select aria-label="Length" value={len} onChange={(e) => pickLen(e.target.value)}>{['60', '90', '120'].map((v) => <option key={v} value={v}>{v} min</option>)}</select>
      <select aria-label="Court" value={court} onChange={(e) => setCourt(e.target.value)}>{courts.map((c) => { const free = courtFree(d, c.id, day, time, Number(len)); return <option key={c.id} value={c.id}>{c.name}{free ? '' : ' · taken'}</option>; })}</select>
      {!anyCourtFree(d, day, time, Number(len), pl || null) && <span className="muted" style={{ fontSize: 12 }}>Every court is taken at {time}.</span>}
      <select aria-label="Session type" value={kind} onChange={(e) => setKind(e.target.value)}>
        <option value="private">Private · players can request it</option>
        {d.groups.map((g) => <option key={g.id} value={g.id}>Group · {g.name}</option>)}
      </select>
      <div style={{ display: 'flex', gap: 6 }}><button className="btn sm primary" onClick={save}>Add</button><button className="btn sm" onClick={onDone}>Cancel</button></div>
    </div>
  );
}

// The desk wants to move one of my sessions. Accepting moves it and tells the players.
function MoveBanner({ m }: { m: Move }) {
  const { d, run } = useApp();
  const s = d.slots.find((x) => x.id === m.slot_id);
  const [busy, setBusy] = useState(false);
  const who = !s ? 'a session' : s.kind === 'group' ? groupName(d, s.group_id) || 'the group session' : s.booked_by ? `the session with ${first(nameOf(d, s.booked_by))}` : 'the offered slot';
  const answer = async (ok: boolean) => { if (busy) return; setBusy(true); await run(() => supabase.rpc('answer_move', { p_id: m.id, p_accept: ok }), ok ? 'Moved. The players were told.' : 'Declined'); setBusy(false); };
  return (
    <div className="banner"><span className="pulse" aria-hidden="true" />
      <div className="b-body"><b>The desk asks to move {who}{s ? ` from ${fmt(s.day)}, ${hm(s.start_time)}` : ''} to {fmt(m.to_day)}, {hm(m.to_time)}{courtName(d, m.to_court_id) ? `, ${courtName(d, m.to_court_id)}` : ''}</b>
        <div className="muted" style={{ fontSize: 13.5 }}>{m.note ? m.note + ' · ' : ''}If you accept, everyone in the session gets a notice.</div></div>
      <button className="btn" disabled={busy} onClick={() => answer(false)}>Decline</button>
      <button className="btn primary" disabled={busy} onClick={() => answer(true)}>Accept</button>
    </div>
  );
}

function ReleaseBanner({ r, onPost }: { r: Release; onPost: () => void }) {
  const { d, run } = useApp();
  const ss = d.slots.filter((s) => s.release_id === r.id), open = ss.filter((s) => s.status === 'open').length;
  const dismiss = () => run(() => supabase.from('releases').update({ posted: true }).eq('id', r.id), 'Dismissed');
  const live = Date.now() < new Date(r.priority_until).getTime();
  return (
    <div className="banner"><span className="pulse" aria-hidden="true" />
      <div className="b-body"><b>{live ? `Players first until ${fmtDT(r.priority_until)}` : 'Players-first window is over'}</b>
        <div className="muted" style={{ fontSize: 13.5 }}>{ss.length} released slot{ss.length === 1 ? '' : 's'} · {ss.length - open} confirmed in the app · {open} still offered. {open === 0 ? 'All taken in the app, nothing to post.' : live ? "After that, post what's left to your WhatsApp group." : "Post what's left to your WhatsApp group."}</div></div>
      <button className="btn" onClick={dismiss}>Dismiss</button>
      {open > 0 && <button className={'btn' + (live ? '' : ' primary')} onClick={onPost}>{live ? 'Post to WhatsApp early' : 'Post to WhatsApp'}</button>}
    </div>
  );
}

function ReleaseSheet({ onClose }: { onClose: () => void }) {
  const { d, run } = useApp();
  const dr = d.slots.filter((s) => s.status === 'draft').sort((a, b) => (a.day + a.start_time).localeCompare(b.day + b.start_time));
  const h = d.coach.priority_hours, until = new Date(Date.now() + h * 36e5).toISOString();
  return (
    <Sheet onClose={onClose} labelledBy="rel-h">
      <SheetHead id="rel-h" title="Release new slots" onClose={onClose} />
      <div className="panel"><h3>{dr.length} slot{dr.length === 1 ? '' : 's'}</h3>
        {dr.map((s) => <div className="brow" key={s.id} style={{ padding: '6px 0' }}><span>{fmt(s.day)}</span><span className="num">{hm(s.start_time)} · {s.duration} min</span></div>)}</div>
      <p className="infoline"><b>1.</b> Players in the app can request these first, for {h} hours (until {fmtDT(until)}). You confirm each one.<br /><b>2.</b> Then you post whatever's left to your WhatsApp group. The app prepares the message.</p>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button>
        <button className="btn primary" onClick={async () => { if (await run(() => supabase.rpc('release_slots', { p_coach: d.coach.id }), `${dr.length} slots released to app players`)) onClose(); }}>Release to app players</button></div></div>
    </Sheet>
  );
}

function WhatsAppSheet({ r, onClose }: { r: Release; onClose: () => void }) {
  const { d, run, toast } = useApp();
  const open = d.slots.filter((s) => s.release_id === r.id && s.status === 'open').sort((a, b) => (a.day + a.start_time).localeCompare(b.day + b.start_time));
  const [text, setText] = useState(d.coach.wa_template.replace('{slots}', open.map((s) => `• ${fmt(s.day)} · ${hm(s.start_time)} (${s.duration} min)${myPlaces(d).length > 1 && placeOfCourt(d, s.court_id) ? ` · ${placeOfCourt(d, s.court_id)!.name}` : ''}`).join('\n') || '(every slot is already booked)'));
  const copy = () => navigator.clipboard?.writeText(text).then(() => toast('Copied. Paste it into your WhatsApp group.'), () => toast('Select the text and copy it'));
  return (
    <Sheet onClose={onClose} labelledBy="wa-h">
      <SheetHead id="wa-h" title="Post to WhatsApp" onClose={onClose} />
      <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>Only slots still open are listed. Copy the message and paste it into your group. WhatsApp doesn't let apps post into an existing group, so this last step stays one tap for you.</p>
      <div className="field"><label htmlFor="wa-text">Message</label><textarea id="wa-text" rows={8} value={text} onChange={(e) => setText(e.target.value)} /></div>
      <div className="sheet-foot"><button className="btn" onClick={copy}>Copy message</button>
        <div className="r"><button className="btn primary" onClick={async () => { if (await run(() => supabase.from('releases').update({ posted: true }).eq('id', r.id), 'Marked as posted')) onClose(); }}>Mark as posted</button></div></div>
    </Sheet>
  );
}
