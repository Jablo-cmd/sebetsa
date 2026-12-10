// Notification dispatcher logic, free of Deno globals and network clients so it
// can be tested with a fake outbox and fake providers (see handler.test.ts).
// index.ts wires the real Supabase client, environment and fetch.

import { corsHeaders, json } from '../_shared/cors.ts';

export const MAX_ATTEMPTS = 5;
const PROVIDER_TIMEOUT_MS = 10_000;

export type Channel = 'email' | 'sms' | 'whatsapp';

export interface DeliveryRow {
  id: string;
  notification_id: string;
  recipient_profile_id: string;
  channel: Channel;
  destination: string | null;
  attempts: number;
}

export interface NotificationRow {
  title: string;
  body: string;
  link_path: string | null;
}

export interface DispatchConfig {
  dispatchSecret: string;
  resendApiKey: string;
  resendFrom: string;
  twilioAccountSid: string;
  twilioAuthToken: string;
  twilioSmsFrom: string;
  twilioWhatsappFrom: string;
  /** Public app URL (no trailing slash). When set, emails carry a link to the notification settings. */
  appUrl?: string;
}

/** The only database operations the dispatcher needs. Every write is guarded by the worker id (the lease). */
export interface OutboxDb {
  claim(limit: number, workerId: string, leaseSeconds: number): Promise<DeliveryRow[]>;
  getNotification(id: string): Promise<NotificationRow | null>;
  /** Hand the row back untouched so a later run retries it (channel not configured). */
  release(id: string, workerId: string, retryAt: string): Promise<void>;
  markProcessing(id: string, workerId: string): Promise<void>;
  markSent(id: string, workerId: string, attempts: number, providerMessageId: string | null): Promise<void>;
  markFailed(
    id: string,
    workerId: string,
    update: { status: 'pending' | 'dead_letter'; attempts: number; error: string; retryAt: string },
  ): Promise<void>;
}

export interface Deps {
  config: DispatchConfig;
  db: OutboxDb;
  fetch: typeof fetch;
  now: () => number;
  newWorkerId: () => string;
}

type AdapterResult =
  | { ok: true; providerMessageId: string | null }
  | { ok: false; error: string; permanent: boolean };

/** HTTP statuses that will never succeed on retry (bad request, auth, unknown number). 408/429 and 5xx are transient. */
function isPermanentStatus(status: number): boolean {
  return status >= 400 && status < 500 && status !== 408 && status !== 429;
}

export function channelConfigured(config: DispatchConfig, channel: Channel): boolean {
  if (channel === 'email') return config.resendApiKey.length > 0 && config.resendFrom.length > 0;
  const twilio = config.twilioAccountSid.length > 0 && config.twilioAuthToken.length > 0;
  if (channel === 'sms') return twilio && config.twilioSmsFrom.length > 0;
  return twilio && config.twilioWhatsappFrom.length > 0;
}

/** Compares secrets without leaking where they first differ. */
export function secretsMatch(provided: string | null, expected: string): boolean {
  if (provided === null || expected.length === 0) return false;
  const a = new TextEncoder().encode(provided);
  const b = new TextEncoder().encode(expected);
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) diff |= (a[i] ?? 0) ^ (b[i] ?? 0);
  return diff === 0;
}

async function sendEmail(deps: Deps, to: string, subject: string, text: string): Promise<AdapterResult> {
  const { config } = deps;
  const res = await deps.fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${config.resendApiKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ from: config.resendFrom, to, subject, text }),
    signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
  });
  if (!res.ok) {
    return { ok: false, error: `resend_${res.status}: ${(await res.text()).slice(0, 200)}`, permanent: isPermanentStatus(res.status) };
  }
  const payload = (await res.json()) as { id?: string };
  return { ok: true, providerMessageId: payload.id ?? null };
}

async function sendTwilio(deps: Deps, from: string, to: string, body: string): Promise<AdapterResult> {
  const { config } = deps;
  const url = `https://api.twilio.com/2010-04-01/Accounts/${config.twilioAccountSid}/Messages.json`;
  const form = new URLSearchParams({ From: from, To: to, Body: body });
  const res = await deps.fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Basic ${btoa(`${config.twilioAccountSid}:${config.twilioAuthToken}`)}`,
      'Content-Type': 'application/x-www-form-urlencoded',
    },
    body: form.toString(),
    signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
  });
  if (!res.ok) {
    return { ok: false, error: `twilio_${res.status}: ${(await res.text()).slice(0, 200)}`, permanent: isPermanentStatus(res.status) };
  }
  const payload = (await res.json()) as { sid?: string };
  return { ok: true, providerMessageId: payload.sid ?? null };
}

async function deliver(deps: Deps, row: DeliveryRow, notification: NotificationRow): Promise<AdapterResult> {
  const to = (row.destination ?? '').trim();
  if (to.length === 0) return { ok: false, error: 'no_destination', permanent: true };
  const text = `${notification.body}${notification.link_path ? `\n\n${notification.link_path}` : ''}`;
  const { config } = deps;

  if (row.channel === 'email') {
    const base = (config.appUrl ?? '').replace(/\/+$/, '');
    const footer = base ? `\n\n--\nChange or stop these emails: ${base}/notifications/settings` : '';
    return await sendEmail(deps, to, notification.title, `${text}${footer}`);
  }
  if (row.channel === 'sms') return await sendTwilio(deps, config.twilioSmsFrom, to, `${notification.title}\n${text}`);
  return await sendTwilio(deps, `whatsapp:${config.twilioWhatsappFrom}`, `whatsapp:${to}`, `${notification.title}\n${text}`);
}

export function createHandler(deps: Deps): (req: Request) => Promise<Response> {
  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
    if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
    if (!secretsMatch(req.headers.get('x-dispatch-secret'), deps.config.dispatchSecret)) {
      return json({ error: 'unauthorized' }, 401);
    }

    let limit = 50;
    try {
      const body = (await req.json()) as { limit?: number };
      if (typeof body.limit === 'number' && body.limit > 0) limit = Math.min(Math.floor(body.limit), 200);
    } catch {
      /* empty body is fine */
    }

    const workerId = deps.newWorkerId();
    let rows: DeliveryRow[];
    try {
      rows = await deps.db.claim(limit, workerId, 300);
    } catch (err) {
      return json({ error: String(err instanceof Error ? err.message : err) }, 500);
    }

    const result = { scanned: rows.length, sent: 0, failed: 0, deadLettered: 0, skippedUnconfigured: 0 };

    for (const row of rows) {
      if (!channelConfigured(deps.config, row.channel)) {
        await deps.db.release(row.id, workerId, new Date(deps.now() + 15 * 60_000).toISOString());
        result.skippedUnconfigured += 1;
        continue;
      }

      const notification = await deps.db.getNotification(row.notification_id);
      if (!notification) {
        await deps.db.markFailed(row.id, workerId, {
          status: 'dead_letter',
          attempts: row.attempts + 1,
          error: 'notification_missing',
          retryAt: new Date(deps.now()).toISOString(),
        });
        result.failed += 1;
        result.deadLettered += 1;
        continue;
      }

      await deps.db.markProcessing(row.id, workerId);

      let outcome: AdapterResult;
      try {
        outcome = await deliver(deps, row, notification);
      } catch (err) {
        outcome = { ok: false, error: `exception: ${String(err).slice(0, 200)}`, permanent: false };
      }

      if (outcome.ok) {
        await deps.db.markSent(row.id, workerId, row.attempts + 1, outcome.providerMessageId);
        result.sent += 1;
        continue;
      }

      const nextAttempts = row.attempts + 1;
      const dead = outcome.permanent || nextAttempts >= MAX_ATTEMPTS;
      await deps.db.markFailed(row.id, workerId, {
        status: dead ? 'dead_letter' : 'pending',
        attempts: nextAttempts,
        error: outcome.error,
        retryAt: new Date(deps.now() + Math.min(60 * 60_000, 2 ** nextAttempts * 60_000)).toISOString(),
      });
      result.failed += 1;
      if (dead) result.deadLettered += 1;
    }

    return json({ ok: true, ...result });
  };
}
