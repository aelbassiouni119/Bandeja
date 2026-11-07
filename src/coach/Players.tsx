import { useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';
import type { Player } from '../lib/types';
import { errMsg, first, fmt, lv, rel, short } from '../lib/util';
import { assessOf, flagsOf, groupName, groupsOf, historyOf, reviewsOf, snapshot, testState } from '../lib/derive';
import { Avatar, Breakdown, Icon, LevelChart, Pick, SessCard, Sheet, SheetHead, SkillBars, Stepper, tipsOf } from '../ui/kit';
import { PendingBanner, useCoachUI } from './CoachApp';

export function PlayerList() {
  const { d, today } = useApp();
  const nav = useNavigate();
  const [q, setQ] = useState('');
  const [adding, setAdding] = useState(false);
  const list = d.players.filter((p) => !q.trim() || p.name.toLowerCase().includes(q.trim().toLowerCase())).sort((a, b) => a.name.localeCompare(b.name));
  return (
    <div className="stack-v">
      <PendingBanner />
      <div className="head-row">
        <div><h2 className="h2">Players</h2><p className="muted sub">{d.players.length} player{d.players.length === 1 ? '' : 's'}</p></div>
        <div className="tools">
          <input type="text" placeholder="Search players" aria-label="Search players" value={q} onChange={(e) => setQ(e.target.value)} />
          <button className="btn primary" onClick={() => setAdding(true)}><Icon n="plus" />Add player</button>
        </div>
      </div>
      {!d.players.length ? (
        <div className="panel"><p className="empty" style={{ marginBottom: 12 }}>No players yet. Add your first one, then send them the invite so they can sign in.</p>
          <button className="btn primary" onClick={() => setAdding(true)}><Icon n="plus" />Add player</button></div>
      ) : (
        <div className="list">
          <div className="lrow lhead" aria-hidden="true"><span>Player</span><span>Level</span><span className="hide-sm">Groups</span><span className="hide-sm">Last session</span><span /></div>
          {!list.length && <div className="lrow"><span className="muted">No player matches “{q}”.</span></div>}
          {list.map((p) => {
            const last = reviewsOf(d, p.id)[0], gs = groupsOf(d, p.id), open = d.asks.some((a) => a.player_id === p.id && a.status === 'open');
            return (
              <button className="lrow" key={p.id} onClick={() => nav('/players/' + p.id)}>
                <span className="who-c"><Avatar name={p.name} path={p.photo_path} /><span className="nm"><span className="trunc">{p.name}</span>
                  {open && <span className="dot" title="Open ask" />}
                  {!p.user_id && <span className="gtag">Not signed up</span>}
                  {testState(d, p.id, today) === 'due' && <span className="due">Re-test due</span>}</span></span>
                <span><span className="lvl">{lv(p.level)}</span></span>
                <span className="hide-sm muted trunc">{gs.length ? gs.map((g) => g.name).join(', ') : 'No group'}</span>
                <span className="hide-sm muted">{last ? rel(last.day, today) : 'No sessions yet'}</span>
                <span className="chev" aria-hidden="true">›</span>
              </button>
            );
          })}
        </div>
      )}
      {adding && <AddPlayer onClose={() => setAdding(false)} />}
    </div>
  );
}

function AddPlayer({ onClose }: { onClose: () => void }) {
  const { d, today, reload, toast, place } = useApp();
  const ui = useCoachUI(); const nav = useNavigate();
  const [name, setName] = useState(''); const [email, setEmail] = useState(''); const [level, setLevel] = useState('2');
  const myProviders = d.providers.filter((pr) => d.links.some((l) => l.provider_id === pr.id && l.status === 'active'));
  const [provider, setProvider] = useState(place?.provider_id || myProviders[0]?.id || '');
  const [groups, setGroups] = useState<string[]>([]); const [err, setErr] = useState(''); const [busy, setBusy] = useState(false);
  const [invite, setInvite] = useState<{ name: string; email: string } | null>(null);
  async function add(test: boolean) {
    const n = name.trim(), em = email.trim().toLowerCase();
    if (n.length < 2) { setErr("Enter the player's name."); return; }
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(em)) { setErr('Enter their email. They sign in with it.'); return; }
    if (d.players.some((p) => p.email === em)) { setErr('A player with that email already exists.'); return; }
    setBusy(true); setErr('');
    try {
      const { data, error } = await supabase.from('players').insert({ coach_id: d.coach.id, name: n, email: em, level: Number(level), since: today, ...(provider ? { provider_id: provider } : {}) }).select('id').single();
      if (error) throw error;
      const h = await supabase.from('level_history').insert({ coach_id: d.coach.id, player_id: data.id, day: today, level: Number(level) }); if (h.error) throw h.error;
      if (groups.length) { const g = await supabase.from('group_members').insert(groups.map((gid) => ({ group_id: gid, player_id: data.id, coach_id: d.coach.id }))); if (g.error) throw g.error; }
      await reload();
      if (test) { onClose(); nav('/players/' + data.id); ui.test(data.id, true); toast(`${first(n)} added`); }
      else setInvite({ name: n, email: em });
    } catch (e) { setErr(errMsg(e)); } finally { setBusy(false); }
  }
  if (invite) return <InviteSheet name={invite.name} email={invite.email} onClose={onClose} title={`${first(invite.name)} added`} />;
  return (
    <Sheet onClose={onClose} labelledBy="ap-h">
      <SheetHead id="ap-h" title="Add player" onClose={onClose} />
      <div className="field"><label htmlFor="a-name">Name</label><input type="text" id="a-name" placeholder="First and last name" value={name} onChange={(e) => setName(e.target.value)} autoFocus /></div>
      <div className="field"><label htmlFor="a-email">Email <span className="help">They create their account with this address</span></label><input type="email" id="a-email" placeholder="name@example.com" value={email} onChange={(e) => setEmail(e.target.value)} /></div>
      <div className="field"><label htmlFor="a-lvl">Starting level <span className="help">Only used if you skip the level test</span></label>
        <select id="a-lvl" value={level} onChange={(e) => setLevel(e.target.value)}>{[1, 1.5, 2, 2.5, 3, 3.5, 4, 4.5, 5, 5.5, 6].map((v) => <option key={v} value={v}>{lv(v)}</option>)}</select></div>
      {myProviders.length > 1 && <div className="field"><label htmlFor="a-prov">Provider <span className="help">Where they book: only this provider's places</span></label>
        <select id="a-prov" value={provider} onChange={(e) => setProvider(e.target.value)}>{myProviders.map((pr) => <option key={pr.id} value={pr.id}>{pr.name}</option>)}</select></div>}
      {d.groups.length > 0 && <div className="field"><span className="lbl">Groups <span className="help">Optional</span></span>
        <Pick options={d.groups.map((g) => [g.id, g.name] as [string, string])} value={groups} onChange={(g) => setGroups(groups.includes(g) ? groups.filter((x) => x !== g) : [...groups, g])} /></div>}
      {err && <p className="err">{err}</p>}
      <div className="sheet-foot"><button className="btn" onClick={onClose}>Cancel</button>
        <div className="r"><button className="btn" disabled={busy} onClick={() => add(false)}>Add without test</button><button className="btn primary" disabled={busy} onClick={() => add(true)}>Add &amp; start level test</button></div></div>
    </Sheet>
  );
}

// which provider the player books at; shown when the coach works for more than one
function ProviderLine({ p }: { p: Player }) {
  const { d, run } = useApp();
  const mine = d.providers.filter((pr) => d.links.some((l) => l.provider_id === pr.id && l.status === 'active'));
  const gone = !!p.provider_id && !mine.some((pr) => pr.id === p.provider_id);   // the coach left that provider
  if (mine.length < 2 && p.provider_id && !gone) return null;
  if (!mine.length) return null;
  return (
    <div className="muted" style={{ fontSize: 13, marginTop: 4 }}>Books at{' '}
      <select aria-label="Provider" value={p.provider_id || ''} onChange={(e) => run(() => supabase.from('players').update({ provider_id: e.target.value || null }).eq('id', p.id), 'Saved')}>
        {(!p.provider_id || gone) && <option value={p.provider_id || ''}>{gone ? 'a provider you left · pick a new one' : 'pick a provider'}</option>}
        {mine.map((pr) => <option key={pr.id} value={pr.id}>{pr.name}</option>)}
      </select>
    </div>
  );
}

export function inviteText(name: string, email: string, coach: string) {
  return `Hi ${first(name)}! I've added you to Bandeja, where you'll find your session reviews, level and bookings with me.\n\n1. Open ${window.location.origin}\n2. Tap "Create an account" and use ${email}\n3. On your phone, add it to your home screen (Share → Add to Home Screen on iPhone, menu → Install app on Android).\n\n${coach}`;
}
export function coachInviteText(name: string, email: string, by: string) {
  return `Hi ${first(name)}! I've added you as a coach on Bandeja. You get your own calendar, players and session reviews.\n\n1. Open ${window.location.origin}\n2. Tap "Create an account" and use ${email}\n3. Add your players from the Players tab.\n\n${by}`;
}
export function InviteSheet({ name, email, onClose, title, text: given }: { name: string; email: string; onClose: () => void; title?: string; text?: string }) {
  const { d, toast } = useApp();
  const text = given !== undefined ? given : inviteText(name, email, first(d.coach.name));
  const copy = () => { navigator.clipboard?.writeText(text).then(() => toast('Copied. Paste it into WhatsApp or a text.'), () => toast('Select the text and copy it')); };
  return (
    <Sheet onClose={onClose} labelledBy="inv-h">
      <SheetHead id="inv-h" title={title || `Invite ${first(name)}`} onClose={onClose} />
      <p className="muted" style={{ margin: 0, fontSize: 14 }}>Send {first(name)} this message. They create their account with <b>{email}</b>, and their profile connects automatically.</p>
      <div className="field"><label htmlFor="inv-t">Invite message</label><textarea id="inv-t" rows={9} readOnly value={text} onFocus={(e) => e.currentTarget.select()} /></div>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Done</button><button className="btn primary" onClick={copy}>Copy message</button></div></div>
    </Sheet>
  );
}

export function PlayerPage() {
  const { id } = useParams();
  const { d, today, run, toast, reload } = useApp();
  const ui = useCoachUI(); const nav = useNavigate();
  const [inviting, setInviting] = useState(false);
  const [confirmDel, setConfirmDel] = useState(false);
  const p = d.players.find((x) => x.id === id);
  if (!p) return <div className="stack-v"><Link className="back" to="/players">← All players</Link><p className="empty">This player doesn't exist anymore.</p></div>;
  const rv = reviewsOf(d, p.id), as = assessOf(d, p.id), la = as[0], st = testState(d, p.id, today), gs = groupsOf(d, p.id);
  const asks = d.asks.filter((a) => a.player_id === p.id && a.status === 'open');
  const tips = tipsOf(d.options);
  const setLevel = (v: number) => run(async () => {
    const a = await supabase.from('players').update({ level: v }).eq('id', p.id); if (a.error) return a;
    return supabase.from('level_history').upsert({ coach_id: d.coach.id, player_id: p.id, day: today, level: v }, { onConflict: 'player_id,day' });
  });
  const saveField = (field: 'name' | 'email' | 'phone', v: string) => {
    const val = field === 'email' ? v.trim().toLowerCase() : v.trim();
    if (field === 'name' && val.length < 2) { toast('Enter a name'); return; }
    if (field === 'email' && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(val)) { toast("That email doesn't look right"); return; }
    if (val === (p[field] || '')) return;
    run(() => supabase.from('players').update({ [field]: val || null }).eq('id', p.id), 'Saved');
  };
  return (
    <section className="detail">
      <Link className="back" to="/players">← All players</Link>
      <div className="phead">
        <Avatar name={p.name} path={p.photo_path} size="lg" />
        <div className="who"><h2>{p.name}</h2>{p.own_name && p.own_name !== p.name && <div className="muted">Goes by {p.own_name}</div>}<div className="muted">Training since {short(p.since)} · {rv.length} session{rv.length === 1 ? '' : 's'} reviewed{p.added_by_desk ? ' · added by the desk' : ''}</div>
          {gs.length > 0 && <div className="gchips">{gs.map((g) => <span className="gtag" key={g.id}>{g.name}</span>)}</div>}
          <ProviderLine p={p} /></div>
        <Stepper label="Level" value={p.level} display={lv(p.level)} min={1} max={7} step={0.1} onChange={setLevel} />
        <button className="btn primary" onClick={() => ui.review({ pids: [p.id] })}>Review session</button>
      </div>
      {!p.user_id && (
        <div className="banner" style={{ background: 'var(--surface)', borderColor: 'var(--line-2)' }}>
          <div className="b-body"><b>{first(p.name)} hasn't signed up yet</b><div className="muted" style={{ fontSize: 13.5 }}>Send the invite. They create their account with {p.email}.</div></div>
          <button className="btn primary" onClick={() => setInviting(true)}>Send invite</button>
        </div>
      )}
      {asks.length > 0 && <div className="panel"><h3>Asked for <span className="pill open">{asks.length} open</span></h3>
        {asks.map((a) => <div className="req" key={a.id}><div className="body">“{a.text}”<div className="muted" style={{ fontSize: 12.5, marginTop: 4 }}>{rel(a.created_at.slice(0, 10), today)}</div>
          <div className="acts"><button className="btn sm" onClick={() => run(() => supabase.from('asks').update({ status: 'planned' }).eq('id', a.id), 'Marked as planned')}>Mark as planned</button></div></div></div>)}
      </div>}
      <div className="panel"><h3>Level test {st === 'due' && la && <span className="due">Re-test due · last one {rel(la.day, today)}</span>}</h3>
        <div className="tp">
          {la ? <>
            <div className="trow"><div><div className="tbig num">{lv(la.level)}</div><div className="muted" style={{ fontSize: 13 }}>{la.total}/{la.max_total} points · {fmt(la.day)}{la.weak ? ` · weakest link (${la.weak}) −0.5` : ''}</div></div>
              <button className={'btn' + (st === 'due' ? ' primary' : '')} onClick={() => ui.test(p.id)}>New level test</button></div>
            <Breakdown scores={la.scores} weights={la.weights} coach />
            {as.length > 1 && <div className="blk"><span className="eyebrow">Earlier tests</span>{as.slice(1).map((a) => <div className="muted" style={{ fontSize: 13.5 }} key={a.id}>{fmt(a.day)} · {a.total}/{a.max_total} · level {lv(a.level)}</div>)}</div>}
          </> : <div className="trow"><p className="empty" style={{ flex: 1, minWidth: 200 }}>No level test yet. Run it in the first session to set a starting level and skill scores.</p><button className="btn primary" onClick={() => ui.test(p.id)}>Start level test</button></div>}
        </div>
      </div>
      <div className="grid2">
        <div className="panel"><h3>Skills <span className="muted" style={{ fontSize: 11, fontWeight: 500 }}>Latest rating</span></h3><SkillBars rows={snapshot(d, p.id)} empty="No skills rated yet. Ratings appear after the first review or level test." /></div>
        <div className="panel"><h3>Level progress</h3><LevelChart hist={historyOf(d, p.id)} /></div>
      </div>
      <div className="panel"><h3>Session reviews</h3><div className="timeline">
        {rv.length ? rv.map((r) => <SessCard key={r.id} r={r} coach focusTips={tips} groupName={groupName(d, r.group_id)} flags={flagsOf(d, r.id)} today={today} />)
          : <p className="empty">No sessions yet. Tap “Review session” after the first training.</p>}
      </div></div>
      <div className="panel"><h3>Details</h3><div className="tp">
        <div className="acct">
          <div className="field"><label htmlFor="pd-name">Name</label><input type="text" id="pd-name" defaultValue={p.name} onBlur={(e) => saveField('name', e.target.value)} /></div>
          <div className="field"><label htmlFor="pd-email">Email <span className="help">{p.user_id ? 'Signed up' : 'Not signed up yet'}</span></label><input type="email" id="pd-email" defaultValue={p.email} disabled={!!p.user_id} onBlur={(e) => saveField('email', e.target.value)} /></div>
        </div>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          {!p.user_id && <button className="btn" onClick={() => setInviting(true)}>Copy invite message</button>}
          {!confirmDel ? <button className="btn" onClick={() => setConfirmDel(true)}>Remove player</button> : <>
            <span className="muted" style={{ alignSelf: 'center', fontSize: 13.5 }}>Remove {first(p.name)} and all their reviews and tests?</span>
            <button className="btn primary" onClick={async () => { const ok = await run(() => supabase.from('players').delete().eq('id', p.id), `${first(p.name)} removed`); if (ok) { nav('/players'); reload(); } }}>Yes, remove</button>
            <button className="btn" onClick={() => setConfirmDel(false)}>Keep</button></>}
        </div>
      </div></div>
      {inviting && <InviteSheet name={p.name} email={p.email} onClose={() => setInviting(false)} />}
    </section>
  );
}
