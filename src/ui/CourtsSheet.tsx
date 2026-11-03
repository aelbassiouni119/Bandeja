import { useEffect, useState } from 'react';
import { useApp } from '../lib/store';
import { addDays, fmt, hm, hoursOf } from '../lib/util';
import { courtsAt } from '../lib/derive';
import { Sheet, SheetHead } from './kit';

const RH = 22;
const mins = (t: string) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5));

// Read-only timetable of the courts for one day: what is taken, by a session or a rental, without names.
export function CourtsSheet({ day: init, onClose }: { day?: string; onClose: () => void }) {
  const { d, today, reload, place: lastPlace } = useApp();
  const [day, setDay] = useState(init || today);
  const [pl, setPl] = useState(lastPlace?.id || d.places[0]?.id || '');
  const place = d.places.find((p) => p.id === pl) || null;
  useEffect(() => { reload(); }, [reload]);   // rentals aren't pushed live to coaches and players
  const [START, END] = hoursOf(place);
  const courts = courtsAt(d, pl || null);
  const n = courts.length, busy = d.busy.filter((b) => b.day === day);
  const hours = [...Array(END - START)].map((_, k) => String(START + k).padStart(2, '0') + ':00');
  return (
    <Sheet onClose={onClose} labelledBy="cs-h">
      <SheetHead id="cs-h" eyebrow={place ? place.name : 'Courts'} title={fmt(day)} onClose={onClose} />
      <div className="daynav">
        <button className="btn sm" onClick={() => setDay(addDays(day, -1))} disabled={day <= today} aria-label="Previous day">‹</button>
        <button className="btn sm" onClick={() => setDay(addDays(day, 1))} aria-label="Next day">›</button>
        {day !== today && <button className="btn sm" onClick={() => setDay(today)}>Today</button>}
        <span className="muted" style={{ fontSize: 13 }}>Grey is taken. White is free.</span>
      </div>
      {d.places.length > 1 && <div className="pick">{d.places.map((p) => <button key={p.id} type="button" aria-pressed={p.id === pl} onClick={() => setPl(p.id)}>{d.providers.length > 1 ? `${d.providers.find((x) => x.id === p.provider_id)?.name} · ` : ''}{p.name}</button>)}</div>}
      {n === 0 ? <p className="empty">No courts set up yet.</p> : (
        <div className="cg-wrap"><div className="cg" style={{ '--n': n, '--rh': RH + 'px' } as React.CSSProperties}>
          <div className="hd" />{courts.map((c) => <div className="hd" key={c.id}>{c.name.replace('Court ', 'C')}</div>)}
          <div className="gut">{hours.map((h) => <span key={h} style={{ height: RH * 2 }}>{h}</span>)}</div>
          {courts.map((c) => (
            <div className="col ro" key={c.id} style={{ height: (END - START) * 2 * RH }}>
              {busy.filter((b) => b.court_id === c.id).map((b, k) => (
                <div key={k} className="blk taken" style={{ top: ((mins(b.start_time) - START * 60) / 30) * RH, height: (b.duration / 30) * RH - 3 }} title={`${hm(b.start_time)} · ${b.duration} min`}>
                  <small>{hm(b.start_time)}</small>
                </div>
              ))}
            </div>
          ))}
        </div></div>
      )}
    </Sheet>
  );
}
