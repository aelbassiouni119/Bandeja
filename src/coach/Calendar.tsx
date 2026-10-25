import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';
import type { Request, Release } from '../lib/types';
import { addDays, D, first, fmt, fmtDT, hm, short, TIMES, WD, WDL } from '../lib/util';
import { isWork, nameOf, offState, partySize, reqParty, reqsOn, slotLabel, slotsOn } from '../lib/derive';
import { Sheet, SheetHead } from '../ui/kit';

const baseMonday = (today: string) => { const wd = D(today).getDay(); return addDays(today, wd === 0 ? 1 : 1 - wd); };

export function CoachCalendar() {
  const { d, today, run } = useApp();
  const [off, setOff] = useState(0);
  const [adding, setAdding] = useState<string | null>(null);
  const [relOpen, setRelOpen] = useState(false);
  const [wa, setWa] = useState<Release | null>(null);
  const start = addDays(baseMonday(today), 7 * off), days = [...Array(7)].map((_, k) => addDays(start, k));
  const drafts = d.slots.filter((s) => s.status === 'draft');
  const live = d.releases.filter((r) => !r.posted && d.slots.some((s) => s.release_id === r.id));

  const toggleDay = (day: string) => isWork(d, day)
    ? run(() => supabase.from('work_days').delete().eq('coach_id', d.coach.id).eq('day', day), `${WDL[D(day).getDay()]} ${short(day)} removed${slotsOn(d, day).length ? '. Its slots are still there' : ''}`)
    : run(() => supabase.from('work_days').insert({ coach_id: d.coach.id, day }), `${WDL[D(day).getDay()]} ${short(day)} added as a work day`);

  return (
    <div className="stack-v">
      <div className="cal-head">
        <div><h2 className="h2">Calendar</h2><p className="muted sub">Every week is different: tap a day's label to add it as a work day or remove it. Adding a slot also marks the day.</p></div>
        <div className="tools" style={{ alignItems: 'center' }}>
          <div className="weeknav">
            <button className="icon-btn" aria-label="Previous week" disabled={off <= 0} onClick={() => { setOff(off - 1); setAdding(null); }}>‹</button>
            <span className="rng">{short(days[0])} – {short(days[6])}</span>
            <button className="icon-btn" aria-label="Next week" onClick={() => { setOff(off + 1); setAdding(null); }}>›</button>
          </div>
          <button className={'btn' + (drafts.length ? ' primary' : '')} disabled={!drafts.length} onClick={() => setRelOpen(true)}>Release new slots{drafts.length ? ` (${drafts.length})` : ''}</button>
        </div>
      </div>
      {live.map((r) => <ReleaseBanner key={r.id} r={r} onPost={() => setWa(r)} />)}
      <div className="legend">
        <span><i style={{ borderStyle: 'dashed' }} />Draft</span><span><i />Open</span>
        <span><i style={{ background: 'var(--raise)', borderColor: 'var(--raise)' }} />Booked</span>
        <span><i style={{ borderLeft: '3px solid var(--fg)' }} />Group</span>
        <span><i style={{ background: 'repeating-linear-gradient(135deg,var(--surface) 0 3px,var(--bg) 3px 6px)' }} />Off day</span>
      </div>
      <div className="week">{days.map((day) => <DayCol key={day} day={day} adding={adding === day} setAdding={setAdding} toggle={() => toggleDay(day)} />)}</div>
      {relOpen && <ReleaseSheet onClose={() => setRelOpen(false)} />}
      {wa && <WhatsAppSheet r={wa} onClose={() => setWa(null)} />}
    </div>
  );
}

function DayCol({ day, adding, setAdding, toggle }: { day: string; adding: boolean; setAdding: (d: string | null) => void; toggle: () => void }) {
  const { d, today, run } = useApp();
  const work = isWork(d, day), past = day < today, ss = slotsOn(d, day), rs = reqsOn(d, day), o = offState(d, day);
  const accept = (ids: string[]) => run(() => supabase.rpc('accept_requests', { p_ids: ids }), ids.length > 1 ? `${ids.length} sessions confirmed` : 'Confirmed');
  const decline = (r: Request) => run(() => supabase.from('booking_requests').update({ status: 'declined' }).eq('id', r.id), 'Request declined');
  const reqRow = (r: Request, can: boolean) => {
    const n = partySize(reqParty(d, r.id), r.guests);
    return (
      <div className="rq" key={r.id}>
        <span className="trunc"><span className="num">{hm(r.start_time)}</span> {first(nameOf(d, r.player_id))}{r.kind === 'group' ? (n ? ` +${n}` : ' · group') : ''}</span>
        <span className="acts">{can && <button className="mini ok" aria-label={'Accept ' + nameOf(d, r.player_id)} onClick={() => accept([r.id])}>✓</button>}
          <button className="mini" aria-label={'Decline ' + nameOf(d, r.player_id)} onClick={() => decline(r)}>×</button></span>
      </div>
    );
  };
  return (
    <section className={'day' + (work ? '' : ' off') + (past ? ' past' : '') + (day === today ? ' today' : '')}>
      <div className="dh"><b>{WD[D(day).getDay()]} {D(day).getDate()}</b>
        {!past && <button className={'dtog' + (work ? ' on' : '')} onClick={toggle} aria-label={work ? 'Work day. Tap to remove it' : 'Not a work day. Tap to add it'}>{work ? 'Work day ✓' : '+ Work day'}</button>}</div>
      <div className="db">
        {ss.length ? ss.map((s) => (
          <div key={s.id} className={'slot ' + s.status + (s.kind === 'group' ? ' group' : '')}>
            <span className="t">{hm(s.start_time)}</span><span className="l" title={slotLabel(d, s)}>{slotLabel(d, s)}</span>
            {!past && !(s.status === 'booked' && s.kind === 'private') && <button className="x" aria-label={`Remove ${hm(s.start_time)} slot`} onClick={() => run(() => supabase.from('slots').delete().eq('id', s.id), 'Slot removed')}>×</button>}
          </div>
        )) : <p className="empty" style={{ fontSize: 12.5, padding: 2 }}>{work ? 'No slots yet' : 'Not working'}</p>}
        {rs.length > 0 && !past && (work ? (
          <div className="dreq"><span className="eyebrow">Requests</span>{rs.map((r) => reqRow(r, true))}</div>
        ) : (
          <div className="dreq"><span className="eyebrow">Off-day requests · {o.n} of {o.min}</span>
            <div className={'meter' + (o.ready ? ' full' : '')}><i style={{ width: Math.min(100, (o.n / o.min) * 100) + '%' }} /></div>
            {rs.map((r) => reqRow(r, o.ready))}
            {o.ready ? <button className="btn sm light" onClick={() => accept(rs.map((r) => r.id))}>Accept all {o.n}</button>
              : <span className="muted">{o.min - o.n} more needed · lapses {short(o.lapse)}</span>}
          </div>
        ))}
      </div>
      {!past && (adding ? <AddSlot day={day} onDone={() => setAdding(null)} /> : <div className="dadd"><button className="linkbtn" onClick={() => setAdding(day)}>+ Add slot</button></div>)}
    </section>
  );
}

function AddSlot({ day, onDone }: { day: string; onDone: () => void }) {
  const { d, run } = useApp();
  const taken = slotsOn(d, day).map((s) => hm(s.start_time));
  const [time, setTime] = useState(TIMES.find((t) => t >= '17:00' && !taken.includes(t)) || '17:00');
  const [kind, setKind] = useState('private');
  async function save() {
    const priv = kind === 'private';
    const ok = await run(async () => {
      const a = await supabase.from('slots').insert({ coach_id: d.coach.id, day, start_time: time, duration: d.coach.slot_len, kind: priv ? 'private' : 'group', group_id: priv ? null : kind, status: priv ? 'draft' : 'booked' });
      if (a.error) return a;
      return supabase.from('work_days').upsert({ coach_id: d.coach.id, day }, { onConflict: 'coach_id,day', ignoreDuplicates: true });
    }, priv ? "Draft slot added. Release it when you're ready." : 'Group session added');
    if (ok) onDone();
  }
  return (
    <div className="dadd">
      <select aria-label="Start time" value={time} onChange={(e) => setTime(e.target.value)}>{TIMES.map((t) => <option key={t} disabled={taken.includes(t)}>{t}</option>)}</select>
      <select aria-label="Session type" value={kind} onChange={(e) => setKind(e.target.value)}>
        <option value="private">Private · open for booking</option>
        {d.groups.map((g) => <option key={g.id} value={g.id}>Group · {g.name}</option>)}
      </select>
      <div style={{ display: 'flex', gap: 6 }}><button className="btn sm primary" onClick={save}>Add</button><button className="btn sm" onClick={onDone}>Cancel</button></div>
    </div>
  );
}

function ReleaseBanner({ r, onPost }: { r: Release; onPost: () => void }) {
  const { d } = useApp();
  const ss = d.slots.filter((s) => s.release_id === r.id), open = ss.filter((s) => s.status === 'open').length;
  const live = Date.now() < new Date(r.priority_until).getTime();
  return (
    <div className="banner"><span className="pulse" aria-hidden="true" />
      <div className="b-body"><b>{live ? `Players first until ${fmtDT(r.priority_until)}` : 'Players-first window is over'}</b>
        <div className="muted" style={{ fontSize: 13.5 }}>{ss.length} released slot{ss.length === 1 ? '' : 's'} · {ss.length - open} booked in the app · {open} still open. {live ? "After that, post what's left to your WhatsApp group." : "Post what's left to your WhatsApp group."}</div></div>
      <button className={'btn' + (live ? '' : ' primary')} onClick={onPost}>{live ? 'Post to WhatsApp early' : 'Post to WhatsApp'}</button>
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
      <p className="infoline"><b>1.</b> Players in the app see these first, for {h} hours (until {fmtDT(until)}).<br /><b>2.</b> Then you post whatever's left to your WhatsApp group. The app prepares the message.</p>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button>
        <button className="btn primary" onClick={async () => { if (await run(() => supabase.rpc('release_slots', { p_coach: d.coach.id }), `${dr.length} slots released to app players`)) onClose(); }}>Release to app players</button></div></div>
    </Sheet>
  );
}

function WhatsAppSheet({ r, onClose }: { r: Release; onClose: () => void }) {
  const { d, run, toast } = useApp();
  const open = d.slots.filter((s) => s.release_id === r.id && s.status === 'open').sort((a, b) => (a.day + a.start_time).localeCompare(b.day + b.start_time));
  const [text, setText] = useState(d.coach.wa_template.replace('{slots}', open.map((s) => `• ${fmt(s.day)} · ${hm(s.start_time)} (${s.duration} min)`).join('\n') || '(every slot is already booked)'));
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
