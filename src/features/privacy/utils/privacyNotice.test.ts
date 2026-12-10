import { describe, expect, it } from 'vitest';
import { privacyAcknowledgementRequired } from '@/features/privacy/utils/privacyNotice';

describe('privacyAcknowledgementRequired', () => {
  it('does nothing when enforcement is off', () => {
    expect(privacyAcknowledgementRequired({ enforce: false, accepted: false, pathname: '/dashboard' })).toBe(false);
  });
  it('requires acknowledgement only when known to be missing', () => {
    expect(privacyAcknowledgementRequired({ enforce: true, accepted: false, pathname: '/dashboard' })).toBe(true);
    expect(privacyAcknowledgementRequired({ enforce: true, accepted: true, pathname: '/dashboard' })).toBe(false);
  });
  it('fails open while loading or when the lookup failed', () => {
    expect(privacyAcknowledgementRequired({ enforce: true, accepted: null, pathname: '/dashboard' })).toBe(false);
    expect(privacyAcknowledgementRequired({ enforce: true, accepted: 'unknown', pathname: '/dashboard' })).toBe(false);
  });
  it('never redirects away from the notice page itself', () => {
    expect(privacyAcknowledgementRequired({ enforce: true, accepted: false, pathname: '/privacy-notice' })).toBe(false);
  });
});
