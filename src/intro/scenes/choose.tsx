import { Ball } from './bits';
import type { SceneMod } from './bits';
import { COPY, type Role } from '../copy';
import { E, P, fly, lerp, q } from '../engine';

const ROLES: Role[] = ['player', 'coach', 'desk'];
const ICON: Record<Role, JSX.Element> = {
  player: <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round"><circle cx="12" cy="8" r="4" /><path d="M4 21a8 8 0 0 1 16 0" /></svg>,
  coach: <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round"><rect x="3" y="4" width="18" height="18" rx="2.5" /><path d="M16 2v4M8 2v4M3 10h18" /></svg>,
  desk: <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round"><rect x="3" y="5" width="18" height="14" rx="2" /><path d="M8 5v14M13 5v14M18 5v14" /></svg>,
};

// 8 · "How do you use Bandeja?" — three role cards; the pick only changes the sign-in hint, never a role.
// The cards are real buttons rendered by Intro (they hold state); the scene only animates them in.
export const choose: SceneMod = {
  scene: { key: 'choose', D: 1.2, loop: false, draw(sl, t) {
    sl.querySelectorAll<HTMLElement>('.intro-role').forEach((r, i) => fly(r, t, 0.25 + i * 0.1, 0.45, { y: 18 }));
    const b = q(sl, 'ball'), k = P(t, 0, 1.1, E.out);
    if (b) { b.style.transform = `translate(${lerp(80, 0, k)}px,${lerp(-60, 0, k) + (t > 1.1 ? Math.sin((t - 1.1) * 1.3) * 5 : 0)}px) rotate(${t * 240}deg)`; b.style.opacity = '0.9'; }
  } },
  Markup: ({ chosen, onPick, headingId }) => (
    <div className="intro-choose" role="radiogroup" aria-labelledby={headingId}>
      {ROLES.map((r) => (
        <button key={r} type="button" className="intro-role" data-role={r} aria-pressed={chosen === r} aria-describedby={chosen === r ? `intro-hint-${r}` : undefined} onClick={() => onPick(r)}>
          <span className="ic" aria-hidden="true">{ICON[r]}</span>
          <span><b>{COPY.roles[r].title}</b><span className="d">{COPY.roles[r].line}</span><span className="how" id={`intro-hint-${r}`} hidden={chosen !== r}>{COPY.roles[r].hint}</span></span>
        </button>
      ))}
    </div>
  ),
};

export const ChooseBall = () => <Ball style={{ left: 340, top: 16, width: 22, height: 22, margin: '-11px 0 0 -11px' }} />;
