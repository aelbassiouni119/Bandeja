import { useState } from 'react';
import { Navigate, Route, Routes } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { useDesk } from '../lib/store';
import { addDays, errMsg, first, fmt, hm, todayIn } from '../lib/util';
import { courtName } from '../lib/derive';
import type { Coach, Slot } from '../lib/types';
import { Shell } from '../ui/Shell';
import { Appearance, Avatar, PickTitle, Sheet, SheetHead } from '../ui/kit';
import { AccountPanel } from '../ui/Account';
import { InviteSheet, coachInviteText } from '../coach/Players';
import { CourtsPage } from './Courts';
import { PlacesPage } from './Places';
import { TournamentsPage } from './Tournaments';

export function DeskApp() {
  const { d, place, setPlace } = useDesk();
  const main = d.admin.place_id === null && d.places.length > 1;
  return (
    <Shell section="Desk" me={{ name: d.me.name, photo: null, sub: d.me.email, to: '/settings' }} nav={[
      { to: '/calendar', label: 'Courts', icon: 'calendar', badge: d.moves.filter((m) => m.status === 'open').length },
      { to: '/coaches', label: 'Coaches', icon: 'players' },
      { to: '/places', label: 'Places', icon: 'home' },
      { to: '/customers', label: 'Customers', icon: 'groups' },
      { to: '/tournaments', label: 'Tournaments', icon: 'trophy' },
      { to: '/settings', label: 'Settings', icon: 'settings' },
    ]}>
      {main && <div style={{ marginBottom: 10 }}><PickTitle as="eyebrow" label="Looking at" value={place?.id || 'all'} onChange={setPlace}
        options={[{ id: 'all', name: `All places · ${d.providers[0]?.name || ''}` }].concat(d.places.map((p) => ({ id: p.id, name: p.name, detail: p.address || undefined })))} /></div>}
      <Routes>
        <Route path="/calendar" element={<CourtsPage />} />
        <Route path="/coaches" element={<CoachesPage />} />
        <Route path="/places" element={<PlacesPage />} />
        <Route path="/customers" element={<CustomersPage />} />
        <Route path="/tournaments" element={<TournamentsPage />} />
        <Route path="/settings" element={<div className="set"><AccountPanel /><Appearance /></div>} />
        <Route path="*" element={<Navigate to="/calendar" replace />} />
      </Routes>
    </Shell>
  );
}


// Every coach of the provider, and a form to add one more. Only a provider-wide admin adds or removes.
function CoachesPage() {
  const { d, reload, toast } = useDesk();
  const [name, setName] = useState(''); const [email, setEmail] = useState(''); const [busy, setBusy] = useState(false);
  const [invite, setInvite] = useState<{ name: string; email: string } | null>(null);
  const [removing, setRemoving] = useState<Coach | null>(null);
  const wide = d.admin.place_id === null;
  const count = (cid: string) => d.players.filter((p) => p.coach_id === cid).length;
  const add = async () => {
    const n = name.trim(), em = email.trim().toLowerCase();
    if (busy || !em) return;
    setBusy(true);
    // the server decides: a new email becomes a coach account (we send them the sign-up message); an existing coach gets an invitation
    const r = await supabase.rpc('add_coach_to_provider', { p_provider: d.admin.provider_id, p_email: em, p_name: n || null });
    if (r.error) { toast(errMsg(r.error)); setBusy(false); return; }
    const inv = await supabase.from('pending_coaches').select('coach_id').eq('coach_id', r.data as string);
    const invited = !!inv.data?.length;
    await reload(); toast(invited ? `${first(n) || 'They'} already use${n ? 's' : ''} Bandeja and get${n ? 's' : ''} an invitation to accept.` : `${first(n) || 'Coach'} added`);
    if (!invited) setInvite({ name: n, email: em }); setName(''); setEmail('');
    setBusy(false);
  };
  return (
    <div className="stack-v"><div className="head-row"><div><h2 className="h2">Coaches</h2><p className="muted sub">{d.providers[0]?.name}</p></div></div>
      {wide && <div className="panel"><h3>Add a coach</h3><div className="tp">
        <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>They sign up with this email and get their own calendar and players. A coach who already uses Bandeja gets an invitation to accept instead.</p>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <input type="text" style={{ flex: '1 1 160px', width: 'auto' }} placeholder="Name" aria-label="Coach name" value={name} onChange={(e) => setName(e.target.value)} />
          <input type="email" style={{ flex: '1 1 200px', width: 'auto' }} placeholder="name@example.com" aria-label="Coach email" value={email} onChange={(e) => setEmail(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') add(); }} />
          <button className="btn primary" onClick={add} disabled={busy || !email.trim()}>Add</button>
        </div>
      </div></div>}
      <div className="panel"><h3>All coaches <span className="pill">{d.coaches.length}</span></h3>
        {d.coaches.map((c) => (
          <div className="req" key={c.id}><Avatar name={c.name} path={c.photo_path} />
            <div className="body"><b>{c.name}</b> <span className="muted">· {c.email}</span>
              <div className="muted" style={{ fontSize: 13 }}>{count(c.id)} player{count(c.id) === 1 ? '' : 's'} · {c.user_id ? 'Signed up' : 'Not signed up yet'}
                {wide && <button className="linkbtn" style={{ marginLeft: 8 }} onClick={() => setRemoving(c)}>Remove</button>}</div>
              <CoachPlan coachId={c.id} /></div></div>
        ))}
        {!d.coaches.length && <p className="empty">No coaches yet.</p>}
      </div>
      {d.pending.length > 0 && <div className="panel"><h3>Invited, waiting to accept <span className="pill open">{d.pending.length}</span></h3>
        {d.pending.map((x) => <div className="optrow" key={x.coach_id}><div className="grow"><b>{x.name}</b> <span className="muted">· already coaches elsewhere on Bandeja</span></div></div>)}
      </div>}
      {invite && <InviteSheet name={invite.name} email={invite.email} title={`${first(invite.name) || 'Coach'} added as a coach`} text={coachInviteText(invite.name || 'there', invite.email, d.providers[0]?.name || 'the desk')} onClose={() => setInvite(null)} />}
      {removing && <RemoveCoachSheet c={removing} onClose={() => setRemoving(null)} />}
    </div>
  );
}

// Removing a coach from the provider cancels their upcoming sessions on its courts and tells the players.
function RemoveCoachSheet({ c, onClose }: { c: Coach; onClose: () => void }) {
  const { d, run, today } = useDesk();
  const n = d.slots.filter((s) => s.coach_id === c.id && s.day >= today).length;
  const [busy, setBusy] = useState(false);
  const go = async () => { if (busy) return; setBusy(true); const ok = await run(() => supabase.rpc('remove_coach_from_provider', { p_provider: d.admin.provider_id, p_coach: c.id }), `${first(c.name)} removed`); setBusy(false); if (ok) onClose(); };
  return (
    <Sheet onClose={onClose} labelledBy="rc-h">
      <SheetHead id="rc-h" eyebrow="Remove coach" title={c.name} onClose={onClose} />
      <p className="muted" style={{ margin: 0 }}>{n ? `${n} upcoming session${n === 1 ? '' : 's'} on your courts will be cancelled and the players told.` : 'Nothing is planned on your courts.'} Their players and reviews stay with them.</p>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy} onClick={go}>Remove</button></div></div>
    </Sheet>
  );
}

// What a coach has planned over the next week: booked sessions, offered slots and drafts, with their courts.
function CoachPlan({ coachId }: { coachId: string }) {
  const { d, place } = useDesk();
  const [open, setOpen] = useState(false);
  const today = todayIn((place || d.places[0])?.timezone || 'Europe/Zurich'), until = addDays(today, 7);
  const ss = d.slots.filter((s) => s.coach_id === coachId && s.day >= today && s.day <= until).sort((a, b) => (a.day + a.start_time).localeCompare(b.day + b.start_time));
  const who = (s: Slot) => {
    if (s.status === 'draft') return 'Draft, not released yet';
    if (s.status === 'open') return 'Offered, not booked yet';
    if (s.kind === 'group') return 'Group session';
    const names = [s.booked_by, ...d.slotParty.filter((p) => p.slot_id === s.id && p.status === 'joined').map((p) => p.player_id)]
      .map((pid) => { const p = d.players.find((x) => x.id === pid); return p ? first(p.own_name || p.name) : ''; }).filter(Boolean).concat(s.guests);
    return names.join(', ') || 'Session';
  };
  const booked = ss.filter((s) => s.status === 'booked').length;
  return (
    <div style={{ marginTop: 6 }}>
      <button type="button" className="linkbtn" aria-expanded={open} onClick={() => setOpen(!open)}>{ss.length ? `${ss.length} session${ss.length === 1 ? '' : 's'} in the next 7 days at your place${d.places.length > 1 ? 's' : ''} · ${booked} booked` : 'Nothing planned here in the next 7 days'}{ss.length ? (open ? ' ▴' : ' ▾') : ''}</button>
      {open && ss.length > 0 && <div style={{ marginTop: 4 }}>{ss.map((s) => (
        <div className="uprow" key={s.id} style={{ fontSize: 13.5 }}><b>{fmt(s.day)}</b> <span className="num">{hm(s.start_time)}</span> · {s.duration} min · {courtName(d, s.court_id) || 'No court'} <span className="muted">· {who(s)}</span></div>
      ))}</div>}
    </div>
  );
}

// Every customer who trains with a coach, grouped by coach. Read only.
function CustomersPage() {
  const { d, run } = useDesk();
  const [q, setQ] = useState('');
  const [name, setName] = useState(''); const [email, setEmail] = useState(''); const [phone, setPhone] = useState(''); const [busy, setBusy] = useState(false);
  const [invite, setInvite] = useState<{ name: string; email: string } | null>(null);
  const t = q.trim().toLowerCase();
  const match = (p: { name: string; own_name?: string | null; email: string }) => !t || p.name.toLowerCase().includes(t) || (p.own_name || '').toLowerCase().includes(t) || p.email.includes(t);
  const waiting = d.customers.filter((c) => !c.coach_id && match(c));
  const coaches = d.coaches.filter((c) => !d.pending.some((x) => x.coach_id === c.id));
  const add = async () => {
    const n = name.trim(), em = email.trim().toLowerCase(); if (busy || n.length < 2 || !em.includes('@')) return;
    setBusy(true);
    if (await run(() => supabase.rpc('add_customer', { p_name: n, p_email: em, p_phone: phone.trim() || null }), `${first(n)} added. Pick their coach below.`)) { setName(''); setEmail(''); setPhone(''); }
    setBusy(false);
  };
  return (
    <div className="stack-v"><div className="head-row"><div><h2 className="h2">Customers</h2></div></div>
      <div className="panel"><h3>Add a customer</h3>
        <div className="row2">
          <div className="field"><label htmlFor="cu-name">Name</label><input type="text" id="cu-name" value={name} onChange={(e) => setName(e.target.value)} /></div>
          <div className="field"><label htmlFor="cu-email">Email <span className="help">they sign up with it</span></label><input type="email" id="cu-email" value={email} onChange={(e) => setEmail(e.target.value)} /></div>
        </div>
        <div className="row2">
          <div className="field"><label htmlFor="cu-phone">Phone <span className="help">optional</span></label><input type="tel" id="cu-phone" value={phone} onChange={(e) => setPhone(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') add(); }} /></div>
          <div className="field" style={{ justifyContent: 'flex-end' }}><button className="btn primary" onClick={add} disabled={busy || name.trim().length < 2 || !email.includes('@')}>Add</button></div>
        </div>
      </div>
      <input type="search" placeholder="Search by name or email" aria-label="Search customers" value={q} onChange={(e) => setQ(e.target.value)} />
      {waiting.length > 0 && <div className="panel"><h3>Waiting for a coach <span className="pill">{waiting.length}</span></h3>
        <p className="muted" style={{ margin: '0 0 8px', fontSize: 13 }}>Pick the coach. They see the player at once, and the player gets that coach when they sign up.</p>
        {waiting.map((c) => (
          <div className="req" key={c.id}><Avatar name={c.name} path={null} />
            <div className="body"><b>{c.name}</b><div className="muted" style={{ fontSize: 13 }}>{c.email}{c.phone ? ` · ${c.phone}` : ''}</div>
              <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap', marginTop: 6 }}>
                {coaches.map((co) => <button key={co.id} className="btn sm" onClick={() => run(() => supabase.rpc('assign_customer_coach', { p_customer: c.id, p_coach: co.id }), `${first(c.name)} now trains with ${first(co.name)}`)}>{first(co.name)}</button>)}
                {!coaches.length && <span className="muted" style={{ fontSize: 13 }}>No active coach yet. Invite one from the Coaches tab.</span>}
                <button className="btn sm" onClick={() => setInvite({ name: c.name, email: c.email })}>Invite</button>
              </div></div></div>
        ))}
      </div>}
      {d.coaches.map((c) => { const ps = d.players.filter((p) => p.coach_id === c.id && match(p)); if (!ps.length) return null; return (
        <div className="panel" key={c.id}><h3>With {first(c.name)} <span className="pill">{ps.length}</span></h3>
          {ps.map((p) => (
            <div className="req" key={p.id}><Avatar name={p.own_name || p.name} path={p.photo_path} />
              <div className="body"><b>{p.name}</b>{p.own_name && p.own_name !== p.name && <span className="muted"> · goes by {p.own_name}</span>}
                <div className="muted" style={{ fontSize: 13 }}>{p.email}{p.phone ? ` · ${p.phone}` : ''} · {p.user_id ? 'Signed up' : 'Not signed up yet'}</div></div>
              {!p.user_id && <button className="btn sm" onClick={() => setInvite({ name: p.name, email: p.email })}>Invite</button>}</div>
          ))}
        </div>
      ); })}
      {!d.players.length && !d.customers.length && <p className="empty">No customers yet. Add one above and pick their coach.</p>}
      {invite && <InviteSheet name={invite.name} email={invite.email} title={`Invite ${first(invite.name)}`} text={customerInviteText(invite.name, invite.email, d.providers[0]?.name || 'the club')} onClose={() => setInvite(null)} />}
    </div>
  );
}
function customerInviteText(name: string, email: string, club: string) {
  return `Hi ${first(name)}! ${club} has added you to Bandeja, where you book sessions with your coach and see your reviews and level.\n\n1. Open ${window.location.origin}\n2. Tap "Create an account" and use ${email}\n3. On your phone, add it to your home screen (Share → Add to Home Screen on iPhone, menu → Install app on Android).\n\n${club}`;
}
