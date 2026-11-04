import { execSync } from 'node:child_process';
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// Build stamp shown in Settings: the git commit and when it was built (Vercel sets the sha; locally we ask git).
const sha = (process.env.VERCEL_GIT_COMMIT_SHA || (() => { try { return execSync('git rev-parse HEAD').toString(); } catch { return 'dev'; } })()).trim().slice(0, 7);
const when = new Date().toISOString().slice(0, 16).replace('T', ' ') + ' UTC';
export default defineConfig({ plugins: [react()], define: { __BUILD__: JSON.stringify(`${sha} · ${when}`) } });
