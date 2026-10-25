import { Link } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { useApp } from '../lib/store';
import { first, rel } from '../lib/util';
import { nameOf, photoOf } from '../lib/derive';
import { Avatar } from '../ui/kit';
import type { Ask } from '../lib/types';

export function AsksPage() {
  const { d, today, run } = useApp();
  const sorted = [...d.asks].sort((a, b) => b.created_at.localeCompare(a.created_at));
  const open = sorted.filter((a) => a.status === 'open'), planned = sorted.filter((a) => a.status === 'planned').slice(0, 30);
  const item = (a: Ask) => {
    const name = nameOf(d, a.player_id);
    return (
      <div className="req" key={a.id}><Avatar name={name} path={photoOf(d, a.player_id)} />
        <div className="body">
          <div style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap' }}><b>{name}</b><span className="muted" style={{ fontSize: 12.5 }}>{rel(a.created_at.slice(0, 10), today)}</span><span className={'pill ' + a.status}>{a.status === 'open' ? 'Open' : 'Planned'}</span></div>
          <div style={{ marginTop: 4 }}>“{a.text}”</div>
          <div className="acts">
            {a.status === 'open' ? <button className="btn sm primary" onClick={() => run(() => supabase.from('asks').update({ status: 'planned' }).eq('id', a.id), 'Marked as planned')}>Mark as planned</button>
              : <button className="btn sm" onClick={() => run(() => supabase.from('asks').update({ status: 'open' }).eq('id', a.id), 'Reopened')}>Reopen</button>}
            <Link className="btn sm" to={'/players/' + a.player_id}>Open {first(name)}</Link>
          </div>
        </div>
      </div>
    );
  };
  return (
    <div className="stack-v" style={{ maxWidth: 760 }}>
      <div><h2 className="h2">Player asks</h2><p className="muted sub">What your players want to work on. Mark one as planned once it's in a session.</p></div>
      <div className="panel"><h3>Open <span className="pill open">{open.length}</span></h3>{open.length ? open.map(item) : <p className="empty">Nothing open.</p>}</div>
      {planned.length > 0 && <div className="panel"><h3>Planned</h3>{planned.map(item)}</div>}
    </div>
  );
}
