// Sebetsa notification dispatcher — drains the notification_deliveries outbox.
// Delivery rows are atomically claimed by a service-role worker with a lease.
// Provider secrets remain server-side; missing provider configuration does not
// send or fabricate a product identity.
// Invocation: POST with x-dispatch-secret. Body (optional): { limit?: number }.
// The logic lives in handler.ts (unit-tested); this file only wires the real
// environment, database client and fetch.

import { createClient } from 'jsr:@supabase/supabase-js@2';
import { createHandler, type DeliveryRow, type NotificationRow, type OutboxDb } from './handler.ts';

const supabase = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

const cleared = { worker_id: null, claimed_at: null, claim_expires_at: null };

const db: OutboxDb = {
  async claim(limit, workerId, leaseSeconds) {
    const { data, error } = await supabase.rpc('claim_notification_deliveries', {
      p_limit: limit,
      p_worker_id: workerId,
      p_lease_seconds: leaseSeconds,
    });
    if (error) throw new Error(error.message);
    return (data ?? []) as DeliveryRow[];
  },
  async getNotification(id) {
    const { data } = await supabase.from('notifications').select('title, body, link_path').eq('id', id).maybeSingle();
    return (data as NotificationRow | null) ?? null;
  },
  async release(id, workerId, retryAt) {
    await supabase
      .from('notification_deliveries')
      .update({ status: 'pending', scheduled_for: retryAt, ...cleared })
      .eq('id', id)
      .eq('worker_id', workerId);
  },
  async markProcessing(id, workerId) {
    await supabase
      .from('notification_deliveries')
      .update({ status: 'processing', updated_at: new Date().toISOString() })
      .eq('id', id)
      .eq('worker_id', workerId)
      .eq('status', 'claimed');
  },
  async markSent(id, workerId, attempts, providerMessageId) {
    await supabase
      .from('notification_deliveries')
      .update({
        status: 'sent',
        ...cleared,
        sent_at: new Date().toISOString(),
        attempts,
        provider_message_id: providerMessageId,
        error: null,
      })
      .eq('id', id)
      .eq('worker_id', workerId);
  },
  async markFailed(id, workerId, update) {
    await supabase
      .from('notification_deliveries')
      .update({
        status: update.status,
        scheduled_for: update.retryAt,
        ...cleared,
        attempts: update.attempts,
        error: update.error,
      })
      .eq('id', id)
      .eq('worker_id', workerId);
  },
};

Deno.serve(
  createHandler({
    config: {
      dispatchSecret: Deno.env.get('NOTIFICATIONS_DISPATCH_SECRET') ?? '',
      resendApiKey: Deno.env.get('RESEND_API_KEY') ?? '',
      resendFrom: Deno.env.get('RESEND_FROM') ?? '',
      twilioAccountSid: Deno.env.get('TWILIO_ACCOUNT_SID') ?? '',
      twilioAuthToken: Deno.env.get('TWILIO_AUTH_TOKEN') ?? '',
      twilioSmsFrom: Deno.env.get('TWILIO_SMS_FROM') ?? '',
      twilioWhatsappFrom: Deno.env.get('TWILIO_WHATSAPP_FROM') ?? '',
      appUrl: Deno.env.get('APP_URL') ?? '',
    },
    db,
    fetch,
    now: () => Date.now(),
    newWorkerId: () => `notifications-${crypto.randomUUID()}`,
  }),
);
