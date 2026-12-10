/**
 * The notice version users must acknowledge. Bump it when counsel issues new
 * text: everyone is then asked again. The text itself is a legal document and
 * is written by counsel (see docs/POPIA_DRAFTS.md); the page shows the
 * placeholder in noticeContent until it is replaced.
 */
export const PRIVACY_NOTICE_VERSION = '2026-12-draft';
export const PRIVACY_NOTICE_PATH = '/privacy-notice';

export interface PrivacyGateInput {
  enforce: boolean;
  /** null while still loading, undefined/true/false once known; a failed lookup is treated as "unknown". */
  accepted: boolean | null | 'unknown';
  pathname: string;
}

/**
 * Whether to send the user to the notice. Fails open: while loading, or when
 * the lookup failed, nobody is blocked (the gate must never lock a customer out
 * because of a network or database error).
 */
export function privacyAcknowledgementRequired({ enforce, accepted, pathname }: PrivacyGateInput): boolean {
  if (!enforce) return false;
  if (pathname === PRIVACY_NOTICE_PATH) return false;
  return accepted === false;
}
