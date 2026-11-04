import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import App from './App';
import './styles.css';

// Phones: size the app to the visible viewport as the browser reports it (iOS places the layout viewport differently
// on pages that do not scroll), so the tab bar always sits at the bottom of the screen.
const fit = () => { const h = window.visualViewport?.height || window.innerHeight; document.documentElement.style.setProperty('--app-h', h + 'px'); };
fit(); window.addEventListener('resize', fit); window.visualViewport?.addEventListener('resize', fit); window.visualViewport?.addEventListener('scroll', fit);

createRoot(document.getElementById('root')!).render(<StrictMode><App /></StrictMode>);

if ('serviceWorker' in navigator && import.meta.env.PROD) {
  window.addEventListener('load', () => { navigator.serviceWorker.register('/sw.js').catch(() => {}); });
}
