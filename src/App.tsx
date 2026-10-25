import { useEffect, useState } from 'react';
import { BrowserRouter } from 'react-router-dom';
import type { Session } from '@supabase/supabase-js';
import { configured, supabase } from './lib/supabase';
import { DataProvider, loadData, type LoadResult } from './lib/store';
import { errMsg } from './lib/util';
import { AuthScreen, NewPassword, NotLinked } from './auth/Auth';
import { ThemeCtx, useTheme } from './ui/kit';
import { CoachApp } from './coach/CoachApp';
import { PlayerApp } from './player/PlayerApp';

export default function App() {
  const theme = useTheme();
  const [session, setSession] = useState<Session | null | undefined>(undefined);
  const [recovery, setRecovery] = useState(false);
  const [res, setRes] = useState<LoadResult | null>(null);
  const [err, setErr] = useState('');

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
    loadData(uid).then(setRes).catch((e) => setErr(errMsg(e)));
  }, [uid]);

  if (!configured) return <div className="center-msg"><p>Missing Supabase settings. Copy <code>.env.example</code> to <code>.env</code> and fill it in.</p></div>;
  if (session === undefined) return <div className="center-msg">Loading…</div>;
  if (recovery && session) return <NewPassword onDone={() => setRecovery(false)} />;
  if (!session) return <ThemeCtx.Provider value={theme}><AuthScreen /></ThemeCtx.Provider>;
  if (err) return <div className="center-msg"><div style={{ textAlign: 'center' }}><p>Couldn't load your data: {err}</p><button className="btn" onClick={() => window.location.reload()}>Try again</button></div></div>;
  if (!res) return <div className="center-msg">Loading…</div>;
  if (res.kind === 'none') return <NotLinked email={session.user.email || ''} />;

  return (
    <ThemeCtx.Provider value={theme}>
      <BrowserRouter>
        <DataProvider initial={res.data} uid={uid!}>
          {res.data.role === 'coach' ? <CoachApp /> : <PlayerApp />}
        </DataProvider>
      </BrowserRouter>
    </ThemeCtx.Provider>
  );
}
