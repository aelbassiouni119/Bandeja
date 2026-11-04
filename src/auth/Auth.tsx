import { useState, type FormEvent } from 'react';
import { supabase } from '../lib/supabase';
import { COUNTRIES, errMsg } from '../lib/util';
import { BrandMark } from '../ui/kit';

type Mode = 'signin' | 'signup' | 'forgot';

export function AuthScreen() {
  const [mode, setMode] = useState<Mode>('signin');
  const [email, setEmail] = useState('');
  const [pw, setPw] = useState('');
  const [pw2, setPw2] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [ok, setOk] = useState('');

  const go = (m: Mode) => { setMode(m); setErr(''); setOk(''); };
  async function submit(e: FormEvent) {
    e.preventDefault(); setErr(''); setOk('');
    const em = email.trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(em)) { setErr('Enter a valid email address.'); return; }
    setBusy(true);
    try {
      if (mode === 'signin') {
        const { error } = await supabase.auth.signInWithPassword({ email: em, password: pw });
        if (error) throw new Error(error.message === 'Invalid login credentials' ? 'Wrong email or password.' : error.message);
      } else if (mode === 'signup') {
        if (pw.length < 8) throw new Error('Use at least 8 characters for your password.');
        if (pw !== pw2) throw new Error("The two passwords don't match.");
        const { data, error } = await supabase.auth.signUp({ email: em, password: pw, options: { emailRedirectTo: window.location.origin } });
        if (error) throw error;
        if (!data.session) setOk(`Check ${em} and tap the link to confirm your account. Then come back and sign in.`);
      } else {
        const { error } = await supabase.auth.resetPasswordForEmail(em, { redirectTo: window.location.origin });
        if (error) throw error;
        setOk(`If ${em} has an account, a link to set a new password is on its way.`);
      }
    } catch (e2) { setErr(errMsg(e2)); } finally { setBusy(false); }
  }

  return (
    <div className="auth">
      <form className="auth-card" onSubmit={submit} noValidate>
        <div className="brand"><BrandMark /><b>Bandeja</b></div>
        <div>
          <h1>{mode === 'signin' ? 'Sign in' : mode === 'signup' ? 'Create your account' : 'Reset your password'}</h1>
          <p className="muted sub">{mode === 'signup' ? 'Use the email your coach added you with.' : mode === 'forgot' ? "We'll email you a link to set a new one." : 'Padel coaching with your coach.'}</p>
        </div>
        <div className="panel">
          <div className="field"><label htmlFor="em">Email</label><input type="email" id="em" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} /></div>
          {mode !== 'forgot' && <div className="field"><label htmlFor="pw">Password</label><input type="password" id="pw" autoComplete={mode === 'signup' ? 'new-password' : 'current-password'} value={pw} onChange={(e) => setPw(e.target.value)} /></div>}
          {mode === 'signup' && <div className="field"><label htmlFor="pw2">Repeat password</label><input type="password" id="pw2" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} /></div>}
          {err && <p className="err">{err}</p>}
          {ok && <p className="okline">{ok}</p>}
          <button className="btn primary" type="submit" disabled={busy}>{busy ? 'One moment…' : mode === 'signin' ? 'Sign in' : mode === 'signup' ? 'Create account' : 'Send reset link'}</button>
        </div>
        <div style={{ display: 'flex', justifyContent: 'space-between', gap: 12, flexWrap: 'wrap' }}>
          {mode === 'signin' ? <>
            <button type="button" className="linkish" onClick={() => go('signup')}>New here? Create an account</button>
            <button type="button" className="linkish" onClick={() => go('forgot')}>Forgot password?</button>
          </> : <button type="button" className="linkish" onClick={() => go('signin')}>Back to sign in</button>}
        </div>
      </form>
    </div>
  );
}

export function NewPassword({ onDone }: { onDone: () => void }) {
  const [pw, setPw] = useState(''); const [pw2, setPw2] = useState(''); const [err, setErr] = useState(''); const [busy, setBusy] = useState(false);
  async function submit(e: FormEvent) {
    e.preventDefault(); setErr('');
    if (pw.length < 8) { setErr('Use at least 8 characters.'); return; }
    if (pw !== pw2) { setErr("The two passwords don't match."); return; }
    setBusy(true);
    const { error } = await supabase.auth.updateUser({ password: pw });
    setBusy(false);
    if (error) setErr(error.message); else onDone();
  }
  return (
    <div className="auth">
      <form className="auth-card" onSubmit={submit}>
        <div className="brand"><BrandMark /><b>Bandeja</b></div>
        <h1>Set a new password</h1>
        <div className="panel">
          <div className="field"><label htmlFor="np">New password</label><input type="password" id="np" autoComplete="new-password" value={pw} onChange={(e) => setPw(e.target.value)} /></div>
          <div className="field"><label htmlFor="np2">Repeat it</label><input type="password" id="np2" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} /></div>
          {err && <p className="err">{err}</p>}
          <button className="btn primary" type="submit" disabled={busy}>Save password</button>
        </div>
      </form>
    </div>
  );
}

export function NotLinked({ email }: { email: string }) {
  const [club, setClub] = useState(false);
  return (
    <div className="auth">
      <div className="auth-card">
        <div className="brand"><BrandMark /><b>Bandeja</b></div>
        <h1>Almost there</h1>
        {club ? <RegisterClub onBack={() => setClub(false)} /> : (
          <>
            <div className="panel">
              <p style={{ margin: 0 }}>You're signed in as <b>{email}</b>, but nobody has added this email yet.</p>
              <p className="muted" style={{ margin: 0, fontSize: 14 }}>Players and coaches: ask your coach or your club to add you with exactly this address, then reload.</p>
              <div style={{ display: 'flex', gap: 8 }}>
                <button className="btn primary" onClick={() => window.location.reload()}>Reload</button>
                <button className="btn" onClick={() => supabase.auth.signOut()}>Sign out</button>
              </div>
            </div>
            <div className="panel">
              <p style={{ margin: 0 }}><b>Run a padel club?</b></p>
              <p className="muted" style={{ margin: 0, fontSize: 14 }}>Register it here. You become its main admin: you add the places and courts and invite a desk login for each place.</p>
              <button className="btn" onClick={() => setClub(true)}>Register your club</button>
            </div>
          </>
        )}
      </div>
    </div>
  );
}

// The club's name and where it is; the signed-in person becomes its main admin.
function RegisterClub({ onBack }: { onBack: () => void }) {
  const [name, setName] = useState(''); const [country, setCountry] = useState('CH'); const [city, setCity] = useState('');
  const [err, setErr] = useState(''); const [busy, setBusy] = useState(false);
  const go = async (e: FormEvent) => {
    e.preventDefault(); if (busy) return; setBusy(true); setErr('');
    const r = await supabase.rpc('register_provider', { p_name: name.trim(), p_country: country, p_city: city.trim() || null });
    if (r.error) { setErr(errMsg(r.error)); setBusy(false); return; }
    window.location.reload();
  };
  return (
    <form className="panel" onSubmit={go}>
      <div className="field"><label htmlFor="rc-name">Club name</label><input type="text" id="rc-name" autoFocus placeholder="e.g. JPadel" value={name} onChange={(e) => setName(e.target.value)} /></div>
      <div className="field"><label htmlFor="rc-country">Country</label><select id="rc-country" value={country} onChange={(e) => setCountry(e.target.value)}>{COUNTRIES.map(([c, n]) => <option key={c} value={c}>{n}</option>)}</select></div>
      <div className="field"><label htmlFor="rc-city">City <span className="help">Optional</span></label><input type="text" id="rc-city" placeholder="e.g. Zürich" value={city} onChange={(e) => setCity(e.target.value)} /></div>
      <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>Next you add your places with their address, hours and courts, and invite the desk of each place.</p>
      {err && <p className="err">{err}</p>}
      <div style={{ display: 'flex', gap: 8 }}>
        <button type="button" className="btn" onClick={onBack}>Back</button>
        <button type="submit" className="btn primary" disabled={busy || name.trim().length < 2}>Register</button>
      </div>
    </form>
  );
}
