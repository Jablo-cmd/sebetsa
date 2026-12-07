import { useEffect } from 'react';
import { platformService } from '@/features/platform/services/platformService';

const HEARTBEAT_MS = 60_000;

/**
 * Lets the platform owner see that this organization is online. Sends only an
 * "I'm active" ping while the tab is visible: no identity, no page, no data.
 */
export function usePresenceHeartbeat(enabled: boolean): void {
  useEffect(() => {
    if (!enabled) return;

    const beat = () => {
      if (document.visibilityState === 'visible') {
        void platformService.sendHeartbeat().catch(() => undefined);
      }
    };

    beat();
    const timer = window.setInterval(beat, HEARTBEAT_MS);
    document.addEventListener('visibilitychange', beat);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener('visibilitychange', beat);
    };
  }, [enabled]);
}
