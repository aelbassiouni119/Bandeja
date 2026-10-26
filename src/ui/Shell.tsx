import type { ReactNode } from 'react';
import { NavLink } from 'react-router-dom';
import { useApp } from '../lib/store';
import { Avatar, BrandMark, Icon } from './kit';

export type NavItem = { to: string; label: string; icon: string; badge?: number; alert?: boolean };

// Sidebar on desktop, top bar + bottom tab bar on phones (see styles.css).
export function Shell({ section, nav, me, children }: { section: string; nav: NavItem[]; me: { name: string; photo: string | null; sub: string; to: string }; children: ReactNode }) {
  return (
    <>
      <header className="topbar">
        <div className="bar-in">
          <div className="brand"><BrandMark /><b>Bandeja</b></div>
          <ViewSwitch />
          <NavLink to={me.to} className="me" aria-label="Your settings">
            <Avatar name={me.name} path={me.photo} />
            <span className="who"><b>{me.name}</b><span>{me.sub}</span></span>
          </NavLink>
        </div>
        <nav className="tabs" aria-label="Sections">
          <span className="navlbl">{section}</span>
          {nav.map((n) => (
            <NavLink key={n.to} to={n.to} className="nav">
              <Icon n={n.icon} /><span>{n.label}</span>
              {!!n.badge && <span className={'count' + (n.alert ? ' alert' : '')}>{n.badge}</span>}
            </NavLink>
          ))}
        </nav>
      </header>
      <main>{children}</main>
    </>
  );
}

// Shown only to logins that are both coach (or admin) and player of the same coach, e.g. for testing.
function ViewSwitch() {
  const { d, setView } = useApp();
  if (!d.canSwitch) return null;
  return (
    <div className="seg" role="group" aria-label="Side of the app">
      <button type="button" aria-pressed={d.role === 'coach'} onClick={() => setView('coach')}>Coach</button>
      <button type="button" aria-pressed={d.role === 'player'} onClick={() => setView('player')}>Player</button>
    </div>
  );
}
