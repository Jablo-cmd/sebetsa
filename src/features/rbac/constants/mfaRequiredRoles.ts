import type { UserRole } from '@/features/auth/types/auth.types';

/**
 * Roles that hold `profile.manage_any` (see rolePermissions.ts) — i.e. can
 * create/manage other users' accounts, a genuine account-takeover-risk
 * capability — plus the top-tier platform-wide admin role. Not every
 * `.manage`-tier role: a site_manager who mis-schedules a shift is a
 * data-quality problem, not the kind of account-takeover risk MFA exists
 * to close.
 *
 * "Required" here is a soft requirement enforced in the UI (a banner
 * nudging enrollment, checked by isMfaRequiredForRole below) — not yet a
 * hard block on app access for the unenrolled.
 */
const MFA_REQUIRED_ROLES: readonly UserRole[] = [
  'platform_administrator',
  'organization_administrator',
  'hr_user',
];

export function isMfaRequiredForRole(role: UserRole | null): boolean {
  return role !== null && MFA_REQUIRED_ROLES.includes(role);
}

/** The only page an unenrolled privileged user may reach while enforcement is on: it hosts the enrolment card. */
export const MFA_ENROLLMENT_PATH = '/my-profile';

/**
 * Hard enforcement (client-side route gate), controlled by the build-time flag
 * VITE_ENFORCE_MFA=true. Off by default so deploying this changes nothing.
 * It never locks anyone out: the enrolment page stays reachable, and users who
 * already enrolled are unaffected. NOTE this is a UI gate; server-side
 * enforcement (requiring aal2 in RLS for these roles) is a separate step.
 */
export function mfaEnrollmentRequired(input: {
  enforce: boolean;
  role: UserRole | null;
  hasMfaEnabled: boolean | null;
  pathname: string;
}): boolean {
  if (!input.enforce) return false;
  if (!isMfaRequiredForRole(input.role)) return false;
  if (input.hasMfaEnabled !== false) return false; // enrolled, or not yet known
  return input.pathname !== MFA_ENROLLMENT_PATH;
}
