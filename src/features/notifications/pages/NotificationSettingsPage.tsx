import { useEffect, useState } from 'react';
import { Button } from '@/components/ui/Button';
import { Checkbox } from '@/components/ui/Checkbox';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { LoadingBlock } from '@/components/ui/LoadingBlock';
import { useToast } from '@/components/ui/toast/useToast';
import { useAuth } from '@/features/auth/context/authContext';
import { useProfile } from '@/features/profile/context/profileContext';
import { channelDestinationHint } from '@/features/notifications/utils/channelDestination';
import {
  notificationPreferenceService,
  type NotificationPreferences,
} from '@/features/notifications/services/notificationPreferenceService';
import { getDbErrorMessage } from '@/lib/dbErrors';

function ChannelHint({
  channel,
  enabled,
  contact,
}: {
  channel: 'email' | 'sms' | 'whatsapp';
  enabled: boolean;
  contact: { email: string | null; phone: string | null };
}) {
  const hint = channelDestinationHint(channel, contact);
  const warn = enabled && hint.destination === null;
  return (
    <p className={`-mt-1 ml-7 text-xs ${warn ? 'text-warning-600 dark:text-warning-500' : 'text-content-tertiary'}`}>
      {hint.message}
    </p>
  );
}

export function NotificationSettingsPage() {
  const { user } = useAuth();
  const { profile } = useProfile();
  const contact = { email: profile?.email ?? user?.email ?? null, phone: profile?.phone ?? null };
  const { showToast } = useToast();
  const [prefs, setPrefs] = useState<NotificationPreferences | null>(null);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!user?.id) return;
    let cancelled = false;
    notificationPreferenceService
      .getMyPreferences(user.id)
      .then((next) => {
        if (!cancelled) setPrefs(next);
      })
      .catch((err) => {
        if (!cancelled) setError(getDbErrorMessage(err, 'Failed to load your preferences.'));
      })
      .finally(() => {
        if (!cancelled) setIsLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [user?.id]);

  const handleSave = async () => {
    if (!user?.id || !prefs) return;
    setSaving(true);
    setError(null);
    try {
      const saved = await notificationPreferenceService.saveMyPreferences(user.id, prefs);
      setPrefs(saved);
      showToast('Notification preferences saved.', { variant: 'success' });
    } catch (err) {
      setError(getDbErrorMessage(err, 'Failed to save.'));
    } finally {
      setSaving(false);
    }
  };

  return (
    <PageContainer>
      <PageHeader
        title="Notification preferences"
        description="In-app notifications are always on. Choose which of them are also sent to you on other channels."
      />
      <ErrorAlert message={error} />

      {isLoading || !prefs ? (
        <LoadingBlock label="Loading preferences…" />
      ) : (
        <div className="flex max-w-xl flex-col gap-6">
          <fieldset className="flex flex-col gap-3 rounded-card border border-border bg-surface-raised p-4">
            <legend className="px-1 text-sm font-semibold text-content-primary">Channels</legend>
            <Checkbox
              label="Email"
              checked={prefs.emailEnabled}
              onChange={(e) => setPrefs({ ...prefs, emailEnabled: e.target.checked })}
            />
            <ChannelHint channel="email" enabled={prefs.emailEnabled} contact={contact} />
            <Checkbox
              label="SMS"
              checked={prefs.smsEnabled}
              onChange={(e) => setPrefs({ ...prefs, smsEnabled: e.target.checked })}
            />
            <ChannelHint channel="sms" enabled={prefs.smsEnabled} contact={contact} />
            <Checkbox
              label="WhatsApp"
              checked={prefs.whatsappEnabled}
              onChange={(e) => setPrefs({ ...prefs, whatsappEnabled: e.target.checked })}
            />
            <ChannelHint channel="whatsapp" enabled={prefs.whatsappEnabled} contact={contact} />
            <p className="text-xs text-content-tertiary">
              Turning a channel on is your consent to receive messages there; turn it off at any time. External delivery
              also needs a delivery provider to be configured by your organisation. Until then, messages still reach you
              in-app. Your opt-ins and opt-outs are recorded.
            </p>
          </fieldset>

          <fieldset className="flex flex-col gap-3 rounded-card border border-border bg-surface-raised p-4">
            <legend className="px-1 text-sm font-semibold text-content-primary">Quiet hours (optional)</legend>
            <p className="text-xs text-content-tertiary">
              External deliveries created during this window are held until it ends. In-app notifications are never
              delayed.
            </p>
            <div className="flex gap-3">
              <label className="flex flex-col gap-1 text-sm text-content-primary">
                From
                <input
                  type="time"
                  className="h-11 rounded-md border border-border-strong bg-surface-raised px-3 text-sm"
                  value={prefs.quietHoursStart ?? ''}
                  onChange={(e) => setPrefs({ ...prefs, quietHoursStart: e.target.value || null })}
                />
              </label>
              <label className="flex flex-col gap-1 text-sm text-content-primary">
                To
                <input
                  type="time"
                  className="h-11 rounded-md border border-border-strong bg-surface-raised px-3 text-sm"
                  value={prefs.quietHoursEnd ?? ''}
                  onChange={(e) => setPrefs({ ...prefs, quietHoursEnd: e.target.value || null })}
                />
              </label>
            </div>
          </fieldset>

          <div className="w-40">
            <Button type="button" onClick={() => void handleSave()} isLoading={saving}>
              Save preferences
            </Button>
          </div>
        </div>
      )}
    </PageContainer>
  );
}
