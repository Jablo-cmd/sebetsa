import { useEffect, useState } from 'react';
import { Navigate, Outlet, useLocation } from 'react-router-dom';
import { useAuth } from '@/features/auth/context/authContext';
import { FullScreenSpinner } from '@/components/ui/FullScreenSpinner';
import { PRIVACY_NOTICE_PATH, PRIVACY_NOTICE_VERSION, privacyAcknowledgementRequired } from '@/features/privacy/utils/privacyNotice';
import { privacyNoticeService } from '@/features/privacy/services/privacyNoticeService';
import { MFA_ENROLLMENT_PATH, mfaEnrollmentRequired } from '@/features/rbac/constants/mfaRequiredRoles';

const ENFORCE_MFA = import.meta.env.VITE_ENFORCE_MFA === 'true';
const REQUIRE_PRIVACY_ACK = import.meta.env.VITE_REQUIRE_PRIVACY_ACK === 'true';

/** Sends a user who has not acknowledged the current notice to it. Fails open on any lookup error. */
function PrivacyGate() {
  const location = useLocation();
  const [accepted, setAccepted] = useState<boolean | null | 'unknown'>(null);
  const onNoticePage = location.pathname === PRIVACY_NOTICE_PATH;

  useEffect(() => {
    let cancelled = false;
    privacyNoticeService
      .hasAccepted(PRIVACY_NOTICE_VERSION)
      .then((v) => !cancelled && setAccepted(v))
      .catch(() => !cancelled && setAccepted('unknown'));
    return () => {
      cancelled = true;
    };
    // Re-check after navigating away from the notice page (where it was just accepted).
  }, [onNoticePage]);

  // Arriving straight from accepting the notice: trust that, don't bounce back on a stale lookup.
  const justAccepted = (location.state as { privacyAccepted?: boolean } | null)?.privacyAccepted === true;
  if (!justAccepted && privacyAcknowledgementRequired({ enforce: true, accepted, pathname: location.pathname })) {
    return <Navigate to={PRIVACY_NOTICE_PATH} replace />;
  }
  return REQUIRE_PRIVACY_ACK ? <PrivacyGate /> : <Outlet />;
}

/** Gate for routes that require a signed-in, email-verified user who has completed any pending MFA step-up challenge. */
export function ProtectedRoute() {
  const { status, user, mfaChallengePending, hasMfaEnabled } = useAuth();
  const location = useLocation();

  if (status === 'initializing') {
    return <FullScreenSpinner label="Loading your session…" />;
  }

  if (status === 'unauthenticated') {
    return <Navigate to="/login" replace state={{ from: location }} />;
  }

  if (user && !user.emailVerified) {
    return <Navigate to="/verify-email" replace />;
  }

  // mfaChallengePending starts null while AuthProvider resolves the
  // assurance level after a fresh sign-in (a local, no-network check —
  // see AuthProvider.applySession — so this resolves in well under a
  // frame, not a real loading delay). Waiting for it here, rather than
  // letting the protected tree render first and patch the answer in
  // later, is deliberate: MfaRequiredBanner (mounted on every dashboard
  // page for qualifying roles) would otherwise pop in a beat after first
  // paint and shift the whole page's layout down, which is both bad UX
  // (a real cumulative-layout-shift) and was observed to race real clicks
  // in e2e tests against elements the shift moved out from under them.
  if (mfaChallengePending === null) {
    return <FullScreenSpinner label="Loading your session…" />;
  }

  if (mfaChallengePending) {
    return <Navigate to="/mfa-challenge" replace />;
  }

  if (
    mfaEnrollmentRequired({
      enforce: ENFORCE_MFA,
      role: user?.role ?? null,
      hasMfaEnabled,
      pathname: location.pathname,
    })
  ) {
    return <Navigate to={`${MFA_ENROLLMENT_PATH}#mfa-security`} replace />;
  }

  return REQUIRE_PRIVACY_ACK ? <PrivacyGate /> : <Outlet />;
}
