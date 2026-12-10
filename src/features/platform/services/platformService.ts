import { supabase } from '@/lib/supabase';
import { todayInTimeZone } from '@/lib/businessDate';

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

export interface CommandCenter {
  month: string;
  subscribers: {
    total: number;
    active: number;
    pending: number;
    inactive: number;
    suspended: number;
    newThisMonth: number;
    withoutSubscription: number;
  };
  billing: {
    trialing: number;
    paying: number;
    pastDue: number;
    cancelled: number;
    billable: number;
    paidThisMonth: number;
    unpaidThisMonth: number;
    revenue: { currency: string; expected: number; collected: number; outstanding: number }[];
  };
  attention: { organizationId: string; name: string; reason: string }[];
  trend: { month: string; newSubscribers: number; paidCompanies: number }[];
}

/** First day of the current month in the platform's business timezone. */
export function currentPeriodMonth(): string {
  return new Date().toLocaleDateString('en-CA', { timeZone: 'Africa/Johannesburg' }).slice(0, 7) + '-01';
}

function n(o: Record<string, number>, k: string): number {
  return Number(o[k] ?? 0);
}

/**
 * The platform owner's command center. The RPC is restricted to platform
 * administrators and returns platform-business figures only: it never reads
 * any organization's operational records.
 */
async function getCommandCenter(): Promise<CommandCenter> {
  const { data, error } = await supabase.rpc('platform_command_center');
  if (error) throw error;
  const d = data as unknown as {
    month: string;
    subscribers: Record<string, number>;
    billing: Record<string, number> & { revenue: CommandCenter['billing']['revenue'] };
    attention: { organization_id: string; name: string; reason: string }[];
    trend: { month: string; new_subscribers: number; paid_companies: number }[];
  };
  const b = d.billing;
  return {
    month: d.month,
    subscribers: {
      total: n(d.subscribers, 'total'),
      active: n(d.subscribers, 'active'),
      pending: n(d.subscribers, 'pending'),
      inactive: n(d.subscribers, 'inactive'),
      suspended: n(d.subscribers, 'suspended'),
      newThisMonth: n(d.subscribers, 'new_this_month'),
      withoutSubscription: n(d.subscribers, 'without_subscription'),
    },
    billing: {
      trialing: n(b, 'trialing'),
      paying: n(b, 'paying'),
      pastDue: n(b, 'past_due'),
      cancelled: n(b, 'cancelled'),
      billable: n(b, 'billable'),
      paidThisMonth: n(b, 'paid_this_month'),
      unpaidThisMonth: n(b, 'unpaid_this_month'),
      revenue: (b.revenue ?? []).map((r) => ({
        currency: r.currency,
        expected: Number(r.expected),
        collected: Number(r.collected),
        outstanding: Number(r.outstanding),
      })),
    },
    attention: (d.attention ?? []).map((a) => ({ organizationId: a.organization_id, name: a.name, reason: a.reason })),
    trend: (d.trend ?? []).map((t) => ({ month: t.month, newSubscribers: t.new_subscribers, paidCompanies: t.paid_companies })),
  };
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

export type InvoiceStatus = 'unpaid' | 'partial' | 'paid' | 'overpaid';

export interface InvoiceBalance {
  organizationId: string;
  periodMonth: string;
  currency: string;
  amountDue: number;
  netReceived: number;
  balance: number;
  status: InvoiceStatus;
}

/** Money state per organisation for a month, from the append-only ledger (see docs/BILLING_RULES.md). */
async function listInvoiceBalancesForMonth(periodMonth: string): Promise<InvoiceBalance[]> {
  const { data, error } = await supabase.from('subscription_invoice_balances').select('*').eq('period_month', periodMonth);
  if (error) throw error;
  return data.map((r) => ({
    organizationId: r.organization_id ?? '',
    periodMonth: r.period_month ?? periodMonth,
    currency: r.currency ?? 'ZAR',
    amountDue: Number(r.amount_due),
    netReceived: Number(r.net_received),
    balance: Number(r.balance),
    status: (r.status ?? 'unpaid') as InvoiceStatus,
  }));
}

export type TransactionKind = 'payment' | 'refund' | 'reversal' | 'waiver' | 'failed';

export interface RecordTransactionInput {
  organizationId: string;
  periodMonth: string;
  kind: TransactionKind;
  /** Ignored for a reversal (it always reverses the full original payment). */
  amount?: number;
  paidOn?: string;
  reference?: string | null;
  note?: string | null;
  /** The payment being reversed (reversal only). */
  reversesId?: string;
}

/** Appends one transaction to the ledger. Earlier transactions are never changed. */
async function recordTransaction(input: RecordTransactionInput): Promise<void> {
  const { error } = await supabase.rpc('platform_record_transaction', {
    p_organization_id: input.organizationId,
    p_period_month: input.periodMonth,
    p_kind: input.kind,
    p_amount: input.amount ?? 0,
    p_paid_on: input.paidOn ?? todayInTimeZone(),
    p_reference: input.reference ?? null,
    p_note: input.note ?? null,
    p_reverses_id: input.reversesId ?? null,
  });
  if (error) throw error;
}

export interface LedgerTransaction {
  id: string;
  kind: TransactionKind;
  amount: number;
  paidOn: string;
  reference: string | null;
  note: string | null;
  reversesId: string | null;
  createdAt: string;
}

/** The month's transactions for one organisation, oldest first. Empty when no invoice exists yet. */
async function listTransactions(organizationId: string, periodMonth: string): Promise<LedgerTransaction[]> {
  const { data: invoice, error: invoiceError } = await supabase
    .from('subscription_invoices')
    .select('id')
    .eq('organization_id', organizationId)
    .eq('period_month', periodMonth)
    .maybeSingle();
  if (invoiceError) throw invoiceError;
  if (!invoice) return [];
  const { data, error } = await supabase
    .from('subscription_transactions')
    .select('*')
    .eq('invoice_id', invoice.id)
    .order('created_at', { ascending: true });
  if (error) throw error;
  return data.map((r) => ({
    id: r.id,
    kind: r.kind as TransactionKind,
    amount: Number(r.amount),
    paidOn: r.paid_on,
    reference: r.reference,
    note: r.note,
    reversesId: r.reverses_id,
    createdAt: r.created_at,
  }));
}

/** Records a payment received (a part-payment is fine; several payments add up). */
async function recordPayment(input: { organizationId: string; periodMonth: string; amount: number; reference: string | null; paidOn?: string }): Promise<void> {
  await recordTransaction({ ...input, kind: 'payment' });
}

export interface PresenceEntry {
  organizationId: string;
  name: string;
  lastSeenAt: string | null;
  isOnline: boolean;
}

/** Which subscribers are using the app right now (company-level only: no users, no activity). */
async function getPresence(): Promise<PresenceEntry[]> {
  const { data, error } = await supabase.rpc('platform_presence');
  if (error) throw error;
  return data.map((r) => ({
    organizationId: r.organization_id,
    name: r.name,
    lastSeenAt: r.last_seen_at,
    isOnline: r.is_online,
  }));
}

/** Heartbeat from a signed-in organization member: "this organization is active". */
async function sendHeartbeat(): Promise<void> {
  await supabase.rpc('record_presence');
}

export const platformService = { getCommandCenter, getPresence, sendHeartbeat };
export const platformBilling = { listSubscriptions, saveSubscription, listInvoiceBalancesForMonth, listTransactions, recordPayment, recordTransaction };
