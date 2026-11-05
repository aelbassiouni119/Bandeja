import { useEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';
import { errMsg, first, levelFrom, lv, rel, suggestScore } from '../lib/util';
import { Avatar, Breakdown, Sheet, SheetHead } from '../ui/kit';

// Hassan's level test: 7 (editable) skills scored 1–5, with optional 10-ball counts per stage.
export function LevelTest({ pid, fromAdd, onClose }: { pid: string; fromAdd?: boolean; onClose: () => void }) {
  const { d, today, run, toast } = useApp();
  const p = d.players.find((x) => x.id === pid)!;
  const draft = d.drafts.find((x) => x.player_id === pid);
  const only = (o: Record<string, number> | undefined) => Object.fromEntries(Object.entries(o || {}).filter(([k]) => d.skills.some((s) => s.name === k)));   // skills removed since are dropped
  const [scores, setScores] = useState<Record<string, number>>(only(draft?.scores));
  const [fed, setFed] = useState<Record<string, number>>(only(draft?.fed));
  const [press, setPress] = useState<Record<string, number>>(only(draft?.pressure));
  const [fedQ, setFedQ] = useState<Record<string, number>>(only(draft?.fed_quality));
  const [pressQ, setPressQ] = useState<Record<string, number>>(only(draft?.pressure_quality));
  // Every tap is kept: the draft row is written 600 ms after the last change, so closing the sheet loses nothing.
  const dirty = useRef(false), saved = useRef(false);
  // the balls per block are fixed when the test starts, so an old test never reads "10/20" after the setting changes
  const balls = draft?.balls || d.coach.test_balls || 10;
  const row = useRef({});
  row.current = { coach_id: d.coach.id, player_id: pid, scores, fed, pressure: press, fed_quality: fedQ, pressure_quality: pressQ, balls };
  const writeDraft = () => { if (saved.current || !dirty.current) return; supabase.from('test_drafts').upsert(row.current, { onConflict: 'player_id' }).then(() => {}); };
  useEffect(() => {
    if (!dirty.current || saved.current) return;
    const t = window.setTimeout(writeDraft, 600);
    return () => window.clearTimeout(t);
  }, [scores, fed, press, fedQ, pressQ, d.coach.id, pid]);   // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => () => writeDraft(), []);   // closing the sheet writes the last taps at once   // eslint-disable-line react-hooks/exhaustive-deps
  const touch = () => { dirty.current = true; };
  const close = () => { if (!saved.current && (Object.keys(scores).length || Object.keys(fed).length || Object.keys(press).length)) toast(`Paused. Continue ${first(p.name)}'s test from the Players tab.`); onClose(); };
  const [result, setResult] = useState(false);
  const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const skills = d.skills, maxPts = skills.reduce((t, s) => t + s.weight * 5, 0);
  const done = skills.filter((s) => scores[s.name]).length, partial = skills.reduce((t, s) => t + (scores[s.name] || 0) * s.weight, 0);
  const r = levelFrom(scores, skills, d.coach);
  const weights = Object.fromEntries(skills.map((s) => [s.name, s.weight]));
  const bump = (set: typeof setFed, k: string, delta: number, cap = balls) => { touch(); set((o) => ({ ...o, [k]: o[k] == null ? (delta > 0 ? 1 : 0) : Math.min(cap, Math.max(0, o[k] + delta)) })); };

  async function save(apply: boolean) {
    setBusy(true); setErr('');
    try {
      const ins = await supabase.from('assessments').insert({ coach_id: d.coach.id, player_id: pid, day: today, scores, weights, fed, pressure: press, fed_quality: fedQ, pressure_quality: pressQ, balls, total: r.total, max_total: r.max, level: r.level, weak: r.weak });
      if (ins.error) throw ins.error;
      saved.current = true;
      await supabase.from('test_drafts').delete().eq('player_id', pid);
      const ok = await run(async () => {
        if (!apply) return { error: null };
        const a = await supabase.from('players').update({ level: r.level }).eq('id', pid); if (a.error) return a;
        return supabase.from('level_history').upsert({ coach_id: d.coach.id, player_id: pid, day: today, level: r.level }, { onConflict: 'player_id,day' });
      }, apply ? `Level set to ${lv(r.level)}` : 'Level test saved');
      if (ok) onClose();
    } catch (e) { setErr(errMsg(e)); } finally { setBusy(false); }
  }

  if (!skills.length) return (
    <Sheet onClose={close} labelledBy="lt-h"><SheetHead id="lt-h" title="Level test" onClose={close} />
      <p className="empty">Add skills to your level test in Settings first.</p></Sheet>
  );

  if (result) return (
    <Sheet onClose={close} labelledBy="lt-h">
      <SheetHead id="lt-h" eyebrow="Level test result" title={p.name} onClose={close} avatar={<Avatar name={p.name} path={p.photo_path} />} />
      <div className="result"><span className="eyebrow">Suggested level</span><div className="v">{lv(r.level)}</div><div className="muted">{r.total} of {r.max} points · band {r.base}</div></div>
      {r.weak && <p className="flagline">Weakest-link rule applied: {r.weak} is 2 or more points below the rest, so the level drops by 0.5.</p>}
      {r.level > 5 && <p className="flagline">Above level 5, a 1-on-1 test isn't enough. Confirm with match play against players of a known level.</p>}
      <div className="panel"><h3>Breakdown</h3><Breakdown scores={scores} weights={weights} coach /></div>
      {err && <p className="err">{err}</p>}
      <div className="sheet-foot">
        <button type="button" className="btn" onClick={() => setResult(false)}>← Edit scores</button>
        <div className="r">
          {!fromAdd && <button type="button" className="btn" disabled={busy} onClick={() => save(false)}>Save, keep {lv(p.level)}</button>}
          <button type="button" className="btn primary" disabled={busy} onClick={() => save(true)}>Save &amp; set level {lv(r.level)}</button>
        </div>
      </div>
    </Sheet>
  );

  return (
    <Sheet onClose={close} labelledBy="lt-h">
      <SheetHead id="lt-h" eyebrow={draft ? `Level test · continued from ${rel(draft.updated_at.slice(0, 10), today)}` : 'Level test · about 60 min'} title={p.name} onClose={close} avatar={<Avatar name={p.name} path={p.photo_path} />} />
      <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>Your taps are kept. Close any time and continue later from the Players tab.</p>
      <details className="guide"><summary>How to run the test</summary>
        <ol>
          <li>Warm-up, 5–10 min. Rally freely and get a first impression. Don't score yet.</li>
          <li>Fed balls, 15 min. Easy, predictable feeds for each skill to see technique.</li>
          <li>Pressure, 15–20 min. Same skills with more pace, depth and direction changes.</li>
          <li>Live play, 15 min. Patterns or points (2 vs 1, live rallies) for decisions and positioning.</li>
        </ol>
        <p>Feed {balls} balls per drill and count the ones that came back with − and +. After the block, one tap for how they came back: weak, ok or good. The app suggests a score from that; the final 1–5 is yours. Between two descriptions? Take the lower one.</p>
      </details>
      {skills.map((s) => {
        const v = scores[s.name] || 0;
        return (
          <div className="acard" key={s.id}>
            <div className="acard-h"><b>{s.name}</b><span className={'wt' + (s.weight > 1 ? ' x2' : '')}>{s.weight > 1 ? `Counts ×${s.weight}` : '×1'}</span></div>
            <div className="counts">
              {([['Fed balls', fed, setFed, fedQ, setFedQ], ['Pressure', press, setPress, pressQ, setPressQ]] as const).map(([l, obj, set, q, setQ]) => (
                <div className="cnt col" key={l}>
                  <div className="cnt-row"><span>{l}</span><span className="cbtns">
                    <button type="button" className="icon-btn" aria-label={`${l}: one less`} onClick={() => bump(set, s.name, -1)}>−</button>
                    <span className="num">{obj[s.name] == null ? '–' : obj[s.name]}/{balls}</span>
                    <button type="button" className="icon-btn" aria-label={`${l}: one more`} onClick={() => bump(set, s.name, 1)}>+</button>
                  </span></div>
                  <div className="qual" role="group" aria-label={`${l}: how they came back`}>
                    {([[1, 'Weak'], [2, 'OK'], [3, 'Good']] as const).map(([n, lab]) => (
                      <button key={n} type="button" aria-pressed={q[s.name] === n} onClick={() => { touch(); setQ((o) => ({ ...o, [s.name]: n })); }}>{lab}</button>
                    ))}
                  </div>
                </div>
              ))}
            </div>
            {(() => { const sg = suggestScore(fed[s.name], fedQ[s.name], press[s.name], pressQ[s.name], balls); return sg != null && sg !== v ? (
              <button type="button" className="linkbtn" style={{ alignSelf: 'flex-start', fontSize: 13 }} onClick={() => { touch(); setScores({ ...scores, [s.name]: sg }); }}>Suggested from the counts: {sg} · tap to use</button>
            ) : null; })()}
            <div className="five">{[1, 2, 3, 4, 5].map((n) => (
              <button key={n} type="button" className={n === v ? 'on' : ''} title={s.descriptions[n - 1]} aria-label={`${s.name} ${n}: ${s.descriptions[n - 1]}`}
                onClick={() => { touch(); setScores({ ...scores, [s.name]: n }); }}>{n}</button>
            ))}</div>
            <p className="desc">{v ? <><b>{v}</b> · {s.descriptions[v - 1]}</> : 'Final score, mainly from pressure and live play'}</p>
          </div>
        );
      })}
      <div className="asum">
        {done < skills.length ? <>
          <div><div className="eyebrow">Points so far</div><div className="big num">{partial}<span className="muted" style={{ fontSize: 15 }}>/{maxPts}</span></div></div>
          <div className="muted" style={{ flex: 1, fontSize: 13.5, minWidth: 120 }}>{skills.length - done} of {skills.length} skills left to score</div>
          <button type="button" className="btn primary" disabled>See level</button>
        </> : <>
          <div><div className="eyebrow">Level</div><div className="big num">{lv(r.level)}</div></div>
          <div className="muted" style={{ flex: 1, fontSize: 13.5, minWidth: 120 }}>{r.total} of {r.max} points{r.weak ? ' · weakest link −0.5' : ''}</div>
          <button type="button" className="btn primary" onClick={() => setResult(true)}>See result</button>
        </>}
      </div>
    </Sheet>
  );
}
