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
