import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';

// Login email, password change and sign out. Used by coach and player settings.
export function AccountPanel() {
  const { toast } = useApp();
  const [email, setEmail] = useState('');
  const [open, setOpen] = useState(false);
  const [pw, setPw] = useState(''); const [pw2, setPw2] = useState(''); const [err, setErr] = useState(''); const [busy, setBusy] = useState(false);
  useEffect(() => { supabase.auth.getUser().then(({ data }) => setEmail(data.user?.email || '')); }, []);
  async function save() {
    setErr('');
    if (pw.length < 8) { setErr('Use at least 8 characters.'); return; }
    if (pw !== pw2) { setErr("The two passwords don't match."); return; }
    setBusy(true);
    const { error } = await supabase.auth.updateUser({ password: pw });
    setBusy(false);
    if (error) { setErr(error.message); return; }
    setOpen(false); setPw(''); setPw2(''); toast('Password updated');
  }
  return (
    <div className="panel"><h3>Login</h3><div className="tp">
      <div className="field"><span className="lbl">Email <span className="help">You sign in with this. To change it, ask your coach (players) or update it in Supabase (coach).</span></span>
        <input type="email" value={email} disabled aria-label="Login email" /></div>
      {open ? <>
        <div className="acct">
          <div className="field"><label htmlFor="pw-new">New password</label><input type="password" id="pw-new" autoComplete="new-password" value={pw} onChange={(e) => setPw(e.target.value)} autoFocus /></div>
          <div className="field"><label htmlFor="pw-rep">Repeat it</label><input type="password" id="pw-rep" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} /></div>
        </div>
        {err && <p className="err">{err}</p>}
        <div style={{ display: 'flex', gap: 8 }}><button className="btn primary" disabled={busy} onClick={save}>Update password</button><button className="btn" onClick={() => { setOpen(false); setErr(''); }}>Cancel</button></div>
      </> : (
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <button className="btn" onClick={() => setOpen(true)}>Change password</button>
          <button className="btn" onClick={() => supabase.auth.signOut()}>Sign out</button>
        </div>
      )}
    </div></div>
  );
}
