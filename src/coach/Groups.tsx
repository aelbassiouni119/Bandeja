import { useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';
import { errMsg, fmt, lv, rel } from '../lib/util';
import { membersOf } from '../lib/derive';
import { Avatar, Icon, Sheet, SheetHead } from '../ui/kit';
import { PendingBanner, useCoachUI } from './CoachApp';

export function GroupList() {
  const { d, today } = useApp();
  const nav = useNavigate();
  const [edit, setEdit] = useState<string | 'new' | null>(null);
  const lastOf = (gid: string) => d.reviews.filter((r) => r.group_id === gid).map((r) => r.day).sort().pop();
  return (
    <div className="stack-v">
      <PendingBanner />
      <div className="head-row">
        <div><h2 className="h2">Groups</h2><p className="muted sub">A group session lands in every member's feed. You review each player one by one.</p></div>
        <div className="tools"><button className="btn primary" onClick={() => setEdit('new')}><Icon n="plus" />New group</button></div>
      </div>
      {!d.groups.length ? <div className="panel"><p className="empty">No groups yet. Create one for each regular group session, like "Tuesday Intermediates".</p></div> : (
        <div className="gcards">{d.groups.map((g) => {
          const mem = membersOf(d, g.id), last = lastOf(g.id);
          return (
            <button className="gcard" key={g.id} onClick={() => nav('/groups/' + g.id)}>
              <span className="g-name">{g.name}</span>
              <span className="avs">{mem.map((pid) => { const p = d.players.find((x) => x.id === pid); return p ? <Avatar key={pid} name={p.name} path={p.photo_path} /> : null; })}</span>
              <span className="muted" style={{ fontSize: 13.5 }}>{mem.length} player{mem.length === 1 ? '' : 's'} · {last ? 'last session ' + rel(last, today) : 'no sessions yet'}</span>
            </button>
          );
        })}</div>
      )}
      {edit && <GroupSheet id={edit === 'new' ? null : edit} onClose={() => setEdit(null)} onCreated={(id) => nav('/groups/' + id)} />}
    </div>
  );
}

export function GroupPage() {
  const { id } = useParams();
  const { d, today } = useApp();
  const ui = useCoachUI();
  const [edit, setEdit] = useState(false);
  const g = d.groups.find((x) => x.id === id);
  if (!g) return <div className="stack-v"><Link className="back" to="/groups">← All groups</Link><p className="empty">This group doesn't exist anymore.</p></div>;
  const mem = membersOf(d, g.id);
  const dates = [...new Set(d.reviews.filter((r) => r.group_id === g.id).map((r) => r.day))].sort().reverse();
  return (
    <section className="detail">
      <Link className="back" to="/groups">← All groups</Link>
      <div className="phead">
        <div className="who"><h2>{g.name}</h2><div className="muted">{mem.length} player{mem.length === 1 ? '' : 's'}</div></div>
        <button className="btn" onClick={() => setEdit(true)}>Edit group</button>
        <button className="btn primary" onClick={() => ui.review({ pids: mem, groupId: g.id })} disabled={!mem.length}>Review session</button>
      </div>
      <div className="grid2">
        <div className="panel"><h3>Players</h3><div className="mlist">
          {mem.length ? mem.map((pid) => { const p = d.players.find((x) => x.id === pid); if (!p) return null; return (
            <Link className="mrow" key={pid} to={'/players/' + pid} style={{ color: 'inherit', textDecoration: 'none' }}><Avatar name={p.name} path={p.photo_path} /><span className="nm">{p.name}</span><span className="lvl">{lv(p.level)}</span><span className="chev" aria-hidden="true">›</span></Link>
          ); }) : <p className="empty">No players yet. Use “Edit group” to add some.</p>}
        </div></div>
        <div className="panel"><h3>Past sessions</h3>
          {dates.length ? dates.map((day) => { const rs = d.reviews.filter((r) => r.group_id === g.id && r.day === day); return (
            <div className="gsess" key={day}><div><b>{fmt(day)}</b><div className="muted" style={{ fontSize: 13 }}>{rs.length} reviewed · {rel(day, today)}</div></div>
              <span className="avs">{rs.map((r) => { const p = d.players.find((x) => x.id === r.player_id); return p ? <Avatar key={r.id} name={p.name} path={p.photo_path} /> : null; })}</span></div>
          ); }) : <p className="empty">No group sessions reviewed yet.</p>}
        </div>
      </div>
      {edit && <GroupSheet id={g.id} onClose={() => setEdit(false)} />}
    </section>
  );
}

function GroupSheet({ id, onClose, onCreated }: { id: string | null; onClose: () => void; onCreated?: (id: string) => void }) {
  const { d, reload, toast } = useApp();
  const nav = useNavigate();
  const g = id ? d.groups.find((x) => x.id === id) : undefined;
  const [name, setName] = useState(g?.name || '');
  const [mem, setMem] = useState<string[]>(g ? membersOf(d, g.id) : []);
  const [err, setErr] = useState(''); const [busy, setBusy] = useState(false); const [confirmDel, setConfirmDel] = useState(false);
  async function save() {
    if (!name.trim()) { setErr('Give the group a name.'); return; }
    setBusy(true); setErr('');
    try {
      let gid = g?.id;
      if (gid) { const u = await supabase.from('groups').update({ name: name.trim() }).eq('id', gid); if (u.error) throw u.error; }
      else { const { data, error } = await supabase.from('groups').insert({ coach_id: d.coach.id, name: name.trim() }).select('id').single(); if (error) throw error; gid = data.id; }
      const before = g ? membersOf(d, g.id) : [];
      const add = mem.filter((x) => !before.includes(x)), del = before.filter((x) => !mem.includes(x));
      if (add.length) { const a = await supabase.from('group_members').insert(add.map((pid) => ({ group_id: gid, player_id: pid, coach_id: d.coach.id }))); if (a.error) throw a.error; }
      if (del.length) { const r = await supabase.from('group_members').delete().eq('group_id', gid!).in('player_id', del); if (r.error) throw r.error; }
      await reload(); onClose(); toast(g ? 'Group saved' : 'Group created'); if (!g && onCreated) onCreated(gid!);
    } catch (e) { setErr(errMsg(e)); } finally { setBusy(false); }
  }
  async function remove() {
    const { error } = await supabase.from('groups').delete().eq('id', g!.id);
    if (error) { setErr(errMsg(error)); return; }
    await reload(); onClose(); nav('/groups'); toast('Group deleted');
  }
  return (
    <Sheet onClose={onClose} labelledBy="g-h">
      <SheetHead id="g-h" title={g ? 'Edit group' : 'New group'} onClose={onClose} />
      <div className="field"><label htmlFor="g-name">Group name</label><input type="text" id="g-name" placeholder="e.g. Tuesday Intermediates" value={name} onChange={(e) => setName(e.target.value)} autoFocus /></div>
      <div className="field"><span className="lbl">Players <span className="help">Tap to add or remove</span></span>
        {d.players.length ? <div className="pick">{[...d.players].sort((a, b) => a.name.localeCompare(b.name)).map((p) => (
          <button key={p.id} type="button" aria-pressed={mem.includes(p.id)} onClick={() => setMem(mem.includes(p.id) ? mem.filter((x) => x !== p.id) : [...mem, p.id])}><Avatar name={p.name} path={p.photo_path} />{p.name}</button>
        ))}</div> : <p className="empty">Add players first.</p>}
      </div>
      {err && <p className="err">{err}</p>}
      <div className="sheet-foot">
        {g && (!confirmDel ? <button className="btn" onClick={() => setConfirmDel(true)}>Delete group</button>
          : <button className="btn primary" onClick={remove}>Yes, delete it</button>)}
        <div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy} onClick={save}>{g ? 'Save group' : 'Create group'}</button></div>
      </div>
    </Sheet>
  );
}
