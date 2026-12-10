import { test, expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { seedSebetsaSession, type SebetsaUserRole } from './utils/sebetsaAuth';
import { SUMMARY } from './utils/ownerDashboardData';
import { SEBETSA_TENANT_ID, buildOrganizationRow, buildProfileRow, fulfillJson } from './utils/sebetsaData';


const SITE = { id: '00000000-0000-0000-0000-0000000000aa', name: 'Sandton Tower', client_id: null, client_name: 'Acme Ltd', site_status: 'attention', reasons: ['7 overdue task(s)'], supervisors: 'Ann One', assigned: 6, active_contracts: 1, shifts_today: 4, checked_in: 3, not_checked_in: 1, on_duty: 3, attendance_exceptions: 1, tasks_outstanding: 5, tasks_overdue: 7, tasks_done_today: 2, open_incidents: 1, high_incidents: 1 };

interface Opts { summaryStatus?: number; drillRows?: unknown[]; sites?: unknown[] }

async function setup(page: Page, role: SebetsaUserRole, opts: Opts = {}) {
  await seedSebetsaSession(page, { role });
  const calls: { fn: string; body: Record<string, unknown> }[] = [];
  await page.route('**/auth/v1/**', async (route) => fulfillJson(route, {}));
  await page.route('**/rest/v1/**', async (route) => {
    const path = new URL(route.request().url()).pathname;
    if (path.endsWith('/organizations')) return fulfillJson(route, buildOrganizationRow({ tenant_id: SEBETSA_TENANT_ID }));
    if (path.endsWith('/profiles')) return fulfillJson(route, buildProfileRow({ role }));
    if (path.includes('/rpc/')) {
      const fn = path.split('/rpc/')[1] ?? '';
      let body: Record<string, unknown> = {};
      try { body = route.request().postDataJSON() ?? {}; } catch { /* no body */ }
      calls.push({ fn, body });
      if (fn === 'owner_dashboard_summary') return opts.summaryStatus ? fulfillJson(route, { message: 'boom', code: 'XX000' }, opts.summaryStatus) : fulfillJson(route, SUMMARY);
      if (fn === 'owner_dashboard_sites') { const rows = opts.sites ?? [SITE]; return fulfillJson(route, { total: rows.length, limit: 10, offset: 0, rows }); }
      if (fn === 'owner_dashboard_drilldown') { const rows = opts.drillRows ?? []; return fulfillJson(route, { kind: String(body.p_kind), total: rows.length, limit: 25, offset: 0, rows }); }
      if (fn === 'owner_attendance_attention') return fulfillJson(route, { total: 0, limit: 25, offset: 0, rows: [] });
      if (fn === 'owner_dashboard_trends') return fulfillJson(route, { from: '2026-02-10', to: '2026-03-10', grain: 'day', series: [{ bucket: '2026-03-10', shifts: 10, attended: 9, late: 1, absent: 0, unrecorded: 1, tasks_due: 8, tasks_completed: 6, incidents_opened: 1, incidents_high: 0 }], by_site: [], unavailable: ['Operational costs: none recorded.'] });
      if (fn === 'my_organization_subscription') return fulfillJson(route, { subscription: { plan_name: 'Growth', status: 'active', monthly_amount: 1500, currency: 'ZAR', started_at: '2026-01-01', renews_at: '2026-04-01', billable_units: null, unit_label: null }, invoices: [], failed_payments_90d: 0, outstanding: 0, unavailable: ['Plan feature list and usage limits are not recorded in the data model.'] });
      return fulfillJson(route, []);
    }
    if (route.request().method() === 'GET') return fulfillJson(route, []);
    return fulfillJson(route, {});
  });
  return calls;
}

async function expectNoSeriousViolations(page: Page) {
  const results = await new AxeBuilder({ page }).analyze();
  const serious = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
  if (serious.length > 0) console.log(JSON.stringify(serious, null, 2));
  expect(serious).toEqual([]);
}

test('the organisation administrator sees real figures, each one a link', async ({ page }) => {
  await setup(page, 'organization_administrator');
  await page.goto('/dashboard');
  const kpis = page.getByRole('list', { name: 'Key figures' });
  await expect(kpis.getByRole('link', { name: /Total employees/ })).toContainText('42');
  await expect(kpis.getByRole('link', { name: /Overdue tasks/ })).toContainText('7');
  await expect(kpis.getByRole('link', { name: /Open incidents/ })).toContainText('5');
  await expect(kpis.getByRole('link', { name: /Tasks completed today/ })).toContainText('+3 vs yesterday');
  await expect(page.getByRole('heading', { name: 'What needs your attention' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Sites today' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Sandton Tower' })).toBeVisible();
  await expect(page.getByText('Attention required').first()).toBeVisible();
  await expectNoSeriousViolations(page);
});

test('clicking Overdue tasks opens the matching records', async ({ page }) => {
  await setup(page, 'organization_administrator', { drillRows: [{ id: 't1', title: 'Mop atrium', subtitle: 'Ann One · Sandton Tower', due: '2026-03-09T08:00:00Z', severity: 'high', href: '/tasks/management' }] });
  await page.goto('/dashboard');
  await page.getByRole('list', { name: 'Key figures' }).getByRole('link', { name: /Overdue tasks/ }).click();
  await expect(page).toHaveURL(/\/dashboard\/details\/tasks_overdue$/);
  await expect(page.getByRole('heading', { name: 'Overdue tasks' })).toBeVisible();
  await expect(page.getByText('Mop atrium')).toBeVisible();
  await expect(page.getByText('Ann One · Sandton Tower')).toBeVisible();
});

test('a drill-down with no records shows a helpful empty state', async ({ page }) => {
  await setup(page, 'organization_administrator', { drillRows: [] });
  await page.goto('/dashboard/details/contracts_expiring');
  await expect(page.getByText(/Nothing to show/)).toBeVisible();
});

test('the not-accounted-for card leads to the attendance attention list', async ({ page }) => {
  await setup(page, 'organization_administrator');
  await page.goto('/dashboard');
  await page.getByRole('list', { name: 'Key figures' }).getByRole('link', { name: /Absent or not accounted for/ }).click();
  await expect(page).toHaveURL(/\/dashboard\/attendance$/);
  await expect(page.getByText('Everyone scheduled today is accounted for.')).toBeVisible();
});

test('site filters are applied by the server', async ({ page }) => {
  const calls = await setup(page, 'organization_administrator');
  await page.goto('/dashboard');
  await page.getByRole('combobox', { name: /Status/ }).selectOption('attention');
  await expect.poll(() => calls.some((c) => c.fn === 'owner_dashboard_sites' && c.body.p_status === 'attention')).toBe(true);
});

test('an empty site list explains what to do', async ({ page }) => {
  await setup(page, 'organization_administrator', { sites: [] });
  await page.goto('/dashboard');
  await expect(page.getByText(/No sites yet/)).toBeVisible();
});

test('a failed load shows an error instead of fake numbers', async ({ page }) => {
  await setup(page, 'organization_administrator', { summaryStatus: 500 });
  await page.goto('/dashboard');
  await expect(page.getByRole('alert').first()).toBeVisible();
  await expect(page.getByRole('list', { name: 'Key figures' })).toHaveCount(0);
});

test('the dashboard fits a phone screen', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 800 });
  await setup(page, 'organization_administrator');
  await page.goto('/dashboard');
  await expect(page.getByRole('list', { name: 'Key figures' })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth > window.innerWidth + 1)).toBe(false);
});

test('analytics loads with a period selector and states its limits', async ({ page }) => {
  await setup(page, 'organization_administrator');
  await page.goto('/dashboard/analytics');
  await expect(page.getByRole('heading', { name: 'Reports and trends' })).toBeVisible();
  await expect(page.getByText('Attendance rate').first()).toBeVisible();
  await page.getByLabel('Period').selectOption('90');
  await expect(page.getByText('What these reports cannot show yet')).toBeVisible();
});

test('the organisation administrator can open their own subscription', async ({ page }) => {
  await setup(page, 'organization_administrator');
  await page.goto('/account/subscription');
  await expect(page.getByText('Growth')).toBeVisible();
  await expect(page.getByText(/not recorded in the data model/)).toBeVisible();
});

test('an employee gets the personal workspace and no owner dashboard', async ({ page }) => {
  const calls = await setup(page, 'employee');
  await page.goto('/dashboard');
  await expect(page.getByText(/Welcome/)).toBeVisible();
  await expect(page.getByRole('list', { name: 'Key figures' })).toHaveCount(0);
  expect(calls.filter((c) => c.fn.startsWith('owner_'))).toEqual([]);
});

for (const role of ['employee', 'client_user'] as const) {
  for (const path of ['/dashboard/details/tasks_overdue', '/dashboard/attendance', '/dashboard/analytics']) {
    test(`${role} cannot open ${path} and no owner data is requested`, async ({ page }) => {
      const calls = await setup(page, role);
      await page.goto(path);
      await expect(page).not.toHaveURL(new RegExp(path.replace(/\//g, '\\/') + '$'));
      expect(calls.filter((c) => c.fn.startsWith('owner_'))).toEqual([]);
    });
  }
}

for (const role of ['supervisor', 'employee', 'operations_manager'] as const) {
  test(`${role} cannot open the subscription page and no billing data is requested`, async ({ page }) => {
    const calls = await setup(page, role);
    await page.goto('/account/subscription');
    await expect(page).toHaveURL(/\/dashboard/);
    expect(calls.filter((c) => c.fn === 'my_organization_subscription')).toEqual([]);
  });
}

test('a supervisor sees the dashboard framed as their own sites, without the subscription panel', async ({ page }) => {
  const calls = await setup(page, 'supervisor');
  await page.goto('/dashboard');
  await expect(page.getByText('The sites you are responsible for.')).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Subscription and billing' })).toHaveCount(0);
  expect(calls.filter((c) => c.fn === 'my_organization_subscription')).toEqual([]);
});

test('an unknown drill-down address goes back to the dashboard', async ({ page }) => {
  await setup(page, 'organization_administrator');
  await page.goto('/dashboard/details/not_a_real_kind');
  await expect(page).toHaveURL(/\/dashboard$/);
});
