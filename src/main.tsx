import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { App } from '@/App';
import { installGlobalErrorHandlers } from '@/lib/errorReporting';
import '@/styles/index.css';

installGlobalErrorHandlers();

/**
 * After a new deploy, a tab that was opened before it still points at page
 * files that no longer exist, so the next screen never loads and the spinner
 * spins forever. Vite reports that as `vite:preloadError`: reload once to pick
 * up the new version (guarded so a genuinely broken file can't reload-loop).
 */
window.addEventListener('vite:preloadError', (event) => {
  const key = 'sebetsa-chunk-reload';
  const last = Number(sessionStorage.getItem(key) ?? 0);
  if (Date.now() - last > 30_000) {
    sessionStorage.setItem(key, String(Date.now()));
    event.preventDefault();
    window.location.reload();
  }
});

const container = document.getElementById('root');

if (!container) {
  throw new Error('Root element with id "root" was not found.');
}

createRoot(container).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
