import { describe, it, expect } from 'vitest';
import { isMfaRequiredForRole } from '@/features/rbac/constants/mfaRequiredRoles';

describe('isMfaRequiredForRole', () => {
  it('requires MFA for roles that manage other users\' accounts', () => {
    expect(isMfaRequiredForRole('organization_administrator')).toBe(true);
    expect(isMfaRequiredForRole('hr_user')).toBe(true);
  });

  it('requires MFA for the platform-wide admin role', () => {
    expect(isMfaRequiredForRole('platform_administrator')).toBe(true);
  });

  it('does not require MFA for an employee (no account-management power)', () => {
    expect(isMfaRequiredForRole('employee')).toBe(false);
  });

  it('does not require MFA for a client_user', () => {
    expect(isMfaRequiredForRole('client_user')).toBe(false);
  });

  it('does not require MFA for a site_manager (scheduling/attendance, not account management)', () => {
    expect(isMfaRequiredForRole('site_manager')).toBe(false);
  });

  it('returns false for a null role', () => {
    expect(isMfaRequiredForRole(null)).toBe(false);
  });
});

import { mfaEnrollmentRequired } from '@/features/rbac/constants/mfaRequiredRoles';

describe('mfaEnrollmentRequired', () => {
  const base = { enforce: true, role: 'organization_administrator' as const, hasMfaEnabled: false, pathname: '/dashboard' };
  it('does nothing while the flag is off', () => {
    expect(mfaEnrollmentRequired({ ...base, enforce: false })).toBe(false);
  });
  it('redirects an unenrolled privileged user away from other pages', () => {
    expect(mfaEnrollmentRequired(base)).toBe(true);
  });
  it('never blocks the enrolment page itself (no lockout)', () => {
    expect(mfaEnrollmentRequired({ ...base, pathname: '/my-profile' })).toBe(false);
  });
  it('ignores enrolled users and users whose state is not yet known', () => {
    expect(mfaEnrollmentRequired({ ...base, hasMfaEnabled: true })).toBe(false);
    expect(mfaEnrollmentRequired({ ...base, hasMfaEnabled: null })).toBe(false);
  });
  it('ignores roles that do not require MFA', () => {
    expect(mfaEnrollmentRequired({ ...base, role: 'employee' })).toBe(false);
    expect(mfaEnrollmentRequired({ ...base, role: null })).toBe(false);
  });
});
