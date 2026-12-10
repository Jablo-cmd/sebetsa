import { useCallback, useEffect, useState } from 'react';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { Button } from '@/components/ui/Button';
import {
  DELIVERY_STATUSES,
  deliveryStatusService,
  type DeliveryStatus,
  type DeliveryStatusRow,
} from '@/features/notifications/services/deliveryStatusService';
import { getDbErrorMessage } from '@/lib/dbErrors';

export function DeliveryStatusPage() {
  const [status, setStatus] = useState<DeliveryStatus | ''>('');
  const [rows, setRows] = useState<DeliveryStatusRow[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setIsLoading(true);
    setError(null);
    try {
      setRows(await deliveryStatusService.list(status === '' ? null : status));
    } catch (err) {
      setError(getDbErrorMessage(err, 'Failed to load delivery status.'));
    } finally {
      setIsLoading(false);
    }
  }, [status]);

  useEffect(() => {
    void load();
  }, [load]);

  return (
    <PageContainer>
      <PageHeader
        title="Notification delivery"
        description="Email, SMS and WhatsApp messages queued for your organisation. Phone numbers, addresses and provider messages are never shown here."
        action={
          <div className="flex items-center gap-2">
            <select
              aria-label="Filter by status"
              className="rounded-md border border-border bg-surface px-3 py-2 text-sm"
              value={status}
              onChange={(e) => setStatus(e.target.value as DeliveryStatus | '')}
            >
              <option value="">All statuses</option>
              {DELIVERY_STATUSES.map((s) => (
                <option key={s} value={s}>
                  {s.replace('_', ' ')}
                </option>
              ))}
            </select>
            <Button variant="secondary" onClick={() => void load()}>
              Refresh
            </Button>
          </div>
        }
      />
      {error && <ErrorAlert message={error} />}
      {isLoading ? (
        <p className="mt-6 text-sm text-content-secondary">Loading…</p>
      ) : rows.length === 0 ? (
        <p className="mt-6 text-sm text-content-secondary">
          No deliveries yet. Messages appear here only when a recipient has opted in to a channel.
        </p>
      ) : (
        <div className="mt-6 overflow-x-auto rounded-lg border border-border">
          <table className="w-full text-left text-sm">
            <thead className="bg-surface-muted text-xs uppercase text-content-secondary">
              <tr>
                <th className="px-3 py-2">Queued</th>
                <th className="px-3 py-2">Recipient</th>
                <th className="px-3 py-2">Notification</th>
                <th className="px-3 py-2">Channel</th>
                <th className="px-3 py-2">Status</th>
                <th className="px-3 py-2">Attempts</th>
                <th className="px-3 py-2">Error</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.id} className="border-t border-border">
                  <td className="px-3 py-2 whitespace-nowrap">{new Date(r.createdAt).toLocaleString()}</td>
                  <td className="px-3 py-2">{r.recipientName}</td>
                  <td className="px-3 py-2">{r.notificationTitle}</td>
                  <td className="px-3 py-2">{r.channel}</td>
                  <td className="px-3 py-2">{r.status.replace('_', ' ')}</td>
                  <td className="px-3 py-2">{r.attempts}</td>
                  <td className="px-3 py-2">{r.errorCode ?? ''}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </PageContainer>
  );
}

