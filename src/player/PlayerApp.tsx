import { useEffect, useState } from 'react';
import { Link, Navigate, Route, Routes } from 'react-router-dom';
import { supabase, uploadPhoto } from '../lib/supabase';
import { TournamentsPage } from '../shared/Tournaments';
import { useApp } from '../lib/store';
import type { Data, Player } from '../lib/types';
import { addDays, errMsg, first, fmt, hm, lv, rel, short } from '../lib/util';
import { assessOf, courtName, groupName, historyOf, nameOf, photoOf, reviewsOf, snapshot, unreadCount, upcomingFor } from '../lib/derive';
import { Appearance, Avatar, Breakdown, LevelChart, PhotoPick, SessCard, SkillBars, Switch, tipsOf } from '../ui/kit';
import { Shell } from '../ui/Shell';
import { AccountPanel } from '../ui/Account';
import { BookPage, InvitesPanel } from './Book';

export function PlayerApp() {
  const { d } = useApp();
  const me = d.me!;
  return (
    <Shell section="Player" me={{ name: me.name, photo: me.photo_path, sub: 'Coach: ' + first(d.coach.name), to: '/settings' }} nav={[
      { to: '/home', label: 'Home', icon: 'home', badge: unreadCount(d), alert: true },
      { to: '/book', label: 'Book', icon: 'calendar' },
      { to: '/reviews', label: 'Reviews', icon: 'reviews' },
      { to: '/tournaments', label: 'Tournaments', icon: 'trophy' },
      { to: '/settings', label: 'Settings', icon: 'settings' },
    ]}>
      <Routes>
        <Route path="/home" element={<Home />} />
        <Route path="/book" element={<BookPage />} />
        <Route path="/reviews" element={<Reviews />} />
        <Route path="/tournaments" element={<TournamentsPage />} />
        <Route path="/settings/*" element={<PlayerSettings />} />
        <Route path="*" element={<Navigate to="/home" replace />} />
      </Routes>
    </Shell>
  );
}

export const usePhoto = () => {
  const { d, run, toast } = useApp();
  return async (f: File) => {
    try { const path = await uploadPhoto(f, d.coach.id, d.me!.id); await run(() => supabase.from('players').update({ photo_path: path }).eq('id', d.me!.id), 'Photo updated'); }
    catch (e) { toast(errMsg(e)); }
  };
};

// In-app updates: confirmations, filled slots, invites. Written by the booking functions in the database.
function NotificationsPanel() {
  const { d, today, reload } = useApp();
  // updates are news, not history: shown for two days, then they go
  const list = d.notifications.filter((n) => n.created_at.slice(0, 10) >= addDays(today, -2)).slice(0, 12);
  // opening Home counts as seeing the updates: mark them read, but keep them highlighted during this visit
  const [seen] = useState(() => new Set(d.notifications.filter((n) => !n.read_at).map((n) => n.id)));
  useEffect(() => {
    const ids = d.notifications.filter((n) => !n.read_at).map((n) => n.id);
    if (!ids.length) return;
    supabase.from('notifications').update({ read_at: new Date().toISOString() }).in('id', ids).then(({ error }) => { if (!error) reload(); });
  }, [d.notifications, reload]);
  if (!list.length) return null;
  return (
    <div className="panel"><h3>Updates</h3>
      {list.map((n) => (
        <div className={'req' + (seen.has(n.id) ? ' unread' : '')} key={n.id}><div className="body">
          <span className="muted" style={{ fontSize: 12.5 }}>{rel(n.created_at.slice(0, 10), today)}</span>
          <div>{n.text}</div>
        </div></div>
      ))}
    </div>
  );
}

function Home() {
  const { d, today, nowKey, run } = useApp();
  const me = d.me!, rv = reviewsOf(d, me.id), last = rv[0], hist = historyOf(d, me.id), la = assessOf(d, me.id)[0];
  const delta = hist.length ? me.level - hist[0][1] : 0, nx = upcomingFor(d, me.id, nowKey)[0], tips = tipsOf(d.options);
  const myAsks = d.asks.filter((a) => a.player_id === me.id).sort((a, b) => b.created_at.localeCompare(a.created_at)).slice(0, 5);
  const [ask, setAsk] = useState('');
  const onPhoto = usePhoto();
  const send = async () => { if (!ask.trim()) return; if (await run(() => supabase.from('asks').insert({ coach_id: d.coach.id, player_id: me.id, text: ask.trim() }), 'Sent to your coach')) setAsk(''); };
  return (
    <>
      <section className="hero">
        <div className="who-h"><PhotoPick name={me.name} path={me.photo_path} size="xl" label="Your profile photo" onFile={onPhoto} />
          <div><span className="eyebrow">Welcome back</span><h1>Hi {first(me.name)}</h1><div className="sub">{rv.length} session{rv.length === 1 ? '' : 's'} with {first(d.coach.name)} since {short(me.since)}</div></div></div>
        <div className="level"><div className="eyebrow">Your level</div><div className="v">{lv(me.level)}</div>{delta !== 0 && <span className="delta">{delta > 0 ? '+' : ''}{lv(delta)} since you started</span>}</div>
      </section>
      <div className="pgrid">
        <div className="col">
          <NotificationsPanel />
          <InvitesPanel />
          <div className="panel"><h3>Your focus for next session</h3>
            {last && last.work_on.length ? <>
              <div className="hintlist">{last.work_on.map((w) => <div className="hint" key={w}><b>{w}</b>{tips[w] || ''}</div>)}</div>
              <p className="muted" style={{ margin: '10px 0 0', fontSize: 13 }}>From your coach, after your session on {fmt(last.day)}</p>
            </> : <p className="empty">Your coach hasn't set a focus yet.</p>}
          </div>
          {last && <div className="panel"><h3>Latest session <Link className="btn sm" to="/reviews">All reviews</Link></h3>
            <SessCard r={last} coach={false} focusTips={tips} groupName={groupName(d, last.group_id)} today={today} /></div>}
        </div>
        <div className="col">
          <div className="panel soon">
            <span className="ic" aria-hidden="true"><svg width="20" height="20" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.6"><rect x="3" y="4" width="14" height="13" rx="2" /><path d="M3 8h14M7 2.5v3M13 2.5v3" /></svg></span>
            <div style={{ flex: 1 }}><b>Next session</b><div className="muted" style={{ fontSize: 13.5 }}>{nx ? `${fmt(nx.day)}, ${hm(nx.start_time)} · ${nx.kind === 'group' ? groupName(d, nx.group_id) || 'Group' : 'Private'}${courtName(d, nx.court_id) ? ' · ' + courtName(d, nx.court_id) : ''}` : 'Nothing booked yet'}</div></div>
            <Link className="btn sm" to="/book">{nx ? 'All sessions' : 'Book'}</Link>
          </div>
          <div className="panel"><h3>Ask your coach</h3>
            <div className="field"><label htmlFor="ask">What do you want to get better at?</label><textarea id="ask" placeholder="e.g. I lose a lot of points at the net when they lob me" value={ask} onChange={(e) => setAsk(e.target.value)} /></div>
            <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 10 }}><button className="btn primary" disabled={!ask.trim()} onClick={send}>Send to coach</button></div>
            {myAsks.length > 0 && <div style={{ marginTop: 14 }}>{myAsks.map((a) => (
              <div className="req" key={a.id}><div className="body"><div style={{ display: 'flex', justifyContent: 'space-between', gap: 8 }}><span className="muted" style={{ fontSize: 12.5 }}>{rel(a.created_at.slice(0, 10), today)}</span><span className={'pill ' + a.status}>{a.status === 'open' ? 'Sent' : 'Planned'}</span></div><div style={{ marginTop: 3, fontSize: 14 }}>{a.text}</div></div></div>
            ))}</div>}
          </div>
          {la && <div className="panel"><h3>Level test <span className="muted" style={{ fontSize: 11, fontWeight: 500 }}>{short(la.day)}</span></h3>
            <div className="tp"><div><div className="tbig num">{lv(la.level)}</div><div className="muted" style={{ fontSize: 13 }}>{la.total} of {la.max_total} points</div></div><Breakdown scores={la.scores} weights={la.weights} coach={false} /></div></div>}
          <div className="panel"><h3>Your skills</h3><SkillBars rows={snapshot(d, me.id)} empty="Your skills show up after your first review or level test." /></div>
          <div className="panel"><h3>Level progress</h3><LevelChart hist={hist} /></div>
        </div>
      </div>
    </>
  );
}

function Reviews() {
  const { d, today } = useApp();
  const rv = reviewsOf(d, d.me!.id), tips = tipsOf(d.options);
  return (
    <div className="stack-v" style={{ maxWidth: 760 }}>
      <div><h2 className="h2">Session reviews</h2><p className="muted sub">Every session your coach has reviewed, newest first. Group sessions are marked.</p></div>
      <div className="timeline">{rv.length ? rv.map((r) => <SessCard key={r.id} r={r} coach={false} focusTips={tips} groupName={groupName(d, r.group_id)} today={today} />) : <p className="empty">No reviews yet.</p>}</div>
    </div>
  );
}

// Explicit Save: iPhone Safari doesn't reliably blur an input when you leave the page.
function NameField({ me, save }: { me: Player; save: (patch: Partial<Player>, msg?: string) => Promise<boolean> }) {
  const [v, setV] = useState(me.name);
  const t = v.trim(), changed = t.length >= 2 && t !== me.name;
  const submit = () => { if (changed) save({ own_name: t }, 'Name saved'); };
  return (
    <div className="field"><label htmlFor="ps-name">Name</label>
      <div style={{ display: 'flex', gap: 8 }}>
        <input type="text" id="ps-name" autoComplete="name" style={{ flex: 1, width: 'auto' }} value={v} onChange={(e) => setV(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); submit(); } }} />
        <button className="btn primary" disabled={!changed} onClick={submit}>Save</button>
      </div>
    </div>
  );
}

function PlayerSettings() {
  return (
    <Routes>
      <Route index element={<SettingsMenu />} />
      <Route path="profile" element={<Section title="Profile"><ProfilePanel /><AccountPanel /></Section>} />
      <Route path="notifications" element={<Section title="Notifications"><NotifPanel /></Section>} />
      <Route path="privacy" element={<Section title="Privacy"><PrivacyPanel /></Section>} />
      <Route path="appearance" element={<Section title="Appearance"><Appearance /></Section>} />
    </Routes>
  );
}

function SettingsMenu() {
  const groups: [string, string][][] = [
    [['profile', 'Profile']],
    [['notifications', 'Notifications'], ['privacy', 'Privacy']],
    [['appearance', 'Appearance']],
  ];
  return (
    <div className="set">
      <div><h2 className="h2">Settings</h2></div>
      {groups.map((g, i) => (
        <div className="menu" key={i}>
          {g.map(([to, label]) => <Link key={to} to={to} className="menu-row"><span>{label}</span><span className="chev" aria-hidden="true">›</span></Link>)}
        </div>
      ))}
    </div>
  );
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div className="set">
      <Link className="back" to="/settings">← Settings</Link>
      <div><h2 className="h2">{title}</h2></div>
      {children}
    </div>
  );
}

function useSave() {
  const { d, run } = useApp();
  const me = d.me!;
  const save = (patch: Partial<Player>, msg = 'Saved') => run(() => supabase.from('players').update(patch).eq('id', me.id), msg);
  return { me, save };
}

function ProfilePanel() {
  const { me, save } = useSave(); const onPhoto = usePhoto();
  return (
    <div className="panel"><div className="tp">
      <div style={{ display: 'flex', alignItems: 'center', gap: 16 }}><PhotoPick name={me.name} path={me.photo_path} size="lg" label="Your profile photo" onFile={onPhoto} />
        <div><b style={{ fontSize: 16 }}>{me.name}</b><div className="muted" style={{ fontSize: 13 }}>Level {lv(me.level)} · training since {short(me.since)}</div></div></div>
      <div className="acct">
        <NameField me={me} save={save} />
        <div className="field"><label htmlFor="ps-phone">Phone</label><input type="text" id="ps-phone" inputMode="tel" autoComplete="tel" placeholder="+41 79 000 00 00" defaultValue={me.phone || ''}
          onBlur={(e) => { if (e.target.value.trim() !== (me.phone || '')) save({ phone: e.target.value.trim() || null }, 'Phone saved'); }} /></div>
      </div>
    </div></div>
  );
}

function NotifPanel() {
  const { me, save } = useSave();
  const notif = (k: keyof Player['notif'], label: string, desc: string) => (
    <div className="srow-set"><div><b>{label}</b><div className="muted" style={{ fontSize: 13 }}>{desc}</div></div>
      <Switch on={me.notif[k]} label={label} onChange={(v) => save({ notif: { ...me.notif, [k]: v } })} /></div>
  );
  return (
    <div className="panel"><h3><span className="muted" style={{ fontSize: 11, fontWeight: 500 }}>Coming soon</span></h3>
      {notif('slots', 'New open slots', 'When your coach releases slots, before they go to WhatsApp')}
      {notif('reminders', 'Session reminders', 'The evening before each session')}
      {notif('reviews', 'New reviews', 'When your coach reviews a session or a level test')}
      {notif('invites', 'Invitations', 'When someone invites you to play')}
    </div>
  );
}

function PrivacyPanel() {
  const { me, save } = useSave();
  return (
    <div className="panel"><div className="srow-set"><div><b>Let other players invite me</b><div className="muted" style={{ fontSize: 13 }}>If this is off, you won't show up when players pick who they play with. They can still add you by name as a guest.</div></div>
      <Switch on={me.allow_invites} label="Let other players invite me" onChange={(v) => save({ allow_invites: v }, v ? 'Players can invite you' : "You're hidden from invites")} /></div></div>
  );
}

export const PersonChip = ({ d, pid }: { d: Data; pid: string }) => <><Avatar name={nameOf(d, pid)} path={photoOf(d, pid)} />{nameOf(d, pid)}</>;
