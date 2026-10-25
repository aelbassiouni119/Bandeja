import type { ReactNode } from 'react';
import { NavLink } from 'react-router-dom';
import { Avatar, BrandMark, Icon } from './kit';

export type NavItem = { to: string; label: string; icon: string; badge?: number; alert?: boolean };

// Sidebar on desktop, top bar + bottom tab bar on phones (see styles.css).
export function Shell({ section, nav, me, children }: { section: string; nav: NavItem[]; me: { name: string; photo: string | null; sub: string; to: string }; children: ReactNode }) {
  return (
    <>
      <header className="topbar">
        <div className="bar-in">
          <div className="brand"><BrandMark /><b>Bandeja</b></div>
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
