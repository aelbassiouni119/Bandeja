import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useDesk } from '../lib/store';
import { courtsAt } from '../lib/derive';
import { TIMES } from '../lib/util';
import type { Place } from '../lib/types';
import { Sheet, SheetHead } from '../ui/kit';
import { RegionSheet } from '../shared/Tournaments';

// Each place of the provider: its name, opening hours and courts. A place-tied admin sees only their place.
export function PlacesPage() {
  const { d, run, reload, place } = useDesk();
  const [name, setName] = useState(''); const [busy, setBusy] = useState(false);
  const shown = place ? d.places.filter((p) => p.id === place.id) : d.places;   // the main admin may look at one place or all
  const [region, setRegion] = useState(false);
  const wide = d.admin.place_id === null;
  const prov = d.providers[0];
  const add = async () => {
    const n = name.trim(); if (busy || n.length < 2) return;
    setBusy(true); if (await run(() => supabase.rpc('add_place', { p_provider: d.admin.provider_id, p_name: n }), `${n} added`)) setName(''); setBusy(false);
  };
  return (
    <div className="stack-v"><div className="head-row"><div><h2 className="h2">Places</h2><p className="muted sub">{d.providers[0]?.name}</p></div></div>
      {wide && prov && <div className="panel"><h3>{prov.name}</h3>
        <div className="muted" style={{ fontSize: 13.5 }}>{prov.country || 'CH'}{prov.city ? `, ${prov.city}` : ''} · players in this country see your tournaments <button className="linkbtn" onClick={() => setRegion(true)}>Change</button></div>
        {region && <RegionSheet provider={prov.id} country={prov.country || 'CH'} city={prov.city || ''} onClose={() => setRegion(false)} onSaved={reload} />}
      </div>}
      {shown.map((p) => <PlaceCard key={p.id} p={p} />)}
      {!d.places.length && <p className="empty">No places yet. Add your first place below, then its courts and the desk who runs it.</p>}
      {wide && <div className="panel"><h3>Add a place</h3>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <input type="text" style={{ flex: '1 1 200px', width: 'auto' }} placeholder="Name, e.g. Oerlikon" aria-label="Place name" value={name} onChange={(e) => setName(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') add(); }} />
          <button className="btn primary" onClick={add} disabled={busy || name.trim().length < 2}>Add</button>
        </div></div>}
    </div>
  );
}

const HOURS = TIMES.filter((t) => t.endsWith(':00')).concat('23:00');

function PlaceCard({ p }: { p: Place }) {
  const { d, run } = useDesk();
  const wide = d.admin.place_id === null;
  const courts = courtsAt(d, p.id);
  const [court, setCourt] = useState(''); const [busy, setBusy] = useState(false);
  const [rename, setRename] = useState<{ kind: 'place' | 'court'; id: string; name: string } | null>(null);
  const [removing, setRemoving] = useState<{ id: string; name: string } | null>(null);
  const [removePlace, setRemovePlace] = useState(false);
  const setHours = (o: string, c: string) => run(() => supabase.rpc('set_place_hours', { p_place: p.id, p_open: o, p_close: c }), 'Hours saved');
  const addCourt = async () => {
    const n = court.trim() || `Court ${courts.length + 1}`; if (busy) return;
    setBusy(true); if (await run(() => supabase.rpc('add_court', { p_place: p.id, p_name: n }), `${n} added`)) setCourt(''); setBusy(false);
  };
  return (
    <div className="panel">
      <h3>{p.name} <button className="btn sm" onClick={() => setRename({ kind: 'place', id: p.id, name: p.name })}>Rename</button>{wide && <button className="btn sm" onClick={() => setRemovePlace(true)}>Remove</button>}</h3>
      <div className="row2">
        <div className="field"><label htmlFor={'op-' + p.id}>Opens</label><select id={'op-' + p.id} value={p.open_time.slice(0, 5)} onChange={(e) => setHours(e.target.value, p.close_time.slice(0, 5))}>{HOURS.map((t) => <option key={t}>{t}</option>)}</select></div>
        <div className="field"><label htmlFor={'cl-' + p.id}>Closes</label><select id={'cl-' + p.id} value={p.close_time.slice(0, 5)} onChange={(e) => setHours(p.open_time.slice(0, 5), e.target.value)}>{HOURS.map((t) => <option key={t}>{t}</option>)}</select></div>
      </div>
      <p className="muted" style={{ margin: '0 0 8px', fontSize: 13 }}>Same hours every day. New sessions and rentals must fit inside them.</p>
      <div className="field"><label htmlFor={'ad-' + p.id}>Address</label><input type="text" id={'ad-' + p.id} placeholder="Street, postcode and city" defaultValue={p.address || ''} onBlur={(e) => { if ((e.target.value.trim() || null) !== (p.address || null)) run(() => supabase.rpc('set_place_address', { p_place: p.id, p_address: e.target.value }), 'Address saved'); }} /></div>
      {wide && <DeskList p={p} />}
      <div className="eyebrow">Courts · {courts.length}</div>
      {courts.map((c) => (
        <div className="optrow" key={c.id}><div className="grow"><b>{c.name}</b></div>
          <button className="btn sm" onClick={() => setRename({ kind: 'court', id: c.id, name: c.name })}>Rename</button>
          <button className="btn sm" onClick={() => setRemoving({ id: c.id, name: c.name })}>Remove</button></div>
      ))}
      <div style={{ display: 'flex', gap: 8, marginTop: 8 }}>
        <input type="text" style={{ flex: 1, width: 'auto' }} placeholder={`Court ${courts.length + 1}`} aria-label="New court name" value={court} onChange={(e) => setCourt(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') addCourt(); }} />
        <button className="btn" onClick={addCourt} disabled={busy}>Add court</button>
      </div>
      {rename && <RenameSheet {...rename} onClose={() => setRename(null)} />}
      {removing && <RemoveCourtSheet {...removing} onClose={() => setRemoving(null)} />}
      {removePlace && <RemovePlaceSheet p={p} onClose={() => setRemovePlace(false)} />}
    </div>
  );
}

// Removing a place is final, so the main admin types their password again before it goes.
function RemovePlaceSheet({ p, onClose }: { p: Place; onClose: () => void }) {
  const { d, run, today, toast } = useDesk();
  const ids = courtsAt(d, p.id).map((c) => c.id);
  const upcoming = d.slots.filter((s) => s.court_id && ids.includes(s.court_id) && s.day >= today).length + d.rentals.filter((r) => ids.includes(r.court_id) && r.day >= today).length;
  const past = d.slots.filter((s) => s.court_id && ids.includes(s.court_id) && s.day < today).length;
  const [pw, setPw] = useState(''); const [busy, setBusy] = useState(false);
  const blocked = upcoming > 0 || past > 0;
  const go = async () => {
    if (busy || blocked || !pw) return;
    setBusy(true);
    const { error } = await supabase.auth.signInWithPassword({ email: d.me.email, password: pw });
    if (error) { toast('Wrong password.'); setBusy(false); return; }
    const ok = await run(() => supabase.rpc('remove_place', { p_place: p.id }), `${p.name} removed`);
    setBusy(false); if (ok) onClose();
  };
  return (
    <Sheet onClose={onClose} labelledBy="rmp-h">
      <SheetHead id="rmp-h" eyebrow="Remove place" title={p.name} onClose={onClose} />
      {upcoming > 0 ? <p className="muted" style={{ margin: 0 }}>{upcoming} upcoming session{upcoming === 1 ? '' : 's'} or rental{upcoming === 1 ? '' : 's'} sit at this place. Move or cancel them first.</p>
        : past > 0 ? <p className="muted" style={{ margin: 0 }}>Sessions were played here, so the place is kept as history. Rename it instead.</p>
        : <>
          <p className="muted" style={{ margin: 0 }}>This removes {p.name}, its {ids.length} court{ids.length === 1 ? '' : 's'}, its desk logins and any finished tournaments here. This cannot be undone.</p>
          <div className="field"><label htmlFor="rmp-pw">Your password, to confirm</label><input type="password" id="rmp-pw" autoComplete="current-password" value={pw} onChange={(e) => setPw(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') go(); }} /></div>
        </>}
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy || blocked || !pw} onClick={go}>Remove place</button></div></div>
    </Sheet>
  );
}

// the desk logins of one place: the main admin invites by email and removes them
function DeskList({ p }: { p: Place }) {
  const { d, run } = useDesk();
  const [email, setEmail] = useState(''); const [busy, setBusy] = useState(false);
  const desks = d.admins.filter((a) => a.place_id === p.id);
  const invite = async () => {
    const em = email.trim().toLowerCase(); if (busy || !em) return;
    setBusy(true); if (await run(() => supabase.rpc('invite_place_desk', { p_place: p.id, p_email: em }), `${em} can sign up with that address and lands on ${p.name}.`)) setEmail(''); setBusy(false);
  };
  return (
    <div style={{ margin: '8px 0 12px' }}>
      <div className="eyebrow">Desk · {desks.length}</div>
      {desks.map((a) => (
        <div className="optrow" key={a.id}><div className="grow"><b>{a.email}</b> <span className="muted" style={{ fontSize: 12.5 }}>· {a.user_id ? 'signed up' : 'not signed up yet'}</span></div>
          <button className="btn sm" onClick={() => run(() => supabase.rpc('remove_place_desk', { p_admin: a.id }), `${a.email} removed`)}>Remove</button></div>
      ))}
      {!desks.length && <p className="muted" style={{ margin: '4px 0', fontSize: 13 }}>Nobody runs this place yet. Invite the desk by email; they sign up with it and see only this place.</p>}
      <div style={{ display: 'flex', gap: 8, marginTop: 6 }}>
        <input type="email" style={{ flex: 1, width: 'auto' }} placeholder="desk@club.ch" aria-label="Desk email" value={email} onChange={(e) => setEmail(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') invite(); }} />
        <button className="btn" onClick={invite} disabled={busy || !email.includes('@')}>Invite desk</button>
      </div>
    </div>
  );
}

function RenameSheet({ kind, id, name: init, onClose }: { kind: 'place' | 'court'; id: string; name: string; onClose: () => void }) {
  const { run } = useDesk();
  const [name, setName] = useState(init); const [busy, setBusy] = useState(false);
  const save = async () => {
    const n = name.trim(); if (busy || n.length < (kind === 'place' ? 2 : 1) || n === init) return;
    setBusy(true);
    const ok = await run(() => kind === 'place' ? supabase.rpc('rename_place', { p_place: id, p_name: n }) : supabase.rpc('rename_court', { p_court: id, p_name: n }), 'Renamed');
    setBusy(false); if (ok) onClose();
  };
  return (
    <Sheet onClose={onClose} labelledBy="rn-h">
      <SheetHead id="rn-h" eyebrow={kind === 'place' ? 'Place' : 'Court'} title={`Rename ${init}`} onClose={onClose} />
      <div className="field"><label htmlFor="rn-name">Name</label><input type="text" id="rn-name" autoFocus value={name} onChange={(e) => setName(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') save(); }} /></div>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy || name.trim() === init} onClick={save}>Save</button></div></div>
    </Sheet>
  );
}

// A court goes only when nothing is planned on it; the database refuses otherwise and the message says how many.
function RemoveCourtSheet({ id, name, onClose }: { id: string; name: string; onClose: () => void }) {
  const { d, run, today } = useDesk();
  const n = d.slots.filter((s) => s.court_id === id && s.day >= today).length + d.rentals.filter((r) => r.court_id === id && r.day >= today).length;
  const [busy, setBusy] = useState(false);
  const go = async () => { if (busy) return; setBusy(true); const ok = await run(() => supabase.rpc('remove_court', { p_court: id }), `${name} removed`); setBusy(false); if (ok) onClose(); };
  return (
    <Sheet onClose={onClose} labelledBy="rmc-h">
      <SheetHead id="rmc-h" eyebrow="Remove court" title={name} onClose={onClose} />
      <p className="muted" style={{ margin: 0 }}>{n ? `${n} upcoming session${n === 1 ? '' : 's'} or rental${n === 1 ? '' : 's'} sit on this court. Move them first.` : 'Nothing is planned on this court. Courts with past sessions are kept as history; rename those instead.'}</p>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy || n > 0} onClick={go}>Remove</button></div></div>
    </Sheet>
  );
}
