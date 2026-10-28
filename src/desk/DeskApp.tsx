import { useState } from 'react';
import { Navigate, Route, Routes } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { useDesk } from '../lib/store';
import { addDays, first, fmt, hm, todayIn } from '../lib/util';
import { courtName } from '../lib/derive';
import type { Slot } from '../lib/types';
import { Shell } from '../ui/Shell';
import { Appearance, Avatar } from '../ui/kit';
import { AccountPanel } from '../ui/Account';
import { InviteSheet, coachInviteText } from '../coach/Players';
import { CourtsPage } from './Courts';

export function DeskApp() {
  const { d } = useDesk();
  return (
    <Shell section="Desk" me={{ name: d.me.name, photo: null, sub: d.me.email, to: '/settings' }} nav={[
      { to: '/calendar', label: 'Courts', icon: 'calendar', badge: d.moves.filter((m) => m.status === 'open').length },
      { to: '/coaches', label: 'Coaches', icon: 'players' },
      { to: '/customers', label: 'Customers', icon: 'groups' },
      { to: '/tournaments', label: 'Tournaments', icon: 'asks' },
      { to: '/settings', label: 'Settings', icon: 'settings' },
    ]}>
      <Routes>
        <Route path="/calendar" element={<CourtsPage />} />
        <Route path="/coaches" element={<CoachesPage />} />
        <Route path="/customers" element={<CustomersPage />} />
        <Route path="/tournaments" element={<Soon title="Tournaments" text="Coming soon." />} />
        <Route path="/settings" element={<div className="set"><AccountPanel /><Appearance /></div>} />
        <Route path="*" element={<Navigate to="/calendar" replace />} />
      </Routes>
    </Shell>
  );
}

function Soon({ title, text }: { title: string; text: string }) {
  return <div className="stack-v"><div className="head-row"><div><h2 className="h2">{title}</h2></div></div><p className="empty">{text}</p></div>;
}

// Every coach of the venue, and a form to invite one more.
function CoachesPage() {
  const { d, run } = useDesk();
  const [name, setName] = useState(''); const [email, setEmail] = useState(''); const [busy, setBusy] = useState(false);
  const [invite, setInvite] = useState<{ name: string; email: string } | null>(null);
  const count = (cid: string) => d.players.filter((p) => p.coach_id === cid).length;
  const add = async () => {
    const n = name.trim(), em = email.trim().toLowerCase();
    if (busy || !n || !em) return;
    setBusy(true);
    if (await run(() => supabase.rpc('invite_coach', { p_email: em, p_name: n }), `${first(n)} added`)) { setInvite({ name: n, email: em }); setName(''); setEmail(''); }
    setBusy(false);
  };
  return (
    <div className="stack-v"><div className="head-row"><div><h2 className="h2">Coaches</h2></div></div>
      <div className="panel"><h3>Invite a coach</h3><div className="tp">
        <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>They get their own calendar and players. One email is either a coach or a player.</p>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <input type="text" style={{ flex: '1 1 160px', width: 'auto' }} placeholder="Name" aria-label="Coach name" value={name} onChange={(e) => setName(e.target.value)} />
          <input type="email" style={{ flex: '1 1 200px', width: 'auto' }} placeholder="name@example.com" aria-label="Coach email" value={email} onChange={(e) => setEmail(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') add(); }} />
          <button className="btn primary" onClick={add} disabled={busy || !name.trim() || !email.trim()}>Invite</button>
        </div>
      </div></div>
      <div className="panel"><h3>All coaches <span className="pill">{d.coaches.length}</span></h3>
        {d.coaches.map((c) => (
          <div className="req" key={c.id}><Avatar name={c.name} path={c.photo_path} />
            <div className="body"><b>{c.name}</b> <span className="muted">· {c.email}</span>
              <div className="muted" style={{ fontSize: 13 }}>{count(c.id)} player{count(c.id) === 1 ? '' : 's'} · {c.user_id ? 'Signed up' : 'Not signed up yet'}{c.invited_by ? ` · invited by ${first(d.coaches.find((x) => x.id === c.invited_by)?.name || 'a coach')}` : ''}</div>
              <CoachPlan coachId={c.id} /></div></div>
        ))}
        {!d.coaches.length && <p className="empty">No coaches yet.</p>}
      </div>
      {invite && <InviteSheet name={invite.name} email={invite.email} title={`${first(invite.name)} added as a coach`} text={coachInviteText(invite.name, invite.email, 'the Bandeja desk')} onClose={() => setInvite(null)} />}
    </div>
  );
}

// What a coach has planned over the next week: booked sessions, offered slots and drafts, with their courts.
function CoachPlan({ coachId }: { coachId: string }) {
  const { d } = useDesk();
  const [open, setOpen] = useState(false);
  const today = todayIn('Europe/Zurich'), until = addDays(today, 7);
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
      <button type="button" className="linkbtn" aria-expanded={open} onClick={() => setOpen(!open)}>{ss.length ? `${ss.length} session${ss.length === 1 ? '' : 's'} in the next 7 days · ${booked} booked` : 'Nothing planned in the next 7 days'}{ss.length ? (open ? ' ▴' : ' ▾') : ''}</button>
      {open && ss.length > 0 && <div style={{ marginTop: 4 }}>{ss.map((s) => (
        <div className="uprow" key={s.id} style={{ fontSize: 13.5 }}><b>{fmt(s.day)}</b> <span className="num">{hm(s.start_time)}</span> · {s.duration} min · {courtName(d, s.court_id) || 'No court'} <span className="muted">· {who(s)}</span></div>
      ))}</div>}
    </div>
  );
}

// Every customer who trains with a coach, grouped by coach. Read only.
function CustomersPage() {
  const { d } = useDesk();
  const [q, setQ] = useState('');
  const t = q.trim().toLowerCase();
  const match = (p: { name: string; own_name: string | null; email: string }) => !t || p.name.toLowerCase().includes(t) || (p.own_name || '').toLowerCase().includes(t) || p.email.includes(t);
  return (
    <div className="stack-v"><div className="head-row"><div><h2 className="h2">Customers</h2></div></div>
      <input type="search" placeholder="Search by name or email" aria-label="Search customers" value={q} onChange={(e) => setQ(e.target.value)} />
      {d.coaches.map((c) => { const ps = d.players.filter((p) => p.coach_id === c.id && match(p)); if (!ps.length) return null; return (
        <div className="panel" key={c.id}><h3>With {first(c.name)} <span className="pill">{ps.length}</span></h3>
          {ps.map((p) => (
            <div className="req" key={p.id}><Avatar name={p.own_name || p.name} path={p.photo_path} />
              <div className="body"><b>{p.name}</b>{p.own_name && p.own_name !== p.name && <span className="muted"> · goes by {p.own_name}</span>}
                <div className="muted" style={{ fontSize: 13 }}>{p.email}{p.phone ? ` · ${p.phone}` : ''} · {p.user_id ? 'Signed up' : 'Not signed up yet'}</div></div></div>
          ))}
        </div>
      ); })}
      {!d.players.length && <p className="empty">No customers yet.</p>}
    </div>
  );
}
