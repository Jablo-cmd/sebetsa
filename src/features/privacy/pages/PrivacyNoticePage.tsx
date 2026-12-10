import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Button } from '@/components/ui/Button';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { privacyNoticeService } from '@/features/privacy/services/privacyNoticeService';
import { PRIVACY_NOTICE_VERSION } from '@/features/privacy/utils/privacyNotice';
import { getDbErrorMessage } from '@/lib/dbErrors';

/**
 * Placeholder summary only. The binding notice is written by counsel and must
 * replace this before VITE_REQUIRE_PRIVACY_ACK is switched on.
 */
export function PrivacyNoticePage() {
  const navigate = useNavigate();
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const accept = async () => {
    setSaving(true);
    setError(null);
    try {
      await privacyNoticeService.accept(PRIVACY_NOTICE_VERSION);
      navigate('/dashboard', { replace: true, state: { privacyAccepted: true } });
    } catch (err) {
      setError(getDbErrorMessage(err, 'Could not record your acknowledgement. Please try again.'));
    } finally {
      setSaving(false);
    }
  };

  return (
    <PageContainer>
      <PageHeader title="Privacy notice" description={`Version ${PRIVACY_NOTICE_VERSION}`} />
      <div className="mt-6 flex max-w-2xl flex-col gap-4 text-sm text-content-secondary">
        <p>
          Sebetsa processes your personal information on behalf of your employer to run scheduling, attendance, payroll inputs and
          compliance. You can ask your employer to access or correct it, and you may complain to the Information Regulator.
        </p>
        <p className="font-medium text-content-primary">
          This is a draft summary pending legal review. The full notice, retention periods and the Information Officer&apos;s contact
          details will be published here.
        </p>
        <ErrorAlert message={error} />
        <div>
          <Button type="button" isLoading={saving} onClick={() => void accept()}>
            I have read this notice
          </Button>
        </div>
      </div>
    </PageContainer>
  );
}
