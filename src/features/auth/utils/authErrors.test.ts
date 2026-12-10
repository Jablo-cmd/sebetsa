import { describe, expect, it } from 'vitest';
import { AuthApiError } from '@supabase/supabase-js';
import { getAuthErrorMessage } from '@/features/auth/utils/authErrors';

describe('getAuthErrorMessage', () => {
  it('maps known codes to safe copy', () => {
    const err = new AuthApiError('Invalid login credentials', 400, 'invalid_credentials');
    expect(getAuthErrorMessage(err)).toBe('Incorrect email or password.');
  });
  it('maps rate limits', () => {
    const err = new AuthApiError('x', 429, 'over_request_rate_limit');
    expect(getAuthErrorMessage(err)).toMatch(/Too many attempts/);
  });
  it('falls back to the auth error message for unknown codes', () => {
    expect(getAuthErrorMessage(new AuthApiError('Something odd', 400, 'weird_code'))).toBe('Something odd');
  });
  it('detects network failures', () => {
    expect(getAuthErrorMessage(new AuthApiError('fetch failed', 0, undefined))).toMatch(/Network error/);
  });
  it('handles plain errors and non-errors', () => {
    expect(getAuthErrorMessage(new Error('boom'))).toBe('boom');
    expect(getAuthErrorMessage(42)).toBe('Something went wrong. Please try again.');
  });
});
