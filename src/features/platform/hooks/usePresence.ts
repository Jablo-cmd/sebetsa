import { useEffect, useState } from 'react';
import { platformService } from '@/features/platform/services/platformService';
import type { PresenceEntry } from '@/features/platform/services/platformService';

const POLL_MS = 20_000;

/** Platform owner: live list of subscribers, refreshed every 20 seconds. */
export function usePresence(): PresenceEntry[] {
  const [entries, setEntries] = useState<PresenceEntry[]>([]);

  useEffect(() => {
    let mounted = true;
    const load = () => {
      platformService
        .getPresence()
        .then((p) => mounted && setEntries(p))
        .catch(() => undefined);
    };
    load();
    const timer = window.setInterval(load, POLL_MS);
    return () => {
      mounted = false;
      window.clearInterval(timer);
    };
  }, []);

  return entries;
}
