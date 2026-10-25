import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';
import type { OptKind, Slot } from '../lib/types';
import { addDays, errMsg, first, fmt, lv, MOODS, RATING } from '../lib/util';
import { Avatar, Pick, Sheet, SheetHead, Stepper } from '../ui/kit';
import { nameOf, photoOf } from '../lib/derive';

export type ReviewQueue = { pids: string[]; slot?: Slot; groupId?: string | null };
type Draft = { mood: string; ratings: Record<string, number>; well: string[]; work: string[]; flags: string[]; level: number };

// Tap-only review. For a group it steps through every player, one after the other.
export function ReviewFlow({ queue, onClose, onFinished }: { queue: ReviewQueue; onClose: () => void; onFinished?: () => void }) {
  const { d, today, toast, reload } = useApp();
  const [i, setI] = useState(0);
  const [day, setDay] = useState(queue.slot?.day || today);
  const [dur, setDur] = useState(String(queue.slot?.duration || d.coach.slot_len));
  const pid = queue.pids[i], p = d.players.find((x) => x.id === pid);
  const fresh = (): Draft => ({ mood: '', ratings: {}, well: [], work: [], flags: [], level: d.players.find((x) => x.id === queue.pids[i])?.level || 2 });
  const [dr, setDr] = useState<Draft>(fresh);
  const [adding, setAdding] = useState<OptKind | null>(null);
  const [newLabel, setNewLabel] = useState(''); const [newTip, setNewTip] = useState('');
  const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const [saved, setSaved] = useState(0); const [skipped, setSkipped] = useState(0);
  const multi = queue.pids.length > 1, last = i === queue.pids.length - 1;
  const groupName = queue.groupId ? d.groups.find((g) => g.id === queue.groupId)?.name : undefined;
  if (!p) return null;
  const fn = first(p.name);
  const opts = (k: OptKind) => d.options.filter((o) => o.kind === k).map((o) => [o.label, o.label] as [string, string]);
  const toggle = (k: 'well' | 'work' | 'flags', v: string) => setDr((x) => {
    const arr = x[k].includes(v) ? x[k].filter((y) => y !== v) : [...x[k], v];
    if (k === 'work' && arr.length > 3) { toast('Pick up to 3 focus areas'); return x; }
    return { ...x, [k]: arr };
  });
  const kindToKey: Record<OptKind, 'well' | 'work' | 'flags'> = { well: 'well', focus: 'work', flag: 'flags' };

  async function addOwn(kind: OptKind) {
    const label = newLabel.trim(); if (!label) return;
    const exists = d.options.some((o) => o.kind === kind && o.label.toLowerCase() === label.toLowerCase());
    if (!exists) {
      const { error } = await supabase.from('review_options').insert({ coach_id: d.coach.id, kind, label, tip: kind === 'focus' ? newTip.trim() || null : null, position: 100 + d.options.length });
      if (error) { toast(errMsg(error)); return; }
      await reload();
    }
    toggle(kindToKey[kind], label);
    setAdding(null); setNewLabel(''); setNewTip('');
  }

  function next(msg: string) {
    if (!last) { setI(i + 1); setDr(() => ({ mood: '', ratings: {}, well: [], work: [], flags: [], level: d.players.find((x) => x.id === queue.pids[i + 1])?.level || 2 })); setErr(''); toast(msg); document.querySelector('.sheet')?.scrollTo({ top: 0 }); return; }
    onFinished?.(); onClose(); reload();
    toast(multi ? `Group review done · ${saved + (msg.endsWith('saved') ? 1 : 0)} reviewed${skipped + (msg.endsWith('skipped') ? 1 : 0) ? `, ${skipped + (msg.endsWith('skipped') ? 1 : 0)} skipped` : ''}` : 'Review saved');
  }
  async function save() {
    if (!dr.mood) { setErr('Pick how the session went to save the review.'); return; }
    setBusy(true); setErr('');
    try {
      const ratings = Object.fromEntries(Object.entries(dr.ratings).filter(([, v]) => v));
      const { data, error } = await supabase.from('reviews').insert({
        coach_id: d.coach.id, player_id: p!.id, slot_id: queue.slot?.id || null, group_id: queue.groupId || null,
        day, duration: Number(dur), mood: dr.mood, ratings, went_well: dr.well, work_on: dr.work,
      }).select('id').single();
      if (error) throw error;
      if (dr.flags.length) { const r = await supabase.from('review_private').insert({ review_id: data.id, coach_id: d.coach.id, flags: dr.flags }); if (r.error) throw r.error; }
      if (dr.level !== p!.level) {
        const a = await supabase.from('players').update({ level: dr.level }).eq('id', p!.id); if (a.error) throw a.error;
        const b = await supabase.from('level_history').upsert({ coach_id: d.coach.id, player_id: p!.id, day, level: dr.level }, { onConflict: 'player_id,day' }); if (b.error) throw b.error;
      }
      setSaved((s) => s + 1);
      next(`${fn} saved`);
    } catch (e) { setErr(errMsg(e)); } finally { setBusy(false); }
  }

  const addRow = (kind: OptKind) => adding === kind ? (
    <span className="addrow">
      <input type="text" autoFocus aria-label="Your own option" placeholder={kind === 'focus' ? 'Focus area, e.g. Faster recovery after the lob' : kind === 'well' ? 'e.g. Great attitude after losing a point' : 'e.g. Check shoulder next time'}
        value={newLabel} onChange={(e) => setNewLabel(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); addOwn(kind); } }} />
      {kind === 'focus' && <input type="text" aria-label="Tip for the player" placeholder="Tip for the player (optional)" value={newTip} onChange={(e) => setNewTip(e.target.value)} />}
      <button type="button" className="btn sm primary" onClick={() => addOwn(kind)}>Add</button>
      <button type="button" className="btn sm" onClick={() => { setAdding(null); setNewLabel(''); }}>Cancel</button>
    </span>
  ) : <button type="button" className="add" style={{ borderStyle: 'dashed' }} onClick={() => { setAdding(kind); setNewLabel(''); setNewTip(''); }}>+ Add your own</button>;

  const optPick = (kind: OptKind, cls = '') => {
    const key = kindToKey[kind];
    return (
      <div className={'pick ' + cls}>
        {opts(kind).map(([v, l]) => <button key={v} type="button" aria-pressed={dr[key].includes(v)} onClick={() => toggle(key, v)}>{l}</button>)}
        {addRow(kind)}
      </div>
    );
  };

  return (
    <Sheet onClose={onClose} labelledBy="rv-h">
      <SheetHead id="rv-h" title={p.name} onClose={onClose} avatar={<Avatar name={p.name} path={photoOf(d, p.id)} />}
        eyebrow={groupName ? `${groupName} · player ${i + 1} of ${queue.pids.length}` : 'Session review'} />
      {multi && <div className="prog" aria-hidden="true">{queue.pids.map((x, k) => <i key={x} className={k < i ? 'done' : k === i ? 'cur' : ''} title={nameOf(d, x)} />)}</div>}
      {queue.slot || i > 0 ? <p className="sameas">{fmt(day)} · {dur} min{multi && i > 0 ? ', same session as the group' : ''}</p> : (
        <div className="row2">
          <div className="field"><span className="lbl">When</span><Pick options={[[today, 'Today'], [addDays(today, -1), 'Yesterday'], [addDays(today, -2), '2 days ago']]} value={day} onChange={setDay} /></div>
          <div className="field"><span className="lbl">Length</span><Pick options={[['60', '60 min'], ['90', '90 min'], ['120', '120 min']]} value={dur} onChange={setDur} /></div>
        </div>
      )}
      <div className="field"><span className="lbl">How did it go?</span><Pick options={MOODS} value={dr.mood} onChange={(v) => setDr({ ...dr, mood: v })} /></div>
      <div className="field"><span className="lbl">Skills trained <span className="help">Tap a rating. Unrated skills stay hidden from {fn}.</span></span>
        <div className="rater">
          {d.skills.map((s) => {
            const cur = dr.ratings[s.name] || 0;
            return (
              <div className="rrow" key={s.id}><span>{s.name}</span>
                <span className="rbtns">{[1, 2, 3, 4, 5].map((n) => (
                  <button key={n} type="button" aria-label={`${s.name} ${n}, ${RATING[n]}`} className={n === cur ? 'on' : n < cur ? 'fill' : ''}
                    onClick={() => setDr({ ...dr, ratings: { ...dr.ratings, [s.name]: cur === n ? 0 : n } })}>{n}</button>
                ))}</span>
              </div>
            );
          })}
        </div>
        <div className="scale-key"><span>1 Learning</span><span>3 Solid</span><span>5 Weapon</span></div>
      </div>
      <div className="field"><span className="lbl">What went well <span className="help">Pick any. {fn} sees these.</span></span>{optPick('well')}</div>
      <div className="field"><span className="lbl">Work on next <span className="help">Up to 3. Each one comes with a tip for {fn}.</span></span>{optPick('focus')}</div>
      <div className="field"><span className="lbl">Level after this session</span><div style={{ alignSelf: 'flex-start' }}><Stepper value={dr.level} display={lv(dr.level)} min={1} max={7} step={0.1} onChange={(v) => setDr({ ...dr, level: v })} /></div></div>
      <div className="field"><span className="lbl">Notes for yourself <span className="help">Only you see these. Never shown to {fn}.</span></span>{optPick('flag', 'flag')}</div>
      {err && <p className="err">{err}</p>}
      <div className="sheet-foot">
        {multi && <button type="button" className="btn" onClick={() => { setSkipped((s) => s + 1); next(`${fn} skipped`); }}>Skip, wasn't there</button>}
        <div className="r">
          <button type="button" className="btn" onClick={() => { onClose(); if (saved) reload(); }}>{multi ? 'Finish later' : 'Cancel'}</button>
          <button type="button" className="btn primary" disabled={busy} onClick={save}>{multi && !last ? 'Save & next player →' : 'Save review'}</button>
        </div>
      </div>
    </Sheet>
  );
}
