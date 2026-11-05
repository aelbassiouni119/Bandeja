import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';
import { canConfirm, canReport, courtName, deltaOf, divisionsOf, eligibility, entriesOf, entryById, firstOf, fmtDays, matchStatusText, myEntryIn, nameOf, pairName, pairOfMe, placeName, providerName, regOpen, signed, standings, useTournaments, type TData } from '../lib/tournaments';
import type { CompetitorCard, Division, Entry, Match, Tournament } from '../lib/types';
import { COUNTRIES, errMsg, fmt, fmtDT, hm } from '../lib/util';
import { RatingChart, Sheet, SheetHead, Stepper } from '../ui/kit';

// The Tournaments tab for players and coaches: my profile and ID, upcoming tournaments to register for,
// my entries (invitations to answer, pairs to withdraw), my matches once the schedule is out.
export function TournamentsPage() {
  const { td, err, reload } = useTournaments();
  if (err) return <p className="err">{err}</p>;
  if (!td) return <p className="muted">Loading…</p>;
  const upcoming = td.tournaments.filter((t) => t.status === 'open' || t.status === 'closed' || t.status === 'generated');
  const me = td.me?.id;
  const played = td.tournaments.filter((t) => t.status === 'finished' && me && td.entries.some((e) => e.status === 'accepted' && (e.p1 === me || e.p2 === me) && divisionsOf(td, t).some((d) => d.id === e.division_id))).slice(-5).reverse();
  return (
    <div className="stack-v">
      <div className="head-row"><div><h2 className="h2">Tournaments</h2><p className="muted sub">Play for points. Register as a pair, the schedule is made for you.</p></div></div>
      <ProfileCard td={td} reload={reload} />
      <MyEntries td={td} reload={reload} />
      <div className="panel"><h3>Upcoming</h3>
        {upcoming.length ? upcoming.map((t) => <TournamentCard key={t.id} td={td} t={t} reload={reload} />) : <p className="empty">No tournaments announced near you yet.</p>}
      </div>
      <MySchedule td={td} reload={reload} />
      {played.length > 0 && <div className="panel"><h3>Finished</h3>
        {played.map((t) => <div className="uprow" key={t.id}><b>{t.name}</b> <span className="muted">· {providerName(td, t)} · {fmtDays(t.days, fmt)}</span>
          {divisionsOf(td, t).map((d) => <ResultsTable key={d.id} td={td} t={t} d={d} />)}</div>)}
      </div>}
      <Rankings td={td} />
    </div>
  );
}

function ProfileCard({ td, reload }: { td: TData; reload: () => Promise<void> }) {
  const { toast } = useApp();
  const [busy, setBusy] = useState(false);
  const [edit, setEdit] = useState(false);
  const me = td.me;
  const getId = async () => {
    setBusy(true);
    const r = await supabase.rpc('ensure_competitor');
    if (r.error) toast(errMsg(r.error)); else { await reload(); toast('Your player ID is ready.'); }
    setBusy(false);
  };
  const copy = () => { if (!me) return; navigator.clipboard?.writeText(me.tag).then(() => toast('ID copied. Send it to your partner.'), () => toast('Select the ID and copy it')); };
  if (!me) return (
    <div className="panel"><h3>Your player ID</h3>
      <p className="muted" style={{ margin: '0 0 10px' }}>You need an ID and a rating to register. Your starting points come from your level test, or 1000 if you have none.</p>
      <button className="btn primary" disabled={busy} onClick={getId}>Get my player ID</button>
    </div>
  );
  return (
    <div className="panel"><h3>Your player ID</h3>
      <div className="brow" style={{ padding: '4px 0' }}>
        <span><b className="num" style={{ fontSize: 22 }}>{me.tag}</b> <button className="btn sm" style={{ marginLeft: 8 }} onClick={copy}>Copy</button></span>
        <span className="num" style={{ fontSize: 22 }}>{Math.round(me.rating)} <span className="muted" style={{ fontSize: 13 }}>points</span></span>
      </div>
      <div className="muted" style={{ fontSize: 13 }}>{me.matches_played} match{me.matches_played === 1 ? '' : 'es'} played · {me.country}{me.city ? `, ${me.city}` : ''} <button className="linkbtn" onClick={() => setEdit(true)}>Change</button></div>
      <p className="muted" style={{ margin: '8px 0 0', fontSize: 13 }}>{td.myRank ? `#${td.myRank} in ${me.country}. ` : ''}Share your ID with the person you want to play with. Points move only through tournament matches.</p>
      {td.events.length > 0 && <RatingChart hist={[[td.events[0].created_at.slice(0, 10), td.events[0].before] as [string, number]].concat(td.events.map((e) => [e.created_at.slice(0, 10), e.after] as [string, number]))} />}
      {edit && <RegionSheet country={me.country} city={me.city || ''} onClose={() => setEdit(false)} onSaved={reload} />}
    </div>
  );
}

export function RegionSheet({ country: c0, city: ci0, onClose, onSaved, provider }: { country: string; city: string; onClose: () => void; onSaved: () => Promise<void>; provider?: string }) {
  const { toast } = useApp();
  const [country, setCountry] = useState(COUNTRIES.some(([c]) => c === c0) ? c0 : 'CH'); const [city, setCity] = useState(ci0); const [busy, setBusy] = useState(false);
  const save = async () => {
    setBusy(true);
    const r = provider ? await supabase.rpc('set_provider_region', { p_provider: provider, p_country: country, p_city: city.trim() || null }) : await supabase.rpc('set_my_region', { p_country: country, p_city: city.trim() || null });
    setBusy(false);
    if (r.error) { toast(errMsg(r.error)); return; }
    await onSaved(); toast('Saved'); onClose();
  };
  return (
    <Sheet onClose={onClose} labelledBy="rg-h">
      <SheetHead id="rg-h" title="Where you play" onClose={onClose} />
      <div className="field"><label htmlFor="rg-c">Country</label><select id="rg-c" value={country} onChange={(e) => setCountry(e.target.value)}>{COUNTRIES.map(([c, n]) => <option key={c} value={c}>{n}</option>)}</select></div>
      <div className="field"><label htmlFor="rg-city">City <span className="help">optional</span></label><input type="text" id="rg-city" value={city} onChange={(e) => setCity(e.target.value)} /></div>
      <p className="muted" style={{ margin: 0, fontSize: 13 }}>You see the tournaments of your country.</p>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy} onClick={save}>Save</button></div></div>
    </Sheet>
  );
}

function TournamentCard({ td, t, reload }: { td: TData; t: Tournament; reload: () => Promise<void> }) {
  const [reg, setReg] = useState<Division | null>(null);
  const mine0 = myEntryIn(td, t);
  const mine = mine0 && mine0.status === 'pending' && mine0.p2 === td.me?.id ? undefined : mine0;   // an invitation to me binds nothing
  const open = regOpen(t);
  return (
    <div className="uprow">
      <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8, flexWrap: 'wrap' }}>
        <span><b>{t.name}</b> <span className="muted">· {providerName(td, t)}{placeName(td, t) && placeName(td, t) !== providerName(td, t) ? `, ${placeName(td, t)}` : ''}</span></span>
        <span className={'pill ' + (open ? 'open' : 'planned')}>{t.status === 'generated' ? 'Matches set' : open ? `Register until ${fmtDT(t.registration_until)}` : 'Registration closed'}</span>
      </div>
      <div className="muted" style={{ fontSize: 13 }}>{fmtDays(t.days, fmt)} · {hm(t.day_start)}–{hm(t.day_end)} · best of {t.sets_best_of} · {t.match_minutes} min matches</div>
      {divisionsOf(td, t).map((d) => {
        const n = entriesOf(td, d).length, why = eligibility(td, d);
        return (
          <div className="brow" key={d.id} style={{ padding: '6px 0' }}>
            <span>{d.name} <span className="muted">· {d.min_rating}–{d.max_rating} points · {n} of {d.max_pairs} pairs{td.me && td.me.rating > d.max_rating ? ' · needs a partner that brings your average under ' + d.max_rating : ''}</span></span>
            {mine && mine.division_id === d.id ? <span className="pill planned">{mine.status === 'pending' ? 'Waiting for your partner' : "You're in"}</span>
              : mine ? null
              : open ? (why ? <span className="muted" style={{ fontSize: 12.5 }}>{why}</span> : <button className="btn sm primary" onClick={() => setReg(d)}>Register</button>)
              : null}
          </div>
        );
      })}
      {reg && <RegisterSheet td={td} t={t} d={reg} onClose={() => setReg(null)} onDone={reload} />}
    </div>
  );
}

function RegisterSheet({ td, t, d, onClose, onDone }: { td: TData; t: Tournament; d: Division; onClose: () => void; onDone: () => Promise<void> }) {
  const { toast } = useApp();
  const [tag, setTag] = useState(''); const [partner, setPartner] = useState<CompetitorCard | null | 'none'>(null); const [busy, setBusy] = useState(false);
  const look = async () => {
    const v = tag.trim().toUpperCase(); if (!/^[A-Z]{3}-[0-9]{3}$/.test(v)) { setPartner('none'); return; }
    const r = await supabase.rpc('find_competitor', { p_tag: v });
    const row = (r.data as CompetitorCard[] | null)?.[0];
    setPartner(row || 'none');
  };
  const why = partner && partner !== 'none' ? eligibility(td, d, partner.rating) : null;
  const go = async () => {
    if (busy) return; setBusy(true);
    const r = await supabase.rpc('register_pair', { p_division: d.id, p_partner_tag: tag.trim().toUpperCase() });
    setBusy(false);
    if (r.error) { toast(errMsg(r.error)); return; }
    await onDone(); toast(`Sent. ${partner && partner !== 'none' ? partner.name.split(' ')[0] : 'Your partner'} has 48 hours to accept.`); onClose();
  };
  return (
    <Sheet onClose={onClose} labelledBy="rp-h">
      <SheetHead id="rp-h" eyebrow={`${t.name} · ${d.name}`} title="Who do you play with?" onClose={onClose} />
      <div className="field"><label htmlFor="rp-tag">Your partner's player ID</label>
        <input type="text" id="rp-tag" placeholder="e.g. AMI-204" autoCapitalize="characters" value={tag} onChange={(e) => { setTag(e.target.value); setPartner(null); }} onBlur={look} onKeyDown={(e) => { if (e.key === 'Enter') look(); }} /></div>
      {partner === 'none' && <p className="err">No player with that ID. They find theirs on their Tournaments tab.</p>}
      {partner && partner !== 'none' && (
        <div className="panel"><h3>{partner.name}</h3>
          <div className="muted" style={{ fontSize: 13.5 }}>{partner.rating} points · {partner.matches_played} matches · together {Math.round((partner.rating + (td.me?.rating || 0)) / 2)} on average</div>
          {why && <p className="err" style={{ marginTop: 6 }}>{why}</p>}
        </div>
      )}
      <p className="muted" style={{ margin: 0, fontSize: 13 }}>{d.name}: {d.min_rating}–{d.max_rating} points. Each of you needs the floor; your average must be under the ceiling. Your partner gets a notice and has 48 hours to accept. Spots go to the first pairs that accept.</p>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy || !partner || partner === 'none' || !!why} onClick={go}>Send invitation</button></div></div>
    </Sheet>
  );
}

function MyEntries({ td, reload }: { td: TData; reload: () => Promise<void> }) {
  const { toast } = useApp();
  const me = td.me?.id; if (!me) return null;
  const recent = (e: Entry) => !!e.answered_at && Date.now() - new Date(e.answered_at).getTime() < 3 * 864e5;
  const mine = td.entries.filter((e) => (e.p1 === me || e.p2 === me) && (e.status === 'pending' || e.status === 'accepted' || (e.p1 === me && recent(e)))
    && td.tournaments.find((x) => x.id === td.divisions.find((dv) => dv.id === e.division_id)?.tournament_id)?.status !== 'finished');
  if (!mine.length) return null;
  const call = async (fn: string, args: Record<string, unknown>, ok: string) => { const r = await supabase.rpc(fn, args); if (r.error) toast(errMsg(r.error)); else { await reload(); toast(r.data === 'expired' ? 'That invitation had already expired.' : r.data === 'full' ? 'Too late, that division filled up first.' : ok); } };
  const tOf = (e: Entry) => { const d = td.divisions.find((x) => x.id === e.division_id); return { d, t: td.tournaments.find((x) => x.id === d?.tournament_id) }; };
  const hoursLeft = (e: Entry) => Math.max(0, Math.round((new Date(e.hold_until).getTime() - Date.now()) / 36e5));
  return (
    <div className="panel"><h3>Your entries</h3>
      {mine.map((e) => { const { d, t } = tOf(e); if (!d || !t) return null; const other = e.p1 === me ? e.p2 : e.p1; const invitedMe = e.p2 === me && e.status === 'pending'; return (
        <div className="uprow" key={e.id}>
          <b>{t.name}</b> <span className="muted">· {d.name} · {fmtDays(t.days, fmt)}</span>
          <div className="muted" style={{ fontSize: 13 }}>
            {invitedMe ? `${nameOf(td, e.p1)} wants to play with you. ${hoursLeft(e)} h left to answer.`
              : e.status === 'declined' ? `${nameOf(td, other)} said no, or the division filled up first. Register again with someone else.`
              : e.status === 'expired' ? `${nameOf(td, other)} did not answer in time. Register again with someone else.`
              : e.status === 'dropped' ? 'Dropped when the matches were set: the division had too few pairs, or the answer came too late.'
              : e.status === 'pending' ? `Waiting for ${nameOf(td, other)} · ${hoursLeft(e)} h left`
              : `With ${nameOf(td, other)} · ${t.status === 'generated' ? 'matches are set' : 'in'}`}
          </div>
          <div className="acts" style={{ display: 'flex', gap: 6, marginTop: 6 }}>
            {invitedMe && <><button className="btn sm primary" onClick={() => call('answer_entry', { p_entry: e.id, p_accept: true }, "You're in.")}>Accept</button>
              <button className="btn sm" onClick={() => call('answer_entry', { p_entry: e.id, p_accept: false }, 'Declined')}>Decline</button></>}
            {!invitedMe && (e.status === 'pending' || e.status === 'accepted') && (t.status === 'open' || t.status === 'closed') && <button className="btn sm" onClick={() => call('withdraw_entry', { p_entry: e.id }, 'Withdrawn')}>Withdraw</button>}
          </div>
        </div>
      ); })}
    </div>
  );
}

function MySchedule({ td, reload }: { td: TData; reload: () => Promise<void> }) {
  const { toast } = useApp();
  const [scoring, setScoring] = useState<Match | null>(null);
  const [disputing, setDisputing] = useState<Match | null>(null);
  const me = td.me?.id; if (!me) return null;
  const myEntries = td.entries.filter((e) => (e.p1 === me || e.p2 === me) && e.status === 'accepted').map((e) => e.id);
  const ms = td.matches.filter((m) => (myEntries.includes(m.entry_a) || myEntries.includes(m.entry_b)) && td.tournaments.find((x) => x.id === m.tournament_id)?.status === 'generated');
  if (!ms.length) return null;
  const confirm = async (m: Match) => {
    const r = await supabase.rpc('confirm_score', { p_match: m.id, p_ok: true });
    if (r.error) toast(errMsg(r.error)); else { await reload(); toast('Confirmed. Points move when the desk closes the tournament.'); }
  };
  return (
    <div className="panel"><h3>Your matches</h3>
      {ms.map((m) => { const t = td.tournaments.find((x) => x.id === m.tournament_id); const mine = pairOfMe(td, m); const opp = mine === m.entry_a ? entryById(td, m.entry_b) : entryById(td, m.entry_a); return (
        <div className="uprow" key={m.id}><b>{fmt(m.day)}</b> <span className="num">{hm(m.start_time)}</span> <span className="muted">· {courtName(td, m.court_id)} · round {m.round}</span>
          <div className="muted" style={{ fontSize: 13 }}>{t?.name} · against {pairName(td, opp)} · {matchStatusText(td, m)}</div>
          {(canReport(td, m) || canConfirm(td, m)) && <div style={{ display: 'flex', gap: 6, marginTop: 6 }}>
            {canConfirm(td, m) && <><button className="btn sm primary" onClick={() => confirm(m)}>Confirm</button><button className="btn sm" onClick={() => setDisputing(m)}>Dispute</button></>}
            {canReport(td, m) && !canConfirm(td, m) && <button className={'btn sm' + (m.status === 'scheduled' ? ' primary' : '')} onClick={() => setScoring(m)}>{m.status === 'scheduled' ? 'Enter score' : 'Change score'}</button>}
          </div>}
        </div>
      ); })}
      {scoring && <ScoreSheet td={td} m={scoring} onClose={() => setScoring(null)} onDone={reload} />}
      {disputing && <DisputeSheet m={disputing} onClose={() => setDisputing(null)} onDone={reload} />}
    </div>
  );
}

// Sets as pairs of game counts. Best of 3 shows the third set only when the first two are split; it may be a super tie-break.
export function ScoreSheet({ td, m, onClose, onDone, desk }: { td: TData; m: Match; onClose: () => void; onDone: () => Promise<void>; desk?: boolean }) {
  const { toast } = useApp();
  const t = td.tournaments.find((x) => x.id === m.tournament_id);
  const mine = desk ? m.entry_a : pairOfMe(td, m) || m.entry_a;
  const other = mine === m.entry_a ? m.entry_b : m.entry_a;
  const [sets, setSets] = useState<[number, number][]>(((m.score || []).map((s) => (mine === m.entry_a ? [s[0], s[1]] : [s[1], s[0]]) as [number, number]).concat([[0, 0], [0, 0], [0, 0]])).slice(0, 3));
  const [third, setThird] = useState((m.score?.length || 0) === 3);
  const [busy, setBusy] = useState(false);
  if (!t) return null;
  const g = t.games_per_set;
  const won = (i: number) => (sets[i][0] > sets[i][1] ? 0 : sets[i][1] > sets[i][0] ? 1 : -1);
  const split = won(0) >= 0 && won(1) >= 0 && won(0) !== won(1);   // one set each: a deciding set is needed
  const shown = t.sets_best_of === 1 ? 1 : split || third ? 3 : 2;
  const set = (i: number, k: 0 | 1, v: number) => setSets((prev) => prev.map((s, j) => (j === i ? (k === 0 ? [v, s[1]] : [s[0], v]) : s)) as [number, number][]);
  const save = async () => {
    if (busy) return; setBusy(true);
    const score = sets.slice(0, shown).map((s) => (mine === m.entry_a ? [s[0], s[1]] : [s[1], s[0]]));
    const r = desk ? await supabase.rpc('set_score', { p_match: m.id, p_status: 'confirmed', p_score: score }) : await supabase.rpc('report_score', { p_match: m.id, p_score: score });
    setBusy(false);
    if (r.error) { toast(errMsg(r.error)); return; }
    await onDone(); toast(desk ? 'Score set.' : 'Sent. The other pair confirms it.'); onClose();
  };
  const usName = desk ? pairName(td, entryById(td, mine)) : 'You', themName = pairName(td, entryById(td, other));
  return (
    <Sheet onClose={onClose} labelledBy="sc-h">
      <SheetHead id="sc-h" eyebrow={`${t.name} · ${fmt(m.day)} ${hm(m.start_time)}`} title={desk ? 'Set the score' : 'How did it go?'} onClose={onClose} />
      <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>Games per set, {usName.toLowerCase() === 'you' ? 'you' : usName} first, then {themName}.</p>
      {sets.slice(0, shown).map((s, i) => (
        <div className="panel" key={i}><h3>Set {i + 1}{i === 2 ? ' · or a super tie-break' : ''}</h3>
          <Stepper label={usName} value={s[0]} min={0} max={i === 2 ? 20 : t.tiebreak ? g + 1 : g + 8} onChange={(v) => set(i, 0, v)} />
          <Stepper label={themName} value={s[1]} min={0} max={i === 2 ? 20 : t.tiebreak ? g + 1 : g + 8} onChange={(v) => set(i, 1, v)} />
        </div>
      ))}
      {t.sets_best_of === 3 && shown === 2 && <button className="btn sm" style={{ alignSelf: 'flex-start' }} onClick={() => setThird(true)}>+ Add a deciding set</button>}
      {t.sets_best_of === 3 && shown === 3 && !split && <button className="btn sm" style={{ alignSelf: 'flex-start' }} onClick={() => { setThird(false); setSets(sets.map((x, j) => (j === 2 ? [0, 0] : x)) as [number, number][]); }}>Remove the third set</button>}
      {split && <p className="muted" style={{ margin: 0, fontSize: 13 }}>One set each, so the third set decides. Enter it as a full set or a super tie-break to 10.</p>}
      <p className="muted" style={{ margin: 0, fontSize: 13 }}>A set ends at {g} games with two clear{t.tiebreak ? `, or ${g + 1}–${g} with the tie-break` : ', or goes on until one pair is two games ahead'}. A deciding third set can be a super tie-break to 10.{desk ? '' : ' The other pair gets a notice to confirm. Points move when the desk closes the tournament.'}</p>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy || sets.slice(0, shown).some((x) => x[0] === x[1])} onClick={save}>{desk ? 'Set score' : 'Send score'}</button></div></div>
    </Sheet>
  );
}

function DisputeSheet({ m, onClose, onDone }: { m: Match; onClose: () => void; onDone: () => Promise<void> }) {
  const { toast } = useApp();
  const [note, setNote] = useState(''); const [busy, setBusy] = useState(false);
  const go = async () => {
    if (busy) return; setBusy(true);
    const r = await supabase.rpc('confirm_score', { p_match: m.id, p_ok: false, p_note: note.trim() || null });
    setBusy(false);
    if (r.error) { toast(errMsg(r.error)); return; }
    await onDone(); toast('Noted. The desk will settle the score.'); onClose();
  };
  return (
    <Sheet onClose={onClose} labelledBy="dp-h">
      <SheetHead id="dp-h" title="What was the score?" onClose={onClose} />
      <div className="field"><label htmlFor="dp-note">Your version</label><input type="text" id="dp-note" autoFocus placeholder="e.g. 6-4 7-6, not 6-4 6-3" value={note} onChange={(e) => setNote(e.target.value)} /></div>
      <p className="muted" style={{ margin: 0, fontSize: 13 }}>The other pair is told, and the desk sets the final score.</p>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy} onClick={go}>Dispute</button></div></div>
    </Sheet>
  );
}

// standings of a division with each player's points change once the tournament is closed
export function ResultsTable({ td, t, d }: { td: TData; t: Tournament; d: Division }) {
  const rows = standings(td, d);
  if (!rows.length) return null;
  const closed = t.status === 'finished';
  const pts = (cid: string) => { const x = deltaOf(td, t, cid); return x === undefined ? '' : signed(x); };
  return (
    <div style={{ marginTop: 6 }}>
      <div className="eyebrow">{d.name}</div>
      {rows.map((r, i) => (
        <div className="brow" key={r.entry.id} style={{ padding: '4px 0', fontSize: 13.5 }}>
          <span><span className="num" style={{ display: 'inline-block', width: 18 }}>{i + 1}</span>{pairName(td, r.entry)}{closed && <span className="muted"> · {firstOf(td, r.entry.p1)} {pts(r.entry.p1)}, {firstOf(td, r.entry.p2)} {pts(r.entry.p2)}</span>}</span>
          <span className="num muted">{r.wins}–{r.played - r.wins}{r.sets || r.games ? ` · sets ${signed(r.sets)} · games ${signed(r.games)}` : ''}</span>
        </div>
      ))}
    </div>
  );
}

function Rankings({ td }: { td: TData }) {
  const me = td.me; if (!me || !td.ranking.length) return null;
  const inList = td.ranking.some((r) => r.id === me.id);
  return (
    <div className="panel"><h3>Ranking · {me.country}</h3>
      {td.ranking.map((r) => (
        <div className="brow" key={r.id} style={{ padding: '4px 0', fontSize: 13.5, fontWeight: r.id === me.id ? 700 : 400 }}>
          <span><span className="num" style={{ display: 'inline-block', width: 30 }}>{r.rank}</span>{r.name} <span className="muted num" style={{ fontSize: 12 }}>{r.tag}</span>{r.city ? <span className="muted"> · {r.city}</span> : null}</span>
          <span className="num">{r.rating} <span className="muted" style={{ fontSize: 12 }}>· {r.matches_played} m</span></span>
        </div>
      ))}
      {!inList && td.myRank && <p className="muted" style={{ margin: '8px 0 0', fontSize: 13 }}>You are #{td.myRank}.</p>}
    </div>
  );
}
