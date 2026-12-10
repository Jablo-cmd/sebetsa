import { useCallback, useEffect, useRef, useState } from 'react';

/**
 * Loads data and keeps it fresh. Operational figures (attendance, incidents)
 * must not drift stale, so the dashboard re-reads every minute while the tab
 * is visible, again when the tab regains focus, and on demand. A late reply
 * for an older request never overwrites a newer one.
 */
export function useLive<T>(load: () => Promise<T>, deps: unknown[], refreshMs = 60_000) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [updatedAt, setUpdatedAt] = useState<Date | null>(null);
  const seq = useRef(0);

  const run = useCallback(async (quiet: boolean) => {
    const mine = ++seq.current;
    if (!quiet) setLoading(true);
    try {
      const result = await load();
      if (mine !== seq.current) return;
      setData(result);
      setError(null);
      setUpdatedAt(new Date());
    } catch (e) {
      if (mine !== seq.current) return;
      setError(e instanceof Error ? e.message : 'Could not load this data. Please try again.');
    } finally {
      if (mine === seq.current) setLoading(false);
    }
  }, deps); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    void run(false);
    const tick = () => { if (document.visibilityState === 'visible') void run(true); };
    const timer = refreshMs > 0 ? window.setInterval(tick, refreshMs) : undefined;
    document.addEventListener('visibilitychange', tick);
    const counter = seq;
    return () => {
      counter.current++;
      if (timer) window.clearInterval(timer);
      document.removeEventListener('visibilitychange', tick);
    };
  }, [run, refreshMs]);

  return { data, error, loading, updatedAt, refresh: () => run(false) };
}
