import { test, expect } from '@playwright/test';
import { seedSebetsaSession } from './utils/sebetsaAuth';
import { buildOrganizationRow, buildProfileRow, fulfillJson } from './utils/sebetsaData';

// Regression: the QR code on My Profile rendered as a zero-width, invisible image because the
// server's SVG was prefixed twice. The image must actually draw.
const SERVER_SVG =
  '<?xml version="1.0" standalone="no"?><svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><rect width="40" height="40" fill="#000"/></svg>';

test('two-factor set-up shows a QR code that actually renders, plus the manual key', async ({ page }) => {
  await seedSebetsaSession(page, { role: 'organization_administrator' });

  await page.route('**/auth/v1/**', async (route) => {
    const url = new URL(route.request().url());
    if (url.pathname.endsWith('/factors') && route.request().method() === 'POST') {
      return fulfillJson(route, {
        id: '33333333-3333-3333-3333-333333333333',
        type: 'totp',
        totp: {
          qr_code: SERVER_SVG,
          secret: 'JBSWY3DPEHPK3PXP',
          uri: 'otpauth://totp/Sebetsa:test@sebetsa.example?secret=JBSWY3DPEHPK3PXP&issuer=Sebetsa',
        },
      });
    }
    return fulfillJson(route, {});
  });
  await page.route('**/rest/v1/**', async (route) => {
    const path = new URL(route.request().url()).pathname;
    if (path.endsWith('/organizations')) return fulfillJson(route, buildOrganizationRow());
    if (path.endsWith('/profiles')) return fulfillJson(route, buildProfileRow({ role: 'organization_administrator' }));
    if (route.request().method() === 'GET') return fulfillJson(route, []);
    return fulfillJson(route, {});
  });

  await page.goto('/my-profile');
  await page.getByRole('button', { name: 'Set up two-factor authentication' }).click();

  const qr = page.getByRole('img', { name: 'Scan this QR code with your authenticator app' });
  await expect(qr).toBeVisible();
  await expect.poll(() => qr.evaluate((img: HTMLImageElement) => img.complete && img.naturalWidth)).toBeGreaterThan(50);
  await expect(page.getByText('JBSWY3DPEHPK3PXP')).toBeVisible();
});
