import { createContext, useContext, useState } from 'react';
import { Navigate, Route, Routes } from 'react-router-dom';
import { useApp } from '../lib/store';
import { supabase } from '../lib/supabase';
import type { Data } from '../lib/types';
import { first, fmt, hm, rel } from '../lib/util';
import { groupName, isWork, nameOf, offState, openAsks, pendingReviews } from '../lib/derive';
import { Shell } from '../ui/Shell';
import { ReviewFlow, type ReviewQueue } from './ReviewFlow';
import { LevelTest } from './LevelTest';
import { PlayerList, PlayerPage } from './Players';
import { GroupList, GroupPage } from './Groups';
import { ProviderInviteBanner } from './Calendar';
import { CoachCalendar } from './Calendar';
import { AsksPage } from './Asks';
import { CoachSettings } from './Settings';
import { TournamentsPage } from '../shared/Tournaments';

type CoachUI = { review: (q: ReviewQueue, onFinished?: () => void) => void; test: (pid: string, fromAdd?: boolean) => void };
const UICtx = createContext<CoachUI>({ review: () => {}, test: () => {} });
export const useCoachUI = () => useContext(UICtx);

const DISMISS_KEY = 'bandeja-dismissed-reviews';
const readDismissed = (): string[] => { try { return JSON.parse(localStorage.getItem(DISMISS_KEY) || '[]'); } catch { return []; } };

// "Session finished, players waiting for a review" is the after-training alert.
export function PendingBanner() {
  const { d, nowKey, today } = useApp();
  const ui = useCoachUI();
  return <><DraftBanners /><ReviewBanners d={d} nowKey={nowKey} today={today} ui={ui} /></>;
}

// "Level test for Lena not finished" lets the coach continue where they left off, or drop it.
function DraftBanners() {
  const { d, today, run } = useApp();
  const ui = useCoachUI();
  const list = d.drafts.filter((x) => d.players.some((p) => p.id === x.player_id)).sort((a, b) => b.updated_at.localeCompare(a.updated_at)).slice(0, 3);
  return <>{list.map((x) => {
    const n = d.skills.filter((s) => x.scores[s.name]).length, total = d.skills.length;   // skills removed since are not counted
    return (
      <div className="banner" key={x.player_id}>
        <span className="pulse" aria-hidden="true" />
        <div className="b-body"><b>Level test for {first(nameOf(d, x.player_id))} not finished</b>
          <div className="muted" style={{ fontSize: 13.5 }}>{n} of {total} skills scored · last change {rel(x.updated_at.slice(0, 10), today)}</div></div>
        <button className="btn" onClick={() => run(() => supabase.from('test_drafts').delete().eq('player_id', x.player_id), 'Test discarded')}>Discard</button>
        <button className="btn primary" onClick={() => ui.test(x.player_id)}>Continue</button>
      </div>
    );
  })}</>;
}

function ReviewBanners({ d, nowKey, today, ui }: { d: Data; nowKey: string; today: string; ui: CoachUI }) {
  const [dismissed, setDismissed] = useState(readDismissed);
  const dismiss = (id: string) => { const n = [...dismissed, id].slice(-200); setDismissed(n); try { localStorage.setItem(DISMISS_KEY, JSON.stringify(n)); } catch { /* ignore */ } };
  const list = pendingReviews(d, nowKey, today).filter((x) => !dismissed.includes(x.slot.id)).slice(0, 3);
  return <>{list.map(({ slot, todo }) => {
    const title = slot.kind === 'group' ? groupName(d, slot.group_id) || 'Group session' : `Session with ${first(nameOf(d, slot.booked_by))}`;
    return (
      <div className="banner" key={slot.id}>
        <span className="pulse" aria-hidden="true" />
        <div className="b-body"><b>{title} finished {slot.day === today ? 'today' : fmt(slot.day)} at {hm(slot.start_time)}</b>
          <div className="muted" style={{ fontSize: 13.5 }}>{todo.length} player{todo.length === 1 ? '' : 's'} waiting for a review: {todo.map((p) => first(nameOf(d, p))).join(', ')}</div></div>
        <button className="btn" onClick={() => dismiss(slot.id)}>Dismiss</button>
        <button className="btn primary" onClick={() => ui.review({ pids: todo, slot, groupId: slot.group_id }, () => dismiss(slot.id))}>Review now</button>
      </div>
    );
  })}</>;
}

export function CoachApp() {
  const { d, today } = useApp();
  const [queue, setQueue] = useState<{ q: ReviewQueue; done?: () => void } | null>(null);
  const [test, setTest] = useState<{ pid: string; fromAdd?: boolean } | null>(null);
  // requests the coach can act on now: on work days, or on off days that reached the minimum
  const ready = d.requests.filter((r) => r.status === 'open' && r.day >= today && (isWork(d, r.day) || offState(d, r.day).ready)).length;
  const ui: CoachUI = { review: (q, done) => setQueue({ q, done }), test: (pid, fromAdd) => setTest({ pid, fromAdd }) };
  return (
    <UICtx.Provider value={ui}>
      <Shell section="Coach" me={{ name: d.coach.name, photo: d.coach.photo_path, sub: 'Coach', to: '/settings' }} nav={[
        { to: '/players', label: 'Players', icon: 'players' },
        { to: '/groups', label: 'Groups', icon: 'groups' },
        { to: '/calendar', label: 'Calendar', icon: 'calendar', badge: ready + d.moves.length, alert: true },
        { to: '/asks', label: 'Asks', icon: 'asks', badge: openAsks(d).length },
        { to: '/tournaments', label: 'Tournaments', icon: 'trophy' },
        { to: '/settings', label: 'Settings', icon: 'settings' },
      ]}>
        {d.links.filter((l) => l.status === 'invited').map((l) => <ProviderInviteBanner key={l.provider_id} providerId={l.provider_id} />)}
        <Routes>
          <Route path="/players" element={<PlayerList />} />
          <Route path="/players/:id" element={<PlayerPage />} />
          <Route path="/groups" element={<GroupList />} />
          <Route path="/groups/:id" element={<GroupPage />} />
          <Route path="/calendar" element={<CoachCalendar />} />
          <Route path="/asks" element={<AsksPage />} />
          <Route path="/tournaments" element={<TournamentsPage />} />
          <Route path="/settings/*" element={<CoachSettings />} />
          <Route path="*" element={<Navigate to="/players" replace />} />
        </Routes>
      </Shell>
      {queue && <ReviewFlow queue={queue.q} onFinished={queue.done} onClose={() => setQueue(null)} />}
      {test && <LevelTest pid={test.pid} fromAdd={test.fromAdd} onClose={() => setTest(null)} />}
    </UICtx.Provider>
  );
}
