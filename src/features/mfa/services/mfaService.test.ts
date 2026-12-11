import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase', () => ({ supabase: {} }));

import { toQrDataUri } from './mfaService';

const SVG = '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect fill="#000" width="10" height="10"/></svg>';

function decode(uri: string): string {
  const prefix = 'data:image/svg+xml;charset=utf-8,';
  expect(uri.startsWith(prefix)).toBe(true);
  return decodeURIComponent(uri.slice(prefix.length));
}

describe('toQrDataUri', () => {
  it('does not prefix twice when supabase-js has already added the data-URI prefix', () => {
    // This is what GoTrueClient.enroll returns in the installed supabase-js version.
    expect(decode(toQrDataUri(`data:image/svg+xml;utf-8,${SVG}`))).toBe(SVG);
  });

  it('still works with a raw SVG', () => {
    expect(decode(toQrDataUri(SVG))).toBe(SVG);
  });

  it('encodes characters such as # so the URI is not cut short', () => {
    expect(toQrDataUri(SVG)).not.toContain('#');
    expect(toQrDataUri(SVG)).not.toContain('<');
  });
});

describe('startEnrollment', () => {
  it('removes abandoned unverified factors before enrolling, and never touches verified ones', async () => {
    vi.resetModules();
    const calls: string[] = [];
    vi.doMock('@/lib/supabase', () => ({
      supabase: {
        auth: {
          getUser: async () => ({
            data: {
              user: {
                factors: [
                  { id: 'stale', factor_type: 'totp', status: 'unverified' },
                  { id: 'active', factor_type: 'totp', status: 'verified' },
                ],
              },
            },
          }),
          mfa: {
            unenroll: async ({ factorId }: { factorId: string }) => {
              calls.push(`unenroll:${factorId}`);
              return { error: null };
            },
            enroll: async () => {
              calls.push('enroll');
              return { data: { id: 'new', type: 'totp', totp: { qr_code: 'data:image/svg+xml;utf-8,<svg/>', secret: 'ABC' } }, error: null };
            },
          },
        },
      },
    }));
    const { mfaService } = await import('./mfaService');
    const result = await mfaService.startEnrollment();
    expect(calls).toEqual(['unenroll:stale', 'enroll']);
    expect(result.factorId).toBe('new');
    expect(result.secret).toBe('ABC');
  });

  it('still tries to enrol when clearing stale factors fails', async () => {
    vi.resetModules();
    vi.doMock('@/lib/supabase', () => ({
      supabase: {
        auth: {
          getUser: async () => {
            throw new Error('network');
          },
          mfa: {
            enroll: async () => ({ data: { id: 'n', type: 'totp', totp: { qr_code: '<svg/>', secret: 'S' } }, error: null }),
          },
        },
      },
    }));
    const { mfaService } = await import('./mfaService');
    await expect(mfaService.startEnrollment()).resolves.toMatchObject({ factorId: 'n' });
  });
});
