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
  const { d, run, reload } = useDesk();
  const [name, setName] = useState(''); const [busy, setBusy] = useState(false);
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
      {d.places.map((p) => <PlaceCard key={p.id} p={p} />)}
      {!d.places.length && <p className="empty">No places yet.</p>}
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
  const courts = courtsAt(d, p.id);
  const [court, setCourt] = useState(''); const [busy, setBusy] = useState(false);
  const [rename, setRename] = useState<{ kind: 'place' | 'court'; id: string; name: string } | null>(null);
  const [removing, setRemoving] = useState<{ id: string; name: string } | null>(null);
  const setHours = (o: string, c: string) => run(() => supabase.rpc('set_place_hours', { p_place: p.id, p_open: o, p_close: c }), 'Hours saved');
  const addCourt = async () => {
    const n = court.trim() || `Court ${courts.length + 1}`; if (busy) return;
    setBusy(true); if (await run(() => supabase.rpc('add_court', { p_place: p.id, p_name: n }), `${n} added`)) setCourt(''); setBusy(false);
  };
  return (
    <div className="panel">
      <h3>{p.name} <button className="btn sm" onClick={() => setRename({ kind: 'place', id: p.id, name: p.name })}>Rename</button></h3>
      <div className="row2">
        <div className="field"><label htmlFor={'op-' + p.id}>Opens</label><select id={'op-' + p.id} value={p.open_time.slice(0, 5)} onChange={(e) => setHours(e.target.value, p.close_time.slice(0, 5))}>{HOURS.map((t) => <option key={t}>{t}</option>)}</select></div>
        <div className="field"><label htmlFor={'cl-' + p.id}>Closes</label><select id={'cl-' + p.id} value={p.close_time.slice(0, 5)} onChange={(e) => setHours(p.open_time.slice(0, 5), e.target.value)}>{HOURS.map((t) => <option key={t}>{t}</option>)}</select></div>
      </div>
      <p className="muted" style={{ margin: '0 0 8px', fontSize: 13 }}>Same hours every day. New sessions and rentals must fit inside them.</p>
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
