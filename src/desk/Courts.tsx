import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useDesk } from '../lib/store';
import type { Move, Rental, Slot } from '../lib/types';
import { addDays, first, fmt, hm, hoursOf, timesFor } from '../lib/util';
import { courtsAt } from '../lib/derive';
import { Pick, PickTitle, Sheet, SheetHead, Switch } from '../ui/kit';

const RH = 28;   // 28px per half hour; the hours come from the place
const mins = (t: string) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5));

// One day, one column per court. Tap empty space to rent the court, a rental to edit it, a session to see who's in it.
export function CourtsPage() {
  const { d, today, place: chosen, setPlace } = useDesk();
  const place = chosen || d.places[0] || null;   // "all places" has no single timetable: show the first
  const [day, setDay] = useState(today);
  const [rent, setRent] = useState<{ r?: Rental; court: string; time: string } | null>(null);
  const [sess, setSess] = useState<Slot | null>(null);
  const [START, END] = hoursOf(place);
  const top = (t: string) => ((mins(t) - START * 60) / 30) * RH;
  const LAST = timesFor(place, 30).slice(-1)[0] || '22:00';
  const courts = courtsAt(d, place?.id || null), ids = courts.map((c) => c.id);
  const n = courts.length;
  const slots = d.slots.filter((s) => s.day === day && !!s.court_id && ids.includes(s.court_id));
  const rentals = d.rentals.filter((r) => r.day === day && ids.includes(r.court_id));
  const blocks = d.blocks.filter((b) => b.day === day && ids.includes(b.court_id));
  const mainPicker = d.admin.place_id === null && d.places.length > 1;   // DeskApp already shows the place picker
  const coach = (id: string) => first(d.coaches.find((c) => c.id === id)?.name || 'Coach');
  const pending = (s: Slot) => d.moves.some((m: Move) => m.slot_id === s.id && m.status === 'open');
  const people = (s: Slot) => [s.booked_by, ...d.slotParty.filter((p) => p.slot_id === s.id && p.status === 'joined').map((p) => p.player_id)]
    .map((pid) => { const p = d.players.find((x) => x.id === pid); return p ? first(p.own_name || p.name) : ''; }).filter(Boolean).concat(s.guests).join(', ');
  const tapCol = (court: string, e: React.MouseEvent<HTMLDivElement>) => {
    if (e.target !== e.currentTarget) return;
    const y = e.nativeEvent.offsetY, half = Math.max(0, Math.min((END - START) * 2 - 1, Math.floor(y / RH)));
    const m = START * 60 + half * 30, t = `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;
    setRent({ court, time: t > LAST ? LAST : t });
  };
  const hours = [...Array(END - START)].map((_, k) => String(START + k).padStart(2, '0') + ':00');
  return (
    <div className="stack-v">
      <div className="head-row"><div>
        {mainPicker ? <h2 className="h2">{place?.name || 'Courts'}</h2> : <PickTitle label="Place" value={place?.id || null} onChange={setPlace} options={d.places.map((p) => ({ id: p.id, name: p.name, detail: `${courtsAt(d, p.id).length} court${courtsAt(d, p.id).length === 1 ? '' : 's'} · open ${p.open_time.slice(0, 5)}–${p.close_time.slice(0, 5)}` }))} />}
        <p className="muted sub">{slots.length} session{slots.length === 1 ? '' : 's'} · {rentals.length} rental{rentals.length === 1 ? '' : 's'}{place ? ` · open ${place.open_time.slice(0, 5)}–${place.close_time.slice(0, 5)}` : ''}</p></div>
        <div className="daynav">
          <button className="btn sm" onClick={() => setDay(addDays(day, -1))} aria-label="Previous day">‹</button>
          <b>{fmt(day)}</b>
          <button className="btn sm" onClick={() => setDay(addDays(day, 1))} aria-label="Next day">›</button>
          {day !== today && <button className="btn sm" onClick={() => setDay(today)}>Today</button>}
        </div></div>
      {n === 0 ? <p className="empty">No courts set up yet.</p> : (
        <div className="cg-wrap"><div className="cg" style={{ '--n': n, '--rh': RH + 'px' } as React.CSSProperties}>
          <div className="hd" />{courts.map((c) => <div className="hd" key={c.id}>{c.name}</div>)}
          <div className="gut">{hours.map((h) => <span key={h} style={{ height: RH * 2 }}>{h}</span>)}</div>
          {courts.map((c) => (
            <div className="col" key={c.id} style={{ height: (END - START) * 2 * RH }} onClick={(e) => tapCol(c.id, e)} role="button" tabIndex={0} aria-label={`${c.name}: tap a time to rent it`}>
              {slots.filter((s) => s.court_id === c.id).map((s) => (
                <div key={s.id} className={'blk sess' + (s.status === 'open' ? ' open' : s.status === 'draft' ? ' draft' : '')} style={{ top: top(s.start_time), height: (s.duration / 30) * RH - 3 }} onClick={() => setSess(s)} onKeyDown={(e) => { if (e.key === 'Enter') setSess(s); }} role="button" tabIndex={0}>
                  <b>{hm(s.start_time)} · {coach(s.coach_id)}</b><small>{pending(s) ? 'Move pending · ' : ''}{s.status === 'draft' ? 'Draft, not released yet' : s.status === 'open' ? 'Offered, not booked yet' : s.kind === 'group' ? 'Group session' : people(s) || 'Session'}</small>
                </div>
              ))}
              {blocks.filter((b) => b.court_id === c.id).map((b, k) => (
                <div key={'t' + k} className="blk taken" style={{ top: top(b.start_time), height: (b.duration / 30) * RH - 3 }} title="Tournament match"><small>{hm(b.start_time)} · tournament</small></div>
              ))}
              {rentals.filter((r) => r.court_id === c.id).map((r) => (
                <div key={r.id} className="blk rent" style={{ top: top(r.start_time), height: (r.duration / 30) * RH - 3 }} onClick={() => setRent({ r, court: r.court_id, time: hm(r.start_time) })} onKeyDown={(e) => { if (e.key === 'Enter') setRent({ r, court: r.court_id, time: hm(r.start_time) }); }} role="button" tabIndex={0}>
                  <b>{hm(r.start_time)} · {r.name}</b><small>Rental{r.paid ? '' : ' · unpaid'}{r.phone ? ` · ${r.phone}` : ''}</small>
                </div>
              ))}
            </div>
          ))}
        </div></div>
      )}
      <MovesPanel />
      {rent && <RentalSheet day={day} init={rent} onClose={() => setRent(null)} />}
      {sess && <SessionSheet s={sess} onClose={() => setSess(null)} />}
    </div>
  );
}

// Recent move proposals and how the coach answered.
function MovesPanel() {
  const { d } = useDesk();
  const list = d.moves.slice(0, 8);
  if (!list.length) return null;
  const word = { open: 'Waiting for the coach', accepted: 'Accepted', declined: 'Declined', cancelled: 'Withdrawn' } as const;
  return (
    <div className="panel"><h3>Moves</h3>
      {list.map((m) => { const s = d.slots.find((x) => x.id === m.slot_id), c = d.coaches.find((x) => x.id === m.coach_id); return (
        <div className="uprow" key={m.id}><b>{c ? first(c.name) : 'Coach'}</b> → {fmt(m.to_day)}, {hm(m.to_time)}{m.to_court_id ? `, ${d.courts.find((x) => x.id === m.to_court_id)?.name || ''}` : ''}
          <div className="muted" style={{ fontSize: 13 }}>{word[m.status]}{!s && m.status === 'open' ? ' · session not in this window' : ''}</div></div>
      ); })}
    </div>
  );
}

function RentalSheet({ day, init, onClose }: { day: string; init: { r?: Rental; court: string; time: string }; onClose: () => void }) {
  const { d, run, place } = useDesk();
  const courts = courtsAt(d, place?.id || null);
  const r = init.r;
  const [name, setName] = useState(r?.name || ''); const [phone, setPhone] = useState(r?.phone || '');
  const [court, setCourt] = useState(init.court); const [time, setTime] = useState(init.time);
  const [len, setLen] = useState(String(r?.duration || 60)); const [paid, setPaid] = useState(r?.paid || false); const [note, setNote] = useState(r?.note || '');
  const [busy, setBusy] = useState(false);
  const row = { court_id: court, day, start_time: time, duration: Number(len), name: name.trim(), phone: phone.trim() || null, paid, note: note.trim() || null };
  const save = async () => {
    if (busy || row.name.length < 2) return;
    setBusy(true);
    const ok = await run(() => r ? supabase.from('rentals').update(row).eq('id', r.id) : supabase.from('rentals').insert(row), r ? 'Rental saved' : 'Court rented');
    setBusy(false); if (ok) onClose();
  };
  const del = async () => { if (!r || busy) return; setBusy(true); const ok = await run(() => supabase.from('rentals').delete().eq('id', r.id), 'Rental removed'); setBusy(false); if (ok) onClose(); };
  return (
    <Sheet onClose={onClose} labelledBy="rt-h">
      <SheetHead id="rt-h" eyebrow={fmt(day)} title={r ? 'Rental' : 'Rent a court'} onClose={onClose} />
      <div className="field"><label htmlFor="rt-name">Name</label><input type="text" id="rt-name" autoFocus={!r} value={name} onChange={(e) => setName(e.target.value)} /></div>
      <div className="field"><label htmlFor="rt-phone">Phone <span className="help">optional</span></label><input type="tel" id="rt-phone" value={phone} onChange={(e) => setPhone(e.target.value)} /></div>
      <div className="row2">
        <div className="field"><label htmlFor="rt-court">Court</label><select id="rt-court" value={court} onChange={(e) => setCourt(e.target.value)}>{courts.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></div>
        <div className="field"><label htmlFor="rt-time">Start</label><select id="rt-time" value={time} onChange={(e) => setTime(e.target.value)}>{timesFor(place, 30).map((t) => <option key={t}>{t}</option>)}</select></div>
      </div>
      <div className="field"><span className="lbl">Length</span><Pick options={[['30', '30 min'], ['60', '60 min'], ['90', '90 min'], ['120', '120 min'], ['180', '3 h'], ['240', '4 h']]} value={len} onChange={setLen} /></div>
      <div className="srow-set"><b>Paid</b><Switch on={paid} label="Paid" onChange={setPaid} /></div>
      <div className="field"><label htmlFor="rt-note">Note <span className="help">optional</span></label><input type="text" id="rt-note" value={note} onChange={(e) => setNote(e.target.value)} /></div>
      <div className="sheet-foot"><div className="r">
        {r && <button className="btn" disabled={busy} onClick={del}>Remove</button>}
        <button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy || name.trim().length < 2} onClick={save}>{r ? 'Save' : 'Rent'}</button>
      </div></div>
    </Sheet>
  );
}

function SessionSheet({ s, onClose }: { s: Slot; onClose: () => void }) {
  const { d, run, today, place } = useDesk();
  const courts = courtsAt(d, place?.id || null);
  const c = d.coaches.find((x) => x.id === s.coach_id);
  const open = d.moves.find((m) => m.slot_id === s.id && m.status === 'open');
  const names = [s.booked_by, ...d.slotParty.filter((p) => p.slot_id === s.id && p.status === 'joined').map((p) => p.player_id)]
    .map((pid) => d.players.find((x) => x.id === pid)).filter(Boolean).map((p) => p!.own_name || p!.name).concat(s.guests.map((g) => g + ' (guest)'));
  const [day, setDay] = useState(s.day); const [time, setTime] = useState(hm(s.start_time)); const [court, setCourt] = useState(s.court_id || courts[0]?.id || '');
  const [note, setNote] = useState(''); const [busy, setBusy] = useState(false);
  const same = day === s.day && time === hm(s.start_time) && court === s.court_id;
  const propose = async () => {
    if (busy || same) return;
    setBusy(true);
    const ok = await run(() => supabase.rpc('propose_move', { p_slot: s.id, p_day: day, p_time: time, p_court: court, p_note: note.trim() || null }), `Asked ${c ? first(c.name) : 'the coach'} to confirm the move`);
    setBusy(false); if (ok) onClose();
  };
  const cancel = async () => { if (!open || busy) return; setBusy(true); await run(() => supabase.rpc('cancel_move', { p_id: open.id }), 'Move withdrawn'); setBusy(false); };
  const courtOf = (id: string | null) => d.courts.find((x) => x.id === id)?.name;
  return (
    <Sheet onClose={onClose} labelledBy="ss-h">
      <SheetHead id="ss-h" eyebrow={`${fmt(s.day)}, ${hm(s.start_time)} · ${s.duration} min${courtOf(s.court_id) ? ' · ' + courtOf(s.court_id) : ''}`} title={`${c?.name || 'Coach'}'s session`} onClose={onClose} />
      <p className="muted" style={{ margin: 0 }}>{s.status === 'draft' ? 'Draft, not released yet.' : s.status === 'open' ? 'Offered to players, not booked yet.' : s.kind === 'group' ? 'Regular group session.' : names.length ? 'With ' + names.join(', ') : 'Booked.'}</p>
      {open ? (
        <div className="panel"><h3>Move pending</h3>
          <p className="muted" style={{ margin: 0 }}>Waiting for {c ? first(c.name) : 'the coach'} to accept {fmt(open.to_day)}, {hm(open.to_time)}{courtOf(open.to_court_id) ? `, ${courtOf(open.to_court_id)}` : ''}.{open.note ? ` Note: ${open.note}` : ''}</p>
          <div style={{ marginTop: 10 }}><button className="btn sm" disabled={busy} onClick={cancel}>Withdraw</button></div>
        </div>
      ) : s.day >= today && s.status !== 'draft' && (
        <div className="panel"><h3>Move this session</h3><div className="tp">
          <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>{c ? first(c.name) : 'The coach'} has to accept. The players are told once they do.</p>
          <div className="row2">
            <div className="field"><label htmlFor="mv-day">Day</label><input type="date" id="mv-day" value={day} min={today} onChange={(e) => setDay(e.target.value)} /></div>
            <div className="field"><label htmlFor="mv-time">Start</label><select id="mv-time" value={time} onChange={(e) => setTime(e.target.value)}>{timesFor(place, s.duration).map((t) => <option key={t}>{t}</option>)}</select></div>
          </div>
          <div className="field"><label htmlFor="mv-court">Court</label><select id="mv-court" value={court} onChange={(e) => setCourt(e.target.value)}>{courts.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}</select></div>
          <div className="field"><label htmlFor="mv-note">Reason <span className="help">optional, the coach sees it</span></label><input type="text" id="mv-note" value={note} onChange={(e) => setNote(e.target.value)} /></div>
          <div style={{ display: 'flex', justifyContent: 'flex-end' }}><button className="btn primary" disabled={busy || same} onClick={propose}>Ask to move</button></div>
        </div></div>
      )}
    </Sheet>
  );
}
