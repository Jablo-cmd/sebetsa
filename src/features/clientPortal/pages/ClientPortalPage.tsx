import { useEffect, useState } from 'react';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { LoadingBlock } from '@/components/ui/LoadingBlock';
import { clientPortalService } from '@/features/clientPortal/services/clientPortalService';
import type { PortalContract, PortalSite, PortalSla } from '@/features/clientPortal/services/clientPortalService';
import { describeTarget, slaStatus } from '@/features/clientPortal/utils/slaStatus';
import { getDbErrorMessage } from '@/lib/dbErrors';

const STATUS_LABEL = { meeting: 'Meeting target', missed: 'Below target', no_data: 'No measurement yet' } as const;

/** Read-only view for a client's own sites, contracts and service levels. */
export function ClientPortalPage() {
  const [sites, setSites] = useState<PortalSite[]>([]);
  const [contracts, setContracts] = useState<PortalContract[]>([]);
  const [slas, setSlas] = useState<PortalSla[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    Promise.all([clientPortalService.getSites(), clientPortalService.getContracts(), clientPortalService.getSlas()])
      .then(([s, c, l]) => {
        if (cancelled) return;
        setSites(s);
        setContracts(c);
        setSlas(l);
      })
      .catch((err) => !cancelled && setError(getDbErrorMessage(err, 'Failed to load your portal.')))
      .finally(() => !cancelled && setLoading(false));
    return () => {
      cancelled = true;
    };
  }, []);

  return (
    <PageContainer>
      <PageHeader title="Client portal" description="Your sites, contracts and service levels. This view is read-only." />
      <ErrorAlert message={error} />
      {loading ? (
        <LoadingBlock label="Loading…" />
      ) : (
        <div className="mt-6 flex flex-col gap-8">
          <section aria-labelledby="portal-sites">
            <h2 id="portal-sites" className="text-lg font-semibold text-content-primary">Sites</h2>
            {sites.length === 0 ? (
              <p className="mt-2 text-sm text-content-secondary">No sites are linked to your account yet. Contact your service provider.</p>
            ) : (
              <ul className="mt-2 divide-y divide-border rounded-lg border border-border text-sm">
                {sites.map((s) => (
                  <li key={s.id} className="px-3 py-2">
                    <p className="font-medium text-content-primary">{s.name}</p>
                    <p className="text-xs text-content-secondary">{[s.address, s.status].filter(Boolean).join(' · ')}</p>
                  </li>
                ))}
              </ul>
            )}
          </section>

          <section aria-labelledby="portal-contracts">
            <h2 id="portal-contracts" className="text-lg font-semibold text-content-primary">Contracts</h2>
            {contracts.length === 0 ? (
              <p className="mt-2 text-sm text-content-secondary">No contracts to show.</p>
            ) : (
              <ul className="mt-2 divide-y divide-border rounded-lg border border-border text-sm">
                {contracts.map((c) => (
                  <li key={c.id} className="px-3 py-2">
                    <p className="font-medium text-content-primary">{c.contractNumber}</p>
                    <p className="text-xs text-content-secondary">
                      {c.startDate} to {c.endDate ?? 'ongoing'} · {c.status}
                    </p>
                  </li>
                ))}
              </ul>
            )}
          </section>

          <section aria-labelledby="portal-sla">
            <h2 id="portal-sla" className="text-lg font-semibold text-content-primary">Service levels</h2>
            {slas.length === 0 ? (
              <p className="mt-2 text-sm text-content-secondary">No service levels have been agreed yet.</p>
            ) : (
              <ul className="mt-2 divide-y divide-border rounded-lg border border-border text-sm">
                {slas.map((l) => (
                  <li key={l.id} className="flex items-center justify-between gap-3 px-3 py-2">
                    <div>
                      <p className="font-medium text-content-primary">{l.name}</p>
                      <p className="text-xs text-content-secondary">
                        Target {describeTarget(l)}
                        {l.latestMeasured !== null ? ` · latest ${l.latestMeasured} (to ${l.latestPeriodEnd})` : ''}
                      </p>
                    </div>
                    <span className="text-xs font-medium text-content-primary">{STATUS_LABEL[slaStatus(l, l.latestMeasured)]}</span>
                  </li>
                ))}
              </ul>
            )}
          </section>
        </div>
      )}
    </PageContainer>
  );
}
