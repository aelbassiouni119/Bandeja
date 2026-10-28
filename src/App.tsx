import { useEffect, useState } from 'react';
import { BrowserRouter } from 'react-router-dom';
import type { Session } from '@supabase/supabase-js';
import { configured, supabase } from './lib/supabase';
import { DataProvider, loadData, type LoadResult } from './lib/store';
import type { View } from './lib/types';
import { errMsg } from './lib/util';
import { AuthScreen, NewPassword, NotLinked } from './auth/Auth';
import { ThemeCtx, useTheme } from './ui/kit';
import { CoachApp } from './coach/CoachApp';
import { PlayerApp } from './player/PlayerApp';
import { DeskApp } from './desk/DeskApp';
import { Intro, introSeen, useIntroReplay } from './intro/Intro';
import type { Role } from './intro/copy';

const VIEW_KEY = 'bandeja-view';
const readView = (): View => { try { const v = localStorage.getItem(VIEW_KEY); return v === 'player' || v === 'desk' ? v : 'coach'; } catch { return 'coach'; } };

export default function App() {
  const theme = useTheme();
  const [view, setViewState] = useState<View>(readView);
  const setView = (v: View) => { setViewState(v); try { localStorage.setItem(VIEW_KEY, v); } catch { /* ignore */ } };
  const [session, setSession] = useState<Session | null | undefined>(undefined);
  const [recovery, setRecovery] = useState(false);
  const [res, setRes] = useState<LoadResult | null>(null);
  const [err, setErr] = useState('');
  // the welcome slides: once, before sign-in; later from Settings → Replay intro
  const [intro, setIntro] = useState(() => !introSeen());
  const [replay, stopReplay] = useIntroReplay();
  const introDone = (role: Role | null) => { setIntro(false); if (role) window.history.replaceState(null, '', '?as=' + role); };

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => setSession(data.session));
    const { data } = supabase.auth.onAuthStateChange((ev, s) => {
      if (ev === 'PASSWORD_RECOVERY') setRecovery(true);
      setSession(s);
    });
    return () => data.subscription.unsubscribe();
  }, []);

  const uid = session?.user.id;
  useEffect(() => {
    if (!uid) { setRes(null); return; }
    setErr('');
    loadData(uid, view).then(setRes).catch((e) => setErr(errMsg(e)));
  }, [uid, view]);

  // launch animation (index.html): tell it the first real screen is on the page
  const ready = !configured || session === null || !!err || !!res || (recovery && !!session);
  useEffect(() => {
    if (!ready) return;
    // two frames: let React paint the screen (and its .brand-mark logo) before the splash flies to it
    requestAnimationFrame(() => requestAnimationFrame(() => window.__splashDone?.()));
  }, [ready]);

  if (!configured) return <div className="center-msg"><p>Missing Supabase settings. Copy <code>.env.example</code> to <code>.env</code> and fill it in.</p></div>;
  if (session === undefined) return <div className="center-msg">Loading…</div>;
  if (recovery && session) return <NewPassword onDone={() => setRecovery(false)} />;
  if (!session) return <ThemeCtx.Provider value={theme}>{intro ? <Intro onDone={introDone} /> : <AuthScreen />}</ThemeCtx.Provider>;
  if (err) return <div className="center-msg"><div style={{ textAlign: 'center' }}><p>Couldn't load your data: {err}</p><button className="btn" onClick={() => window.location.reload()}>Try again</button></div></div>;
  if (!res) return <div className="center-msg">Loading…</div>;
  if (res.kind === 'none') return <NotLinked email={session.user.email || ''} />;

  return (
    <ThemeCtx.Provider value={theme}>
      <BrowserRouter>
        <DataProvider key={res.data.role} initial={res.data} uid={uid!} view={view} setView={setView}>
          {res.data.role === 'coach' ? <CoachApp /> : res.data.role === 'player' ? <PlayerApp /> : <DeskApp />}
          {replay && <Intro signedIn onDone={stopReplay} />}
        </DataProvider>
      </BrowserRouter>
    </ThemeCtx.Provider>
  );
}
