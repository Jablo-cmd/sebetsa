import { supabase } from '@/lib/supabase';

/**
 * Platform Owner Command Centre data. Every call is a server-side function that
 * refuses anyone who is not a platform administrator; nothing here is filtered
 * in the browser for security. Returns counts and billing figures only.
 */

export interface CurrencyFigure {
  currency: string;
  [key: string]: string | number | null;
}

export interface Overview {
  range: { from: string; to: string; previousFrom: string; previousTo: string };
  organizations: {
    total: number;
    active: number;
    pending: number;
    inactive: number;
    suspended: number;
    registeredInRange: number;
    registeredInPrevious: number;
  };
  subscriptions: { active: number; trialing: number; pastDue: number; cancelled: number; paying: number };
  recurring: { currency: string; mrr: number; arr: number; paying: number; averagePerOrganization: number | null }[];
  receivables: { currency: string; outstanding: number }[];
  period: {
    collectedGross: number;
    refundsReversals: number;
    collectedNet: number;
    waivers: number;
    failedPayments: number;
    invoiced: number;
    previous: { collectedGross: number; refundsReversals: number; collectedNet: number; failedPayments: number; invoiced: number };
  };
  churn: { available: boolean; reason: string | null };
}

type Raw = Record<string, any>; // eslint-disable-line @typescript-eslint/no-explicit-any

function n(v: unknown): number {
  return Number(v ?? 0);
}

async function getOverview(from: string, to: string): Promise<Overview> {
  const { data, error } = await supabase.rpc('platform_overview', { p_from: from, p_to: to });
  if (error) throw error;
  const d = data as Raw;
  return {
    range: { from: d.range.from, to: d.range.to, previousFrom: d.range.previous_from, previousTo: d.range.previous_to },
    organizations: {
      total: n(d.organizations.total),
      active: n(d.organizations.active),
      pending: n(d.organizations.pending),
      inactive: n(d.organizations.inactive),
      suspended: n(d.organizations.suspended),
      registeredInRange: n(d.organizations.registered_in_range),
      registeredInPrevious: n(d.organizations.registered_in_previous),
    },
    subscriptions: {
      active: n(d.subscriptions.active),
      trialing: n(d.subscriptions.trialing),
      pastDue: n(d.subscriptions.past_due),
      cancelled: n(d.subscriptions.cancelled),
      paying: n(d.subscriptions.paying),
    },
    recurring: (d.recurring as Raw[]).map((r) => ({
      currency: String(r.currency),
      mrr: n(r.mrr),
      arr: n(r.arr),
      paying: n(r.paying),
      averagePerOrganization: r.average_per_organization === null ? null : n(r.average_per_organization),
    })),
    receivables: (d.receivables as Raw[]).map((r) => ({ currency: String(r.currency), outstanding: n(r.outstanding) })),
    period: {
      collectedGross: n(d.period.collected_gross),
      refundsReversals: n(d.period.refunds_reversals),
      collectedNet: n(d.period.collected_net),
      waivers: n(d.period.waivers),
      failedPayments: n(d.period.failed_payments),
      invoiced: n(d.period.invoiced),
      previous: {
        collectedGross: n(d.period.previous.collected_gross),
        refundsReversals: n(d.period.previous.refunds_reversals),
        collectedNet: n(d.period.previous.collected_net),
        failedPayments: n(d.period.previous.failed_payments),
        invoiced: n(d.period.previous.invoiced),
      },
    },
    churn: { available: Boolean(d.churn.available), reason: d.churn.reason ?? null },
  };
}

export interface RevenuePoint {
  bucket: string;
  currency: string;
  invoiced: number;
  collected: number;
  refundsReversals: number;
  waivers: number;
}

async function getRevenueSeries(from: string, to: string, grain: 'day' | 'month'): Promise<RevenuePoint[]> {
  const { data, error } = await supabase.rpc('platform_revenue_series', { p_from: from, p_to: to, p_grain: grain });
  if (error) throw error;
  return data.map((r) => ({
    bucket: r.bucket,
    currency: r.currency,
    invoiced: n(r.invoiced),
    collected: n(r.collected),
    refundsReversals: n(r.refunds_reversals),
    waivers: n(r.waivers),
  }));
}

export type AccountStatus = 'pending' | 'active' | 'inactive' | 'suspended';
export type PaymentStatus = 'paid' | 'overpaid' | 'partial' | 'unpaid' | 'no_invoice';
export type OnboardingStatus = 'not_started' | 'in_progress' | 'complete';
export type OrgSort = 'name' | 'created_at' | 'users' | 'sites' | 'last_activity';

export interface OrganizationFilters {
  search?: string;
  status?: AccountStatus;
  payment?: PaymentStatus;
  onboarding?: OnboardingStatus;
  sort?: OrgSort;
  dir?: 'asc' | 'desc';
}

export interface OrganizationRow {
  id: string;
  name: string;
  accountStatus: AccountStatus;
  registeredAt: string;
  planName: string | null;
  subscriptionStatus: string | null;
  monthlyAmount: number | null;
  currency: string | null;
  renewsAt: string | null;
  users: number;
  sites: number;
  lastActivity: string | null;
  paymentStatus: PaymentStatus;
  onboardingStatus: OnboardingStatus;
  onboardingDone: number;
  onboardingTotal: number;
}

export interface OrganizationPage {
  total: number;
  limit: number;
  offset: number;
  rows: OrganizationRow[];
}

async function listOrganizations(filters: OrganizationFilters, page: number, pageSize: number): Promise<OrganizationPage> {
  const { data, error } = await supabase.rpc('platform_organizations', {
    p_search: filters.search?.trim() || null,
    p_status: filters.status ?? null,
    p_payment: filters.payment ?? null,
    p_onboarding: filters.onboarding ?? null,
    p_sort: filters.sort ?? 'created_at',
    p_dir: filters.dir ?? 'desc',
    p_limit: pageSize,
    p_offset: (page - 1) * pageSize,
  });
  if (error) throw error;
  const d = data as Raw;
  return {
    total: n(d.total),
    limit: n(d.limit),
    offset: n(d.offset),
    rows: (d.rows as Raw[]).map((r) => ({
      id: r.id,
      name: r.name,
      accountStatus: r.account_status,
      registeredAt: r.registered_at,
      planName: r.plan_name ?? null,
      subscriptionStatus: r.subscription_status ?? null,
      monthlyAmount: r.monthly_amount === null || r.monthly_amount === undefined ? null : n(r.monthly_amount),
      currency: r.currency ?? null,
      renewsAt: r.renews_at ?? null,
      users: n(r.users),
      sites: n(r.sites),
      lastActivity: r.last_activity ?? null,
      paymentStatus: r.payment_status,
      onboardingStatus: r.onboarding_status,
      onboardingDone: n(r.onboarding_done),
      onboardingTotal: n(r.onboarding_total),
    })),
  };
}

export interface OrganizationDetail {
  profile: { id: string; name: string; status: AccountStatus; industry: string | null; registeredAt: string };
  subscription: { planName: string; status: string; monthlyAmount: number; currency: string; startedAt: string; renewsAt: string | null } | null;
  usage: { users: number; sites: number; clients: number; contracts: number; employees: number; lastActivity: string | null };
  billing: { periodMonth: string; currency: string; amountDue: number; payments: number; refunds: number; reversals: number; waived: number; netReceived: number; balance: number; status: string }[];
  transactions: { id: string; periodMonth: string; kind: string; amount: number; paidOn: string; reference: string | null; note: string | null; recordedAt: string }[];
  audit: { at: string; action: string; entity: string }[];
}

async function getOrganizationDetail(id: string): Promise<OrganizationDetail> {
  const { data, error } = await supabase.rpc('platform_organization_detail', { p_organization_id: id });
  if (error) throw error;
  const d = data as Raw;
  const sub = d.subscription as Raw | null;
  return {
    profile: { id: d.profile.id, name: d.profile.name, status: d.profile.status, industry: d.profile.industry ?? null, registeredAt: d.profile.registered_at },
    subscription: sub
      ? { planName: sub.plan_name, status: sub.status, monthlyAmount: n(sub.monthly_amount), currency: sub.currency, startedAt: sub.started_at, renewsAt: sub.renews_at ?? null }
      : null,
    usage: {
      users: n(d.usage.users),
      sites: n(d.usage.sites),
      clients: n(d.usage.clients),
      contracts: n(d.usage.contracts),
      employees: n(d.usage.employees),
      lastActivity: d.usage.last_activity ?? null,
    },
    billing: (d.billing as Raw[]).map((b) => ({
      periodMonth: b.period_month,
      currency: b.currency,
      amountDue: n(b.amount_due),
      payments: n(b.payments),
      refunds: n(b.refunds),
      reversals: n(b.reversals),
      waived: n(b.waived),
      netReceived: n(b.net_received),
      balance: n(b.balance),
      status: b.status,
    })),
    transactions: (d.transactions as Raw[]).map((t) => ({
      id: t.id,
      periodMonth: t.period_month,
      kind: t.kind,
      amount: n(t.amount),
      paidOn: t.paid_on,
      reference: t.reference ?? null,
      note: t.note ?? null,
      recordedAt: t.recorded_at,
    })),
    audit: (d.audit as Raw[]).map((a) => ({ at: a.at, action: a.action, entity: a.entity })),
  };
}

/** Suspend, reactivate or otherwise change an account's status. Never deletes data; a reason is required and audited server-side. */
async function setOrganizationStatus(id: string, status: AccountStatus, reason: string): Promise<void> {
  const { error } = await supabase.rpc('platform_set_organization_status', {
    p_organization_id: id,
    p_status: status,
    p_reason: reason,
  });
  if (error) throw error;
}

export const platformAdminService = { getOverview, getRevenueSeries, listOrganizations, getOrganizationDetail, setOrganizationStatus };
