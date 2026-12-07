import { supabase } from '@/lib/supabase';

export interface PlatformRevenue {
  currency: string;
  monthlyRecurring: number;
  pastDue: number;
}

export interface PlatformOverviewData {
  totalSubscribers: number;
  activeSubscribers: number;
  pendingSubscribers: number;
  inactiveSubscribers: number;
  suspendedSubscribers: number;
  trialingCount: number;
  payingCount: number;
  pastDueCount: number;
  revenue: PlatformRevenue[];
}

/**
 * Aggregate-only platform figures (subscriber counts + money). The RPC is
 * restricted to platform administrators and returns no organization records.
 */
async function getOverview(): Promise<PlatformOverviewData> {
  const { data, error } = await supabase.rpc('platform_overview');
  if (error) throw error;
  const row = data?.[0];
  return {
    totalSubscribers: row?.total_subscribers ?? 0,
    activeSubscribers: row?.active_subscribers ?? 0,
    pendingSubscribers: row?.pending_subscribers ?? 0,
    inactiveSubscribers: row?.inactive_subscribers ?? 0,
    suspendedSubscribers: row?.suspended_subscribers ?? 0,
    trialingCount: row?.trialing_count ?? 0,
    payingCount: row?.paying_count ?? 0,
    pastDueCount: row?.past_due_count ?? 0,
    revenue: (row?.revenue ?? []).map((r) => ({
      currency: r.currency,
      monthlyRecurring: Number(r.monthly_recurring),
      pastDue: Number(r.past_due),
    })),
  };
}

export const platformService = { getOverview };

export type SubscriptionStatus = 'trialing' | 'active' | 'past_due' | 'cancelled';

export interface Subscription {
  organizationId: string;
  planName: string;
  status: SubscriptionStatus;
  monthlyAmount: number;
  currency: string;
  renewsAt: string | null;
  billableUnits: number;
  unitLabel: string;
}

async function listSubscriptions(): Promise<Subscription[]> {
  const { data, error } = await supabase.from('subscriptions').select('*');
  if (error) throw error;
  return data.map((r) => ({
    organizationId: r.organization_id,
    planName: r.plan_name,
    status: r.status,
    monthlyAmount: Number(r.monthly_amount),
    currency: r.currency,
    renewsAt: r.renews_at,
    billableUnits: r.billable_units,
    unitLabel: r.unit_label,
  }));
}

async function saveSubscription(input: Subscription): Promise<void> {
  const { error } = await supabase.from('subscriptions').upsert(
    {
      organization_id: input.organizationId,
      plan_name: input.planName,
      status: input.status,
      monthly_amount: input.monthlyAmount,
      currency: input.currency,
      renews_at: input.renewsAt,
      billable_units: input.billableUnits,
      unit_label: input.unitLabel,
      updated_at: new Date().toISOString(),
    },
    { onConflict: 'organization_id' },
  );
  if (error) throw error;
}

export const platformBilling = { listSubscriptions, saveSubscription };
