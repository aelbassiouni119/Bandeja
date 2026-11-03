import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useDesk } from '../lib/store';
import { courtName, divisionsOf, entriesOf, entryById, fmtDays, pairName, placeName, toLocalInput, useTournaments, type TData } from '../lib/tournaments';
import type { Division, Tournament } from '../lib/types';
import { errMsg, fmt, fmtDT, hm, TIMES } from '../lib/util';
import { Sheet, SheetHead, Switch } from '../ui/kit';

type DivDraft = { name: string; min: string; max: string; pairs: string };
const STATUS: Record<Tournament['status'], string> = { draft: 'Draft', open: 'Open for registration', closed: 'Registration closed', generated: 'Matches set', finished: 'Finished' };

// The desk runs tournaments at its places: create, publish, watch the pairs come in, generate the matches.
export function TournamentsPage() {
  const { d } = useDesk();
  const { td, err, reload } = useTournaments();
  const [creating, setCreating] = useState(false);
  const [editing, setEditing] = useState<Tournament | null>(null);
  if (err) return <p className="err">{err}</p>;
  if (!td) return <p className="muted">Loading…</p>;
  const myPlaceIds = d.places.map((p) => p.id);
  const mine = td.tournaments.filter((t) => myPlaceIds.includes(t.place_id));
  const groups: [string, Tournament[]][] = [['Running', mine.filter((t) => t.status === 'generated')], ['Taking registrations', mine.filter((t) => t.status === 'open' || t.status === 'closed')], ['Drafts', mine.filter((t) => t.status === 'draft')], ['Finished', mine.filter((t) => t.status === 'finished')]];
  return (
    <div className="stack-v">
      <div className="head-row"><div><h2 className="h2">Tournaments</h2><p className="muted sub">{d.providers[0]?.name}{d.providers[0]?.country ? ` · ${d.providers[0].country}` : ''}</p></div>
        <button className="btn primary" onClick={() => setCreating(true)}>New tournament</button></div>
      {!mine.length && <p className="empty">No tournaments yet. Create one: pick the days, the courts and the divisions, then publish it.</p>}
      {groups.map(([label, list]) => list.length > 0 && (
        <div key={label}><div className="eyebrow" style={{ marginBottom: 8 }}>{label}</div>
          {list.map((t) => <TournamentPanel key={t.id} td={td} t={t} reload={reload} onEdit={() => setEditing(t)} />)}</div>
      ))}
      {creating && <TournamentSheet td={td} onClose={() => setCreating(false)} onSaved={reload} />}
      {editing && <TournamentSheet td={td} t={editing} onClose={() => setEditing(null)} onSaved={reload} />}
    </div>
  );
}

function TournamentPanel({ td, t, reload, onEdit }: { td: TData; t: Tournament; reload: () => Promise<void>; onEdit: () => void }) {
  const { toast } = useDesk();
  const [busy, setBusy] = useState(false);
  const call = async (fn: string, args: Record<string, unknown>, ok: string) => {
    if (busy) return; setBusy(true);
    const r = await supabase.rpc(fn, args); setBusy(false);
    if (r.error) toast(errMsg(r.error)); else { await reload(); toast(typeof r.data === 'number' ? ok.replace('{n}', String(r.data)) : ok); }
  };
  const divs = divisionsOf(td, t);
  const ms = td.matches.filter((m) => m.tournament_id === t.id);
  return (
    <div className="panel">
      <h3>{t.name} <span className={'pill ' + (t.status === 'open' ? 'open' : 'planned')}>{STATUS[t.status]}</span></h3>
      <div className="muted" style={{ fontSize: 13.5 }}>{placeName(td, t)} · {fmtDays(t.days, fmt)} · {hm(t.day_start)}–{hm(t.day_end)} · {t.court_ids.length} court{t.court_ids.length === 1 ? '' : 's'} · {t.match_minutes} min · best of {t.sets_best_of}, {t.games_per_set} games{t.tiebreak ? ', tie-break' : ''} · register until {fmtDT(t.registration_until)}</div>
      {divs.map((dv) => <DivisionRows key={dv.id} td={td} dv={dv} />)}
      {ms.length > 0 && <div style={{ marginTop: 10 }}><div className="eyebrow">Schedule</div>
        {ms.map((m) => <div className="uprow" key={m.id} style={{ fontSize: 13.5 }}><b>{fmt(m.day)}</b> <span className="num">{hm(m.start_time)}</span> · {courtName(td, m.court_id)} · {divs.find((x) => x.id === m.division_id)?.name} R{m.round} · {pairName(td, entryById(td, m.entry_a))} vs {pairName(td, entryById(td, m.entry_b))}</div>)}
      </div>}
      <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap', marginTop: 10 }}>
        {t.status === 'draft' && <><button className="btn sm" onClick={onEdit}>Edit</button>
          <button className="btn sm" disabled={busy} onClick={() => call('delete_tournament', { p_id: t.id }, 'Draft deleted')}>Delete</button>
          <button className="btn sm primary" disabled={busy} onClick={() => call('publish_tournament', { p_id: t.id }, 'Published. Players in your country can register.')}>Publish</button></>}
        {t.status === 'open' && <button className="btn sm" disabled={busy} onClick={() => call('close_registration', { p_id: t.id }, 'Registration closed')}>Close registration now</button>}
        {t.status === 'closed' && <button className="btn sm primary" disabled={busy} onClick={() => call('generate_matches', { p_tournament: t.id }, '{n} matches scheduled. Courts are blocked, players were told.')}>Generate matches</button>}
        {t.status === 'generated' && <span className="muted" style={{ fontSize: 13 }}>Scores and closing come with the next update.</span>}
      </div>
    </div>
  );
}

function DivisionRows({ td, dv }: { td: TData; dv: Division }) {
  const es = entriesOf(td, dv);
  const avg = (p1: string, p2: string) => Math.round(((td.cards[p1]?.rating || 0) + (td.cards[p2]?.rating || 0)) / 2);
  return (
    <div style={{ marginTop: 8 }}>
      <div className="brow" style={{ padding: '4px 0' }}><b>{dv.name}</b><span className="muted" style={{ fontSize: 13 }}>{dv.min_rating}–{dv.max_rating} points · {es.filter((e) => e.status === 'accepted').length} of {dv.max_pairs} pairs{es.some((e) => e.status === 'pending') ? ` · ${es.filter((e) => e.status === 'pending').length} waiting for a partner` : ''}</span></div>
      {es.map((e) => <div className="muted" key={e.id} style={{ fontSize: 13, padding: '2px 0' }}>{pairName(td, e)} <span className="num">{avg(e.p1, e.p2)}</span>{e.status === 'pending' ? ' · partner not answered yet' : ''}</div>)}
    </div>
  );
}

function TournamentSheet({ td, t, onClose, onSaved }: { td: TData; t?: Tournament; onClose: () => void; onSaved: () => Promise<void> }) {
  const { d, toast, today } = useDesk();
  const places = d.places;
  const [place, setPlace] = useState(t?.place_id || places[0]?.id || '');
  const [name, setName] = useState(t?.name || '');
  const [days, setDays] = useState<string[]>(t?.days || [today]);
  const [start, setStart] = useState(t ? hm(t.day_start) : '09:00'); const [end, setEnd] = useState(t ? hm(t.day_end) : '18:00');
  const courtsHere = d.courts.filter((c) => c.place_id === place);
  const [courts, setCourts] = useState<string[]>(t?.court_ids || courtsHere.map((c) => c.id));
  const [minutes, setMinutes] = useState(String(t?.match_minutes || 60));
  const [bestOf, setBestOf] = useState(String(t?.sets_best_of || 3)); const [games, setGames] = useState(String(t?.games_per_set || 6)); const [tb, setTb] = useState(t?.tiebreak ?? true);
  const [until, setUntil] = useState(t ? toLocalInput(t.registration_until) : '');
  const [divs, setDivs] = useState<DivDraft[]>(t ? divisionsOf(td, t).map((x) => ({ name: x.name, min: String(x.min_rating), max: String(x.max_rating), pairs: String(x.max_pairs) })) : [{ name: 'Division 1', min: '1100', max: '9999', pairs: '4' }, { name: 'Division 2', min: '0', max: '1100', pairs: '4' }]);
  const [busy, setBusy] = useState(false);
  const pickPlace = (id: string) => { setPlace(id); setCourts(d.courts.filter((c) => c.place_id === id).map((c) => c.id)); };
  const setDiv = (i: number, k: keyof DivDraft, v: string) => setDivs(divs.map((x, j) => (j === i ? { ...x, [k]: v } : x)));
  const save = async () => {
    if (busy) return; setBusy(true);
    const args = { p_name: name.trim(), p_days: days.filter(Boolean), p_start: start, p_end: end, p_courts: courts, p_minutes: Number(minutes), p_best_of: Number(bestOf), p_games: Number(games), p_tiebreak: tb,
      p_until: until ? new Date(until).toISOString() : null, p_divisions: divs.map((x) => ({ name: x.name.trim() || 'Division', min: Number(x.min) || 0, max: Number(x.max) || 9999, pairs: Number(x.pairs) || 4 })) };
    const r = t ? await supabase.rpc('update_tournament', { p_id: t.id, ...args }) : await supabase.rpc('create_tournament', { p_provider: d.admin.provider_id, p_place: place, ...args });
    setBusy(false);
    if (r.error) { toast(errMsg(r.error)); return; }
    await onSaved(); toast(t ? 'Saved' : 'Draft saved. Publish it when it is ready.'); onClose();
  };
  return (
    <Sheet onClose={onClose} labelledBy="tn-h">
      <SheetHead id="tn-h" eyebrow={t ? 'Draft' : 'New'} title={t ? t.name : 'New tournament'} onClose={onClose} />
      <div className="field"><label htmlFor="tn-name">Name</label><input type="text" id="tn-name" autoFocus={!t} value={name} onChange={(e) => setName(e.target.value)} placeholder="Autumn Open" /></div>
      {!t && places.length > 1 && <div className="field"><label htmlFor="tn-place">Place</label><select id="tn-place" value={place} onChange={(e) => pickPlace(e.target.value)}>{places.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}</select></div>}
      <div className="field"><span className="lbl">Days</span>
        {days.map((dy, i) => <div key={i} style={{ display: 'flex', gap: 6 }}><input type="date" value={dy} min={today} onChange={(e) => setDays(days.map((x, j) => (j === i ? e.target.value : x)))} />{days.length > 1 && <button className="btn sm" onClick={() => setDays(days.filter((_, j) => j !== i))}>×</button>}</div>)}
        <button className="btn sm" style={{ alignSelf: 'flex-start' }} onClick={() => setDays([...days, days[days.length - 1]])}>+ Add a day</button></div>
      <div className="row2">
        <div className="field"><label htmlFor="tn-start">From</label><select id="tn-start" value={start} onChange={(e) => setStart(e.target.value)}>{TIMES.map((x) => <option key={x}>{x}</option>)}</select></div>
        <div className="field"><label htmlFor="tn-end">Until</label><select id="tn-end" value={end} onChange={(e) => setEnd(e.target.value)}>{TIMES.concat('23:00').map((x) => <option key={x}>{x}</option>)}</select></div>
      </div>
      <div className="field"><span className="lbl">Courts</span><div className="pick">{courtsHere.map((c) => <button key={c.id} type="button" aria-pressed={courts.includes(c.id)} onClick={() => setCourts(courts.includes(c.id) ? courts.filter((x) => x !== c.id) : [...courts, c.id])}>{c.name}</button>)}</div></div>
      <div className="row2">
        <div className="field"><label htmlFor="tn-min">Match length</label><select id="tn-min" value={minutes} onChange={(e) => setMinutes(e.target.value)}>{['45', '60', '75', '90', '120'].map((x) => <option key={x} value={x}>{x} min</option>)}</select></div>
        <div className="field"><label htmlFor="tn-bo">Sets</label><select id="tn-bo" value={bestOf} onChange={(e) => setBestOf(e.target.value)}><option value="1">One set</option><option value="3">Best of 3</option></select></div>
      </div>
      <div className="row2">
        <div className="field"><label htmlFor="tn-g">Games per set</label><select id="tn-g" value={games} onChange={(e) => setGames(e.target.value)}>{['4', '6', '9'].map((x) => <option key={x} value={x}>{x}</option>)}</select></div>
        <div className="srow-set"><b>Tie-break at {games}–{games}</b><Switch on={tb} label="Tie-break" onChange={setTb} /></div>
      </div>
      <div className="field"><label htmlFor="tn-until">Register until</label><input type="datetime-local" id="tn-until" value={until} onChange={(e) => setUntil(e.target.value)} /></div>
      <div className="field"><span className="lbl">Divisions</span>
        {divs.map((x, i) => (
          <div key={i} style={{ display: 'grid', gridTemplateColumns: '2fr 1fr 1fr 1fr auto', gap: 6, alignItems: 'center' }}>
            <input type="text" aria-label="Division name" value={x.name} onChange={(e) => setDiv(i, 'name', e.target.value)} />
            <input type="number" aria-label="Minimum points" value={x.min} onChange={(e) => setDiv(i, 'min', e.target.value)} />
            <input type="number" aria-label="Maximum points" value={x.max} onChange={(e) => setDiv(i, 'max', e.target.value)} />
            <input type="number" aria-label="Pairs" value={x.pairs} min={2} onChange={(e) => setDiv(i, 'pairs', e.target.value)} />
            <button className="btn sm" disabled={divs.length === 1} onClick={() => setDivs(divs.filter((_, j) => j !== i))}>×</button>
          </div>
        ))}
        <span className="help">Name · minimum points · maximum points · pairs. Each player needs the minimum; the pair's average must be under the maximum.</span>
        <button className="btn sm" style={{ alignSelf: 'flex-start' }} onClick={() => setDivs([...divs, { name: `Division ${divs.length + 1}`, min: '0', max: '9999', pairs: '4' }])}>+ Add a division</button></div>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy || name.trim().length < 2 || !courts.length || !until} onClick={save}>{t ? 'Save' : 'Save draft'}</button></div></div>
    </Sheet>
  );
}
