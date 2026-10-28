import type { CSSProperties, ReactNode } from 'react';
import type { Role } from '../copy';
import type { Scene } from '../engine';

// What a scene module exports: the engine part and the illustration markup.
export type SceneProps = { chosen: Role | null; onPick: (r: Role) => void; headingId: string };
export type SceneMod = { scene: Scene; Markup: (p: SceneProps) => ReactNode };

// The small logo used inside the mock screens (the real header uses <BrandMark/>).
export const Mark = ({ size = 10, cls = 'i-bm' }: { size?: number; cls?: string }) => (
  <span className={cls}><svg width={size} height={size} viewBox="0 0 22 22" fill="none"><rect x="2.5" y="4.5" width="17" height="13" rx="1" stroke="#fff" strokeWidth="2" /><path d="M11 4.5v13" stroke="#fff" strokeWidth="2.4" /></svg></span>
);

// A 250×520 phone with the app's header. `who` are the initials in the header avatar.
export function Phone({ who, children, style, barStyle }: { who?: string; children: ReactNode; style?: CSSProperties; barStyle?: CSSProperties }) {
  return (
    <div className="i-phone" style={style}><div className="i-scr" data-el="scr">
      <div className="i-island" /><div className="i-sbar" style={barStyle}><span>9:41</span><span>●●●</span></div>
      {who && <div className="i-ahdr"><Mark />Bandeja<span className="i-sav">{who}</span></div>}
      {children}
    </div></div>
  );
}

export const FingerLayer = () => <><div className="i-a i-finger" data-el="finger" /><div className="i-a i-ripple" data-el="ripple" /></>;

const Tick = () => <span className="i-tick"><svg width="9" height="9" viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth="3.5" strokeLinecap="round"><path d="M5 12l4 4 10-10" /></svg></span>;
// An in-app update sliding in from the top of the screen.
export const Toast = ({ text }: { text: string }) => <div className="i-a i-toast" data-el="toast"><Tick /><span>{text}</span></div>;

export const Ball = ({ style }: { style: CSSProperties }) => (
  <div className="i-a i-ball" data-el="ball" style={style}><svg viewBox="0 0 34 34" fill="none"><path d="M5 9c7 3 7 13 0 16M29 9c-7 3-7 13 0 16" stroke="#9e9e9e" strokeWidth="1.6" strokeLinecap="round" /></svg></div>
);

export const Rate = ({ el }: { el: string }) => <span className="i-rate" data-el={el}><span>1</span><span>2</span><span>3</span><span>4</span><span>5</span></span>;

export const rel: CSSProperties = { position: 'relative' };
export const row: CSSProperties = { display: 'flex', justifyContent: 'space-between', alignItems: 'center' };
