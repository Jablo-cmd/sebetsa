import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { InfoPanel } from '@/features/dashboard/components/DashboardPrimitives';
import { setupService } from '@/features/onboarding/services/setupService';
import { setupProgress, setupSteps } from '@/features/onboarding/utils/setupSteps';
import type { SetupStep } from '@/features/onboarding/utils/setupSteps';

/** "Getting started" card for an organisation administrator. Disappears when every step is done, or if the counts cannot be read. */
export function SetupChecklist({ tenantId, profileId }: { tenantId: string; profileId: string }) {
  const [steps, setSteps] = useState<SetupStep[] | null>(null);

  useEffect(() => {
    let cancelled = false;
    setupService
      .getCounts(tenantId, profileId)
      .then((c) => !cancelled && setSteps(setupSteps(c)))
      .catch(() => !cancelled && setSteps(null));
    return () => {
      cancelled = true;
    };
  }, [tenantId, profileId]);

  if (!steps) return null;
  const progress = setupProgress(steps);
  if (progress.complete) return null;

  return (
    <InfoPanel title={`Getting started (${progress.done} of ${progress.total})`}>
      <ol className="flex flex-col gap-2 text-sm">
        {steps.map((s) => (
          <li key={s.id} className="flex items-start gap-2">
            <span aria-hidden="true" className={s.done ? 'text-success-600' : 'text-content-tertiary'}>
              {s.done ? '✓' : '○'}
            </span>
            <div>
              {s.done ? (
                <span className="text-content-secondary line-through">{s.label}</span>
              ) : (
                <Link to={s.to} className="focus-ring font-medium text-brand-600 hover:underline">
                  {s.label}
                </Link>
              )}
              {!s.done && <p className="text-xs text-content-secondary">{s.hint}</p>}
            </div>
          </li>
        ))}
      </ol>
    </InfoPanel>
  );
}
