import { useState } from 'react';
import { Link, Route, Routes } from 'react-router-dom';
import { supabase, uploadPhoto } from '../lib/supabase';
import { useApp } from '../lib/store';
import type { Coach, OptKind, Skill } from '../lib/types';
import { errMsg } from '../lib/util';
import { Appearance, PhotoPick, Pick, Stepper } from '../ui/kit';
import { AccountPanel } from '../ui/Account';

// Settings is a short menu; each entry opens its own page so nothing is crowded.
export function CoachSettings() {
  return (
    <Routes>
      <Route index element={<SettingsMenu />} />
      <Route path="profile" element={<Section title="Profile" sub="Your name, photo, account and where you coach."><ProfilePanel /><AccountPanel /><WherePanel /><Appearance /></Section>} />
      <Route path="bookings" element={<Section title="Bookings" sub="How players get and request your sessions."><BookingsPanel /></Section>} />
      <Route path="reviews" element={<Section title="Reviews" sub="The options you tap when reviewing a session."><OptionsEditor /></Section>} />
      <Route path="test" element={<Section title="Level test" sub="The skills you score and how a test runs."><TestEditor /></Section>} />
    </Routes>
  );
}

function SettingsMenu() {
  const { d } = useApp();
  const items: [string, string, string][] = [
    ['profile', 'Profile', `${d.coach.name} · account, places, appearance`],
    ['bookings', 'Bookings', 'players first, limits, off days, WhatsApp message'],
    ['reviews', 'Reviews', `${d.options.length} option${d.options.length === 1 ? '' : 's'}`],
    ['test', 'Level test', `${d.skills.length} skill${d.skills.length === 1 ? '' : 's'}`],
  ];
  return (
    <div className="set">
      <div><h2 className="h2">Settings</h2></div>
      <div className="panel">
        {items.map(([to, label, sub]) => (
          <Link key={to} to={to} className="optrow" style={{ textDecoration: 'none', color: 'inherit' }}>
            <div className="grow"><b>{label}</b><div className="muted" style={{ fontSize: 13 }}>{sub}</div></div><span className="muted" aria-hidden="true">›</span>
          </Link>
        ))}
      </div>
    </div>
  );
}

function Section({ title, sub, children }: { title: string; sub: string; children: React.ReactNode }) {
  return (
    <div className="set">
      <Link className="back" to="/settings">← Settings</Link>
      <div><h2 className="h2">{title}</h2><p className="muted sub">{sub}</p></div>
      {children}
    </div>
  );
}

function useCoachSet() {
  const { d, run } = useApp();
  const c = d.coach;
  const set = (patch: Partial<Coach>, msg = 'Saved') => run(() => supabase.from('coaches').update(patch).eq('id', c.id), msg);
  return { c, set };
}

function ProfilePanel() {
  const { toast } = useApp();
  const { c, set } = useCoachSet();
  const onPhoto = async (f: File) => {
    try { const path = await uploadPhoto(f, c.id, 'coach'); await set({ photo_path: path }, 'Photo updated'); } catch (e) { toast(errMsg(e)); }
  };
  return (
    <div className="panel"><h3>You</h3><div className="tp">
      <div style={{ display: 'flex', alignItems: 'center', gap: 16 }}><PhotoPick name={c.name} path={c.photo_path} size="lg" label="Your photo" onFile={onPhoto} />
        <div className="field" style={{ flex: 1 }}><label htmlFor="c-name">Name <span className="help">Players see this</span></label>
          <input type="text" id="c-name" defaultValue={c.name} onBlur={(e) => { const v = e.target.value.trim(); if (v.length >= 2 && v !== c.name) set({ name: v }); }} /></div></div>
    </div></div>
  );
}

function BookingsPanel() {
  const { c, set } = useCoachSet();
  return (
    <div className="panel">
      <div className="srow-set"><div><b>Players first</b><div className="muted" style={{ fontSize: 13 }}>How long app players get new slots before you post them to WhatsApp</div></div>
        <Pick options={[['12', '12 h'], ['24', '24 h'], ['48', '48 h']]} value={String(c.priority_hours)} onChange={(v) => set({ priority_hours: Number(v) })} /></div>
      <div className="srow-set"><div><b>Off-day minimum</b><div className="muted" style={{ fontSize: 13 }}>Sessions that must be requested on a day you haven't added before you can accept them. A group request counts as one.</div></div>
        <Stepper label="" value={c.off_day_min} min={1} max={20} onChange={(v) => set({ off_day_min: v })} /></div>
      <div className="srow-set"><div><b>Sessions per player per day</b><div className="muted" style={{ fontSize: 13 }}>Bookings, accepted invites and open requests all count. Your regular group sessions don't.</div></div>
        <Stepper value={c.max_day} display={c.max_day ? String(c.max_day) : 'No limit'} min={0} max={20} onChange={(v) => set({ max_day: v })} /></div>
      <div className="srow-set"><div><b>Sessions per player per week</b><div className="muted" style={{ fontSize: 13 }}>Monday to Sunday, counted the same way</div></div>
        <Stepper value={c.max_week} display={c.max_week ? String(c.max_week) : 'No limit'} min={0} max={50} onChange={(v) => set({ max_week: v })} /></div>
      <div className="srow-set"><div><b>Off-day deadline</b><div className="muted" style={{ fontSize: 13 }}>Requests lapse if the minimum isn't reached this long before the day</div></div>
        <Pick options={[['1', '1 day'], ['2', '2 days'], ['3', '3 days']]} value={String(c.cutoff_days)} onChange={(v) => set({ cutoff_days: Number(v) })} /></div>
      <div className="field" style={{ paddingTop: 12, borderTop: '1px solid var(--line)' }}><label htmlFor="wa-tpl">WhatsApp message <span className="help">{'{slots}'} becomes the list of open slots</span></label>
        <textarea id="wa-tpl" rows={4} defaultValue={c.wa_template} onBlur={(e) => { if (e.target.value !== c.wa_template) set({ wa_template: e.target.value }, 'Message saved'); }} /></div>
    </div>
  );
}

// The providers this coach works for, and their places. Adding and removing is done by each provider's desk.
function WherePanel() {
  const { d } = useApp();
  const active = d.links.filter((l) => l.status === 'active').map((l) => l.provider_id);
  const providers = d.providers.filter((p) => active.includes(p.id));
  return (
    <div className="panel"><h3>Where you coach</h3>
      {providers.map((p) => (
        <div className="optrow" key={p.id}><div className="grow"><b>{p.name}</b>
          <div className="muted" style={{ fontSize: 13 }}>{d.places.filter((x) => x.provider_id === p.id).map((x) => x.name).join(' · ') || 'No places yet'}</div></div></div>
      ))}
      {!providers.length && <p className="empty">No provider yet. The desk of a padel provider adds you with your email.</p>}
      <p className="muted" style={{ margin: '8px 0 0', fontSize: 13 }}>A provider's desk adds and removes coaches. Ask them if something is missing.</p>
    </div>
  );
}

function OptionsEditor() {
  const { d, run } = useApp();
  const [kind, setKind] = useState<OptKind>('well');
  const [label, setLabel] = useState(''); const [tip, setTip] = useState('');
  const list = d.options.filter((o) => o.kind === kind);
  const add = async () => {
    const l = label.trim(); if (!l) return;
    if (await run(() => supabase.from('review_options').insert({ coach_id: d.coach.id, kind, label: l, tip: kind === 'focus' ? tip.trim() || null : null, position: list.length }), 'Added')) { setLabel(''); setTip(''); }
  };
  return (
    <div className="panel"><h3>Review options</h3><div className="tp">
      <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>The options you tap when you review a session. You can also add new ones while reviewing.</p>
      <Pick options={[['well', 'Went well'], ['focus', 'Work on next'], ['flag', 'Notes for yourself']]} value={kind} onChange={(v) => setKind(v as OptKind)} />
      <div>{list.map((o) => (
        <div className="optrow" key={o.id}>
          <div className="grow" style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
            <input type="text" aria-label="Option" defaultValue={o.label} onBlur={(e) => { const v = e.target.value.trim(); if (v && v !== o.label) run(() => supabase.from('review_options').update({ label: v }).eq('id', o.id), 'Saved'); }} />
            {kind === 'focus' && <input type="text" aria-label="Tip for the player" placeholder="Tip for the player" defaultValue={o.tip || ''} onBlur={(e) => { if (e.target.value !== (o.tip || '')) run(() => supabase.from('review_options').update({ tip: e.target.value.trim() || null }).eq('id', o.id), 'Saved'); }} />}
          </div>
          <button className="icon-btn" aria-label={'Remove ' + o.label} onClick={() => run(() => supabase.from('review_options').delete().eq('id', o.id), 'Removed')}>×</button>
        </div>
      ))}{!list.length && <p className="empty">No options yet.</p>}</div>
      <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
        <input type="text" style={{ flex: '1 1 200px', width: 'auto' }} placeholder="New option" aria-label="New option" value={label} onChange={(e) => setLabel(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') add(); }} />
        {kind === 'focus' && <input type="text" style={{ flex: '1 1 200px', width: 'auto' }} placeholder="Tip for the player" aria-label="Tip" value={tip} onChange={(e) => setTip(e.target.value)} />}
        <button className="btn" onClick={add}>Add</button>
      </div>
    </div></div>
  );
}

function TestEditor() {
  const { d, run, toast } = useApp();
  const c = d.coach, tw = d.skills.reduce((t, s) => t + s.weight, 0);
  const upd = (s: Skill, patch: Partial<Skill>) => run(() => supabase.from('test_skills').update(patch).eq('id', s.id));
  const rename = (s: Skill, v: string) => {
    const n = v.trim();
    if (!n) { toast('A skill needs a name'); return; }
    if (n === s.name) return;
    if (d.skills.some((x) => x.id !== s.id && x.name.toLowerCase() === n.toLowerCase())) { toast('Another skill already has that name'); return; }
    run(() => supabase.rpc('rename_skill', { p_coach: c.id, p_old: s.name, p_new: n }), 'Skill renamed');
  };
  const addSkill = () => { let n = 1; while (d.skills.some((x) => x.name === 'New skill ' + n)) n++; run(() => supabase.from('test_skills').insert({ coach_id: c.id, name: 'New skill ' + n, weight: 1, position: d.skills.length })); };
  const setBand = (k: number, v: number) => {
    const B = [...c.bands], lo = B[k - 1], hi = k < 6 ? B[k + 1] : 51;
    if (!(v > lo && v < hi)) { toast(`Level ${k + 1} must start between ${lo + 1} and ${hi - 1}`); return false; }
    B[k] = v; run(() => supabase.from('coaches').update({ bands: B }).eq('id', c.id), 'Bands updated'); return true;
  };
  return (
    <div className="panel"><h3>Level test</h3><div className="tp">
      <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>{d.skills.length} skills · {tw}–{tw * 5} points. Changes apply to new tests; past results stay as they were.</p>
      {d.skills.map((s) => (
        <div className="skedit" key={s.id}>
          <div className="top">
            <input type="text" aria-label="Skill name" defaultValue={s.name} onBlur={(e) => rename(s, e.target.value)} />
            <Pick options={[['1', '×1'], ['2', '×2'], ['3', '×3']]} value={String(s.weight)} onChange={(v) => upd(s, { weight: Number(v) })} />
            {d.skills.length > 2 && <button className="icon-btn" aria-label={'Remove ' + s.name} onClick={() => run(() => supabase.from('test_skills').delete().eq('id', s.id), `${s.name} removed from the test`)}>×</button>}
          </div>
          <details open={s.descriptions.some((t) => !t)}><summary>What 1 to 5 mean</summary>
            <div className="dl">{s.descriptions.map((t, j) => (
              <label key={j}><span>{j + 1}</span><input type="text" defaultValue={t} placeholder={`Describe a ${j + 1}`} aria-label={`${s.name}, score ${j + 1}`}
                onBlur={(e) => { if (e.target.value.trim() !== t) { const ds = [...s.descriptions]; ds[j] = e.target.value.trim(); upd(s, { descriptions: ds }); } }} /></label>
            ))}</div>
          </details>
        </div>
      ))}
      <button className="btn" style={{ alignSelf: 'flex-start' }} onClick={addSkill}>+ Add skill</button>
      <div className="field"><span className="lbl">Level bands <span className="help">Lowest points for each level on the 10–50 scale. Totals are scaled to it, so the bands still hold when you add skills or change weights.</span></span>
        <div className="bands">{c.bands.map((b, k) => (
          <label key={k}>Level {k + 1}<input type="number" min={10} max={50} defaultValue={b} disabled={k === 0}
            onBlur={(e) => { const v = Number(e.target.value); if (v !== b && !setBand(k, v)) e.target.value = String(b); }} /></label>
        ))}</div>
      </div>
      <div className="srow-set" style={{ borderTop: 0, padding: 0 }}><span>Balls fed per block <span className="help">For new tests. A test keeps the number it was started with.</span></span>
        <Stepper label="" value={c.test_balls || 10} min={3} max={50} onChange={(v) => run(() => supabase.from('coaches').update({ test_balls: v }).eq('id', c.id), 'Saved')} /></div>
      <div className="srow-set" style={{ borderTop: 0, padding: 0 }}><span>Decimal added per point above a band's floor</span>
        <input type="number" step={0.01} min={0} max={1} defaultValue={c.band_step} style={{ width: 96 }} aria-label="Decimal per point"
          onBlur={(e) => { const v = Number(e.target.value); if (v >= 0 && v <= 1 && v !== c.band_step) run(() => supabase.from('coaches').update({ band_step: v }).eq('id', c.id), 'Saved'); }} /></div>
    </div></div>
  );
}
