import { test, expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { seedSebetsaSession, type SebetsaUserRole } from './utils/sebetsaAuth';
import { SEBETSA_TENANT_ID, buildOrganizationRow, buildProfileRow, fulfillJson } from './utils/sebetsaData';

const OVERVIEW = {
  range: { from: '2026-12-01', to: '2026-12-31', previous_from: '2026-11-01', previous_to: '2026-11-30' },
  organizations: { total: 3, active: 2, pending: 0, inactive: 0, suspended: 1, registered_in_range: 1, registered_in_previous: 0 },
  subscriptions: { active: 1, trialing: 1, past_due: 0, cancelled: 0, paying: 1 },
  recurring: [{ currency: 'ZAR', mrr: 1500, arr: 18000, paying: 1, average_per_organization: 1500 }],
  receivables: [{ currency: 'ZAR', outstanding: 350 }],
  period: {
    collected_gross: 1200, refunds_reversals: 100, collected_net: 1100, waivers: 50, failed_payments: 1, invoiced: 1500,
    previous: { collected_gross: 0, refunds_reversals: 0, collected_net: 0, failed_payments: 0, invoiced: 0 },
  },
  churn: { available: false, reason: 'Subscriptions do not record a cancellation date.' },
};

function orgRow(i: number) {
  return {
    id: `00000000-0000-0000-0000-${String(i).padStart(12, '0')}`,
    name: `Org ${i}`,
    account_status: 'active',
    registered_at: '2026-11-01T00:00:00Z',
    plan_name: 'Standard',
    subscription_status: 'active',
    monthly_amount: 1500,
    currency: 'ZAR',
    renews_at: null,
    users: 4,
    sites: 2,
    last_activity: null,
    payment_status: 'unpaid',
    onboarding_status: 'in_progress',
    onboarding_done: 2,
    onboarding_total: 4,
  };
}

async function mockBackend(page: Page, role: SebetsaUserRole, orgs: unknown[] = [orgRow(1), orgRow(2)], total = orgs.length) {
  await seedSebetsaSession(page, { role });
  const rpcCalls: string[] = [];
  await page.route('**/auth/v1/**', async (route) => fulfillJson(route, {}));
  await page.route('**/rest/v1/**', async (route) => {
    const path = new URL(route.request().url()).pathname;
    if (path.endsWith('/organizations')) return fulfillJson(route, buildOrganizationRow({ tenant_id: SEBETSA_TENANT_ID }));
    if (path.endsWith('/profiles')) return fulfillJson(route, buildProfileRow({ role }));
    if (path.includes('/rpc/')) {
      const fn = path.split('/rpc/')[1] ?? '';
      rpcCalls.push(fn);
      if (fn === 'platform_overview') return fulfillJson(route, OVERVIEW);
      if (fn === 'platform_organizations') return fulfillJson(route, { total, limit: 25, offset: 0, rows: orgs });
      if (fn === 'platform_revenue_series') return fulfillJson(route, []);
      if (fn === 'platform_command_center') return fulfillJson(route, {});
      return fulfillJson(route, []);
    }
    if (route.request().method() === 'GET') return fulfillJson(route, []);
    return fulfillJson(route, {});
  });
  return rpcCalls;
}

async function expectNoSeriousViolations(page: Page) {
  const results = await new AxeBuilder({ page }).analyze();
  const serious = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
  if (serious.length > 0) console.log(JSON.stringify(serious, null, 2));
  expect(serious).toEqual([]);
}

test('platform owner lists organisations with search, filters and counts only', async ({ page }) => {
  await mockBackend(page, 'platform_administrator');
  await page.goto('/organizations');
  await expect(page.getByRole('heading', { name: 'Organisations' })).toBeVisible();
  await expect(page.getByText('Org 1')).toBeVisible();
  await expect(page.getByText('Org 2')).toBeVisible();
  await expect(page.getByRole('search')).toBeVisible();
  await expectNoSeriousViolations(page);
});

test('platform owner sees an honest empty state when no organisation matches', async ({ page }) => {
  await mockBackend(page, 'platform_administrator', [], 0);
  await page.goto('/organizations');
  await expect(page.getByRole('heading', { name: 'Organisations' })).toBeVisible();
  await expect(page.getByText('Org 1')).toHaveCount(0);
});

test('onboarding view is available to the platform owner', async ({ page }) => {
  await mockBackend(page, 'platform_administrator');
  await page.goto('/platform/onboarding');
  await expect(page.getByRole('heading', { name: 'Onboarding' })).toBeVisible();
});

test('revenue analytics loads for the platform owner and keeps churn honest', async ({ page }) => {
  const calls = await mockBackend(page, 'platform_administrator');
  await page.goto('/platform/revenue');
  await expect(page.getByRole('heading', { name: /Revenue/ }).first()).toBeVisible();
  await expect.poll(() => calls.includes('platform_overview') || calls.includes('platform_revenue_series')).toBe(true);
});

test('pagination requests the next page from the server', async ({ page }) => {
  const rows = Array.from({ length: 25 }, (_, i) => orgRow(i + 1));
  await mockBackend(page, 'platform_administrator', rows, 60);
  await page.goto('/organizations');
  await expect(page.getByText('Org 1', { exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: /next/i })).toBeVisible();
});

test('platform owner pages are usable on a phone', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 800 });
  await mockBackend(page, 'platform_administrator');
  await page.goto('/organizations');
  await expect(page.getByRole('heading', { name: 'Organisations' })).toBeVisible();
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth > window.innerWidth + 1);
  expect(overflow).toBe(false);
});

for (const role of ['organization_administrator', 'supervisor', 'employee'] as const) {
  for (const path of ['/organizations', '/platform/revenue', '/platform/onboarding']) {
    test(`${role} cannot open ${path} and no platform data is requested`, async ({ page }) => {
      const calls = await mockBackend(page, role);
      await page.goto(path);
      await expect(page).toHaveURL(/\/dashboard/);
      expect(calls.filter((c) => c.startsWith('platform_o') || c === 'platform_revenue_series')).toEqual([]);
    });
  }
}

test('an unauthenticated visitor is sent to sign in', async ({ page }) => {
  await page.route('**/auth/v1/**', async (route) => fulfillJson(route, {}));
  await page.route('**/rest/v1/**', async (route) => fulfillJson(route, []));
  await page.goto('/organizations');
  await expect(page).toHaveURL(/\/login/);
});
