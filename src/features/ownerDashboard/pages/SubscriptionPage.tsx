import { Link } from 'react-router-dom';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { SubscriptionPanel } from '@/features/ownerDashboard/components/SubscriptionPanel';

/** Your organisation's own plan and invoices. The database refuses anyone who is not an organisation administrator. */
export function SubscriptionPage() {
  return (
    <PageContainer>
      <p className="mb-2 text-sm"><Link to="/dashboard" className="focus-ring rounded text-brand-600 hover:underline">← Dashboard</Link></p>
      <PageHeader title="Subscription and billing" description="Your plan, renewal date and invoices. Plan changes are made by Auris Nexus." />
      <div className="mt-4"><SubscriptionPanel /></div>
    </PageContainer>
  );
}
