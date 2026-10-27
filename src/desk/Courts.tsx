import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useDesk } from '../lib/store';
import type { Rental, Slot } from '../lib/types';
import { addDays, first, fmt, hm, TIMES } from '../lib/util';
import { Pick, Sheet, SheetHead, Switch } from '../ui/kit';

const START = 7, END = 23, RH = 28;   // 07:00–23:00, 28px per half hour
const mins = (t: string) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5));
const top = (t: string) => ((mins(t) - START * 60) / 30) * RH;

// One day, one column per court. Tap empty space to rent the court, a rental to edit it, a session to see who's in it.
export function CourtsPage() {
  const { d, today } = useDesk();
  const [day, setDay] = useState(today);
  const [rent, setRent] = useState<{ r?: Rental; court: string; time: string } | null>(null);
  const [sess, setSess] = useState<Slot | null>(null);
  const n = d.courts.length;
  const slots = d.slots.filter((s) => s.day === day && s.status !== 'draft');
  const rentals = d.rentals.filter((r) => r.day === day);
  const unplaced = slots.filter((s) => !s.court_id);
  const coach = (id: string) => first(d.coaches.find((c) => c.id === id)?.name || 'Coach');
  const people = (s: Slot) => [s.booked_by, ...d.slotParty.filter((p) => p.slot_id === s.id && p.status === 'joined').map((p) => p.player_id)]
    .map((pid) => { const p = d.players.find((x) => x.id === pid); return p ? first(p.own_name || p.name) : ''; }).filter(Boolean).concat(s.guests).join(', ');
  const tapCol = (court: string, e: React.MouseEvent<HTMLDivElement>) => {
    if (e.target !== e.currentTarget) return;
    const y = e.nativeEvent.offsetY, half = Math.max(0, Math.min((END - START) * 2 - 1, Math.floor(y / RH)));
    const m = START * 60 + half * 30;
    setRent({ court, time: `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}` });
  };
  const hours = [...Array(END - START)].map((_, k) => String(START + k).padStart(2, '0') + ':00');
  return (
    <div className="stack-v">
      <div className="head-row"><div><h2 className="h2">Courts</h2><p className="muted sub">{slots.length} session{slots.length === 1 ? '' : 's'} · {rentals.length} rental{rentals.length === 1 ? '' : 's'}</p></div>
        <div className="daynav">
          <button className="btn sm" onClick={() => setDay(addDays(day, -1))} aria-label="Previous day">‹</button>
          <b>{fmt(day)}</b>
          <button className="btn sm" onClick={() => setDay(addDays(day, 1))} aria-label="Next day">›</button>
          {day !== today && <button className="btn sm" onClick={() => setDay(today)}>Today</button>}
        </div></div>
      {n === 0 ? <p className="empty">No courts set up yet.</p> : (
        <div className="cg-wrap"><div className="cg" style={{ '--n': n, '--rh': RH + 'px' } as React.CSSProperties}>
          <div className="hd" />{d.courts.map((c) => <div className="hd" key={c.id}>{c.name}</div>)}
          <div className="gut">{hours.map((h) => <span key={h} style={{ height: RH * 2 }}>{h}</span>)}</div>
          {d.courts.map((c) => (
            <div className="col" key={c.id} style={{ height: (END - START) * 2 * RH }} onClick={(e) => tapCol(c.id, e)} role="button" tabIndex={0} aria-label={`${c.name}: tap a time to rent it`}>
              {slots.filter((s) => s.court_id === c.id).map((s) => (
                <div key={s.id} className={'blk sess' + (s.status === 'open' ? ' open' : '')} style={{ top: top(s.start_time), height: (s.duration / 30) * RH - 3 }} onClick={() => setSess(s)} role="button" tabIndex={0}>
                  <b>{hm(s.start_time)} · {coach(s.coach_id)}</b><small>{s.status === 'open' ? 'Offered, not booked yet' : s.kind === 'group' ? 'Group session' : people(s) || 'Session'}</small>
                </div>
              ))}
              {rentals.filter((r) => r.court_id === c.id).map((r) => (
                <div key={r.id} className="blk rent" style={{ top: top(r.start_time), height: (r.duration / 30) * RH - 3 }} onClick={() => setRent({ r, court: r.court_id, time: hm(r.start_time) })} role="button" tabIndex={0}>
                  <b>{hm(r.start_time)} · {r.name}</b><small>Rental{r.paid ? '' : ' · unpaid'}{r.phone ? ` · ${r.phone}` : ''}</small>
                </div>
              ))}
            </div>
          ))}
        </div></div>
      )}
      {unplaced.length > 0 && <div className="panel"><h3>Sessions without a court</h3>
        {unplaced.map((s) => <div className="uprow" key={s.id}><b>{hm(s.start_time)}</b> {coach(s.coach_id)} · {s.duration} min <span className="muted">· {s.status === 'open' ? 'offered' : people(s)}</span></div>)}
        <p className="muted" style={{ fontSize: 13, marginTop: 8 }}>These were added before courts existed. The coach picks a court when adding new slots.</p></div>}
      {rent && <RentalSheet day={day} init={rent} onClose={() => setRent(null)} />}
      {sess && <SessionSheet s={sess} onClose={() => setSess(null)} />}
    </div>
  );
}

function RentalSheet({ day, init, onClose }: { day: string; init: { r?: Rental; court: string; time: string }; onClose: () => void }) {
  const { d, run } = useDesk();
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
  const del = async () => { if (r && await run(() => supabase.from('rentals').delete().eq('id', r.id), 'Rental removed')) onClose(); };
  return (
    <Sheet onClose={onClose} labelledBy="rt-h">
      <SheetHead id="rt-h" eyebrow={fmt(day)} title={r ? 'Rental' : 'Rent a court'} onClose={onClose} />
      <div className="field"><label htmlFor="rt-name">Name</label><input type="text" id="rt-name" autoFocus={!r} value={name} onChange={(e) => setName(e.target.value)} /></div>
      <div className="field"><label htmlFor="rt-phone">Phone <span className="help">optional</span></label><input type="tel" id="rt-phone" value={phone} onChange={(e) => setPhone(e.target.value)} /></div>
      <div className="row2">
        <div className="field"><label htmlFor="rt-court">Court</label><select id="rt-court" value={court} onChange={(e) => setCourt(e.target.value)}>{d.courts.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></div>
        <div className="field"><label htmlFor="rt-time">Start</label><select id="rt-time" value={time} onChange={(e) => setTime(e.target.value)}>{TIMES.map((t) => <option key={t}>{t}</option>)}</select></div>
      </div>
      <div className="field"><span className="lbl">Length</span><Pick options={[['30', '30 min'], ['60', '60 min'], ['90', '90 min'], ['120', '120 min']]} value={len} onChange={setLen} /></div>
      <div className="srow-set"><b>Paid</b><Switch on={paid} label="Paid" onChange={setPaid} /></div>
      <div className="field"><label htmlFor="rt-note">Note <span className="help">optional</span></label><input type="text" id="rt-note" value={note} onChange={(e) => setNote(e.target.value)} /></div>
      <div className="sheet-foot"><div className="r">
        {r && <button className="btn" onClick={del}>Remove</button>}
        <button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy || name.trim().length < 2} onClick={save}>{r ? 'Save' : 'Rent'}</button>
      </div></div>
    </Sheet>
  );
}

function SessionSheet({ s, onClose }: { s: Slot; onClose: () => void }) {
  const { d } = useDesk();
  const c = d.coaches.find((x) => x.id === s.coach_id);
  const names = [s.booked_by, ...d.slotParty.filter((p) => p.slot_id === s.id && p.status === 'joined').map((p) => p.player_id)]
    .map((pid) => d.players.find((x) => x.id === pid)).filter(Boolean).map((p) => p!.own_name || p!.name).concat(s.guests.map((g) => g + ' (guest)'));
  return (
    <Sheet onClose={onClose} labelledBy="ss-h">
      <SheetHead id="ss-h" eyebrow={`${fmt(s.day)}, ${hm(s.start_time)} · ${s.duration} min`} title={`${c?.name || 'Coach'}'s session`} onClose={onClose} />
      <p className="muted" style={{ margin: 0 }}>{s.status === 'open' ? 'Offered to players, not booked yet.' : s.kind === 'group' ? 'Regular group session.' : names.length ? 'With ' + names.join(', ') : 'Booked.'}</p>
      <p className="muted" style={{ margin: 0, fontSize: 13 }}>Moving sessions comes in the next step.</p>
    </Sheet>
  );
}
