import { supabase } from '@/lib/supabase';

export const DELIVERY_STATUSES = ['pending', 'claimed', 'processing', 'sent', 'failed', 'dead_letter'] as const;
export type DeliveryStatus = (typeof DELIVERY_STATUSES)[number];

export interface DeliveryStatusRow {
  id: string;
  createdAt: string;
  channel: string;
  status: string;
  attempts: number;
  errorCode: string | null;
  scheduledFor: string;
  sentAt: string | null;
  notificationType: string;
  notificationTitle: string;
  recipientName: string;
}

/** Org-admin view. The server never returns destinations or provider message text. */
async function list(status: DeliveryStatus | null, limit = 100): Promise<DeliveryStatusRow[]> {
  const { data, error } = await supabase.rpc('admin_notification_delivery_status', {
    p_status: status,
    p_limit: limit,
  });
  if (error) throw error;
  return (data ?? []).map((r) => ({
    id: r.id,
    createdAt: r.created_at,
    channel: r.channel,
    status: r.status,
    attempts: r.attempts,
    errorCode: r.error_code,
    scheduledFor: r.scheduled_for,
    sentAt: r.sent_at,
    notificationType: r.notification_type,
    notificationTitle: r.notification_title,
    recipientName: r.recipient_name,
  }));
}

export const deliveryStatusService = { list };
