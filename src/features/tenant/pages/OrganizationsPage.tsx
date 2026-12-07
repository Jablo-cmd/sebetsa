import { useCallback, useEffect, useState } from 'react';
import { Button } from '@/components/ui/Button';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { LoadingBlock } from '@/components/ui/LoadingBlock';
import { useTenant } from '@/features/tenant/context/tenantContext';
import { OrganizationsTable } from '@/features/tenant/components/OrganizationsTable';
import { BillingModal } from '@/features/platform/components/BillingModal';
import { platformBilling } from '@/features/platform/services/platformService';
import type { Subscription } from '@/features/platform/services/platformService';
import type { Organization } from '@/types/organization.types';
import { CreateOrganizationModal } from '@/features/tenant/components/CreateOrganizationModal';

/**
 * The platform owner's subscriber list. Reachable only by roles with the
 * `platform.view` permission (see RequirePermission on the
 * /organizations route) — tenant-scoped roles already belong to a single
 * organization and never need this page.
 */
export function OrganizationsPage() {
  const { availableOrganizations, availableOrganizationsLoading } = useTenant();

  const [isCreateOpen, setIsCreateOpen] = useState(false);
  const [subscriptions, setSubscriptions] = useState<Subscription[]>([]);
  const [billingFor, setBillingFor] = useState<Organization | null>(null);

  const loadSubscriptions = useCallback(() => {
    platformBilling.listSubscriptions().then(setSubscriptions).catch(() => setSubscriptions([]));
  }, []);

  useEffect(() => {
    loadSubscriptions();
  }, [loadSubscriptions]);

  const handleCreated = () => setIsCreateOpen(false);

  return (
    <PageContainer>
      <PageHeader
        title="Subscribers"
        description="Organizations subscribed to the platform. You see who they are and their status, never their internal data."
        action={
          <Button type="button" onClick={() => setIsCreateOpen(true)}>
            Create organization
          </Button>
        }
      />

      {availableOrganizationsLoading ? (
        <LoadingBlock label="Loading subscribers…" />
      ) : (
        <OrganizationsTable
          organizations={availableOrganizations}
          subscriptions={subscriptions}
          onEditBilling={setBillingFor}
        />
      )}

      <BillingModal
        organizationId={billingFor?.id ?? null}
        organizationName={billingFor?.name ?? ''}
        existing={subscriptions.find((x) => x.organizationId === billingFor?.id) ?? null}
        onClose={() => setBillingFor(null)}
        onSaved={loadSubscriptions}
      />

      <CreateOrganizationModal
        isOpen={isCreateOpen}
        onClose={() => setIsCreateOpen(false)}
        onCreated={handleCreated}
      />
    </PageContainer>
  );
}
