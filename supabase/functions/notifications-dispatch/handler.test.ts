import { assertEquals } from 'jsr:@std/assert@1';
import {
  channelConfigured,
  createHandler,
  type Deps,
  type DeliveryRow,
  type DispatchConfig,
  type NotificationRow,
  type OutboxDb,
  secretsMatch,
} from './handler.ts';

const NOW = Date.parse('2026-12-10T10:00:00Z');

const fullConfig: DispatchConfig = {
  dispatchSecret: 's3cret',
  resendApiKey: 'rk',
  resendFrom: 'noreply@example.test',
  twilioAccountSid: 'AC1',
  twilioAuthToken: 'tok',
  twilioSmsFrom: '+15550001',
  twilioWhatsappFrom: '+15550002',
};

interface Calls {
  released: { id: string; retryAt: string }[];
  processing: string[];
  sent: { id: string; attempts: number; msg: string | null }[];
  failed: { id: string; status: string; attempts: number; error: string; retryAt: string }[];
  fetched: { url: string; body: string }[];
}

function row(over: Partial<DeliveryRow> = {}): DeliveryRow {
  return { id: 'd1', notification_id: 'n1', recipient_profile_id: 'p1', channel: 'email', destination: 'a@b.test', attempts: 0, ...over };
}

function setup(opts: {
  rows?: DeliveryRow[];
  notification?: NotificationRow | null;
  config?: Partial<DispatchConfig>;
  respond?: (url: string) => Response | Promise<Response>;
}) {
  const calls: Calls = { released: [], processing: [], sent: [], failed: [], fetched: [] };
  const db: OutboxDb = {
    claim: () => Promise.resolve(opts.rows ?? []),
    getNotification: () => Promise.resolve(opts.notification === undefined ? { title: 'T', body: 'B', link_path: '/x' } : opts.notification),
    release: (id, _w, retryAt) => (calls.released.push({ id, retryAt }), Promise.resolve()),
    markProcessing: (id) => (calls.processing.push(id), Promise.resolve()),
    markSent: (id, _w, attempts, msg) => (calls.sent.push({ id, attempts, msg }), Promise.resolve()),
    markFailed: (id, _w, u) => (calls.failed.push({ id, ...u }), Promise.resolve()),
  };
  const deps: Deps = {
    config: { ...fullConfig, ...opts.config },
    db,
    fetch: ((url: string, init?: RequestInit) => {
      calls.fetched.push({ url, body: String(init?.body ?? '') });
      return Promise.resolve(opts.respond ? opts.respond(url) : new Response(JSON.stringify({ id: 'prov-1', sid: 'prov-1' }), { status: 200 }));
    }) as typeof fetch,
    now: () => NOW,
    newWorkerId: () => 'w1',
  };
  const handler = createHandler(deps);
  const call = (headers: Record<string, string> = { 'x-dispatch-secret': 's3cret' }, body = '{}') =>
    handler(new Request('http://x/', { method: 'POST', headers, body }));
  return { calls, call, handler };
}

Deno.test('rejects missing or wrong secret without touching the outbox', async () => {
  const { call, calls } = setup({ rows: [row()] });
  assertEquals((await call({})).status, 401);
  assertEquals((await call({ 'x-dispatch-secret': 'nope' })).status, 401);
  assertEquals(calls.fetched.length, 0);
});

Deno.test('rejects every request when the secret is not configured', async () => {
  const { call } = setup({ config: { dispatchSecret: '' } });
  assertEquals((await call({ 'x-dispatch-secret': '' })).status, 401);
});

Deno.test('rejects non-POST methods', async () => {
  const { handler } = setup({});
  assertEquals((await handler(new Request('http://x/', { method: 'GET' }))).status, 405);
});

Deno.test('sends email and marks sent with provider id', async () => {
  const { call, calls } = setup({ rows: [row()] });
  const res = await call();
  assertEquals(res.status, 200);
  assertEquals((await res.json()).sent, 1);
  assertEquals(calls.fetched[0].url, 'https://api.resend.com/emails');
  assertEquals(calls.sent, [{ id: 'd1', attempts: 1, msg: 'prov-1' }]);
  assertEquals(calls.failed.length, 0);
});

Deno.test('sms and whatsapp go through twilio with whatsapp: prefixes', async () => {
  const { call, calls } = setup({ rows: [row({ id: 'a', channel: 'sms', destination: '+2711' }), row({ id: 'b', channel: 'whatsapp', destination: '+2722' })] });
  await call();
  assertEquals(calls.sent.length, 2);
  assertEquals(calls.fetched[0].url.includes('/Accounts/AC1/Messages.json'), true);
  assertEquals(decodeURIComponent(calls.fetched[1].body).includes('To=whatsapp:+2722'), true);
});

Deno.test('unconfigured channel is released +15min, never sent or failed', async () => {
  const { call, calls } = setup({ rows: [row()], config: { resendApiKey: '' } });
  const body = await (await call()).json();
  assertEquals(body.skippedUnconfigured, 1);
  assertEquals(calls.fetched.length, 0);
  assertEquals(calls.failed.length, 0);
  assertEquals(calls.released[0].retryAt, new Date(NOW + 15 * 60_000).toISOString());
});

Deno.test('missing notification goes straight to dead_letter', async () => {
  const { call, calls } = setup({ rows: [row()], notification: null });
  const body = await (await call()).json();
  assertEquals(body.deadLettered, 1);
  assertEquals(calls.failed[0].status, 'dead_letter');
  assertEquals(calls.failed[0].error, 'notification_missing');
});

Deno.test('transient provider failure retries with exponential backoff', async () => {
  const { call, calls } = setup({ rows: [row({ attempts: 1 })], respond: () => new Response('boom', { status: 503 }) });
  await call();
  assertEquals(calls.failed[0].status, 'pending');
  assertEquals(calls.failed[0].attempts, 2);
  assertEquals(calls.failed[0].retryAt, new Date(NOW + 4 * 60_000).toISOString());
  assertEquals(calls.failed[0].error.startsWith('resend_503'), true);
});

Deno.test('429 is transient', async () => {
  const { call, calls } = setup({ rows: [row()], respond: () => new Response('slow', { status: 429 }) });
  await call();
  assertEquals(calls.failed[0].status, 'pending');
});

Deno.test('permanent 4xx dead-letters immediately', async () => {
  const { call, calls } = setup({ rows: [row()], respond: () => new Response('bad address', { status: 422 }) });
  const body = await (await call()).json();
  assertEquals(calls.failed[0].status, 'dead_letter');
  assertEquals(body.deadLettered, 1);
});

Deno.test('dead-letters after MAX_ATTEMPTS transient failures', async () => {
  const { call, calls } = setup({ rows: [row({ attempts: 4 })], respond: () => new Response('boom', { status: 500 }) });
  await call();
  assertEquals(calls.failed[0].status, 'dead_letter');
  assertEquals(calls.failed[0].attempts, 5);
});

Deno.test('backoff is capped at one hour', async () => {
  const { call, calls } = setup({ rows: [row({ attempts: 3 })], respond: () => new Response('x', { status: 500 }) });
  await call();
  assertEquals(calls.failed[0].retryAt, new Date(NOW + 16 * 60_000).toISOString());
});

Deno.test('empty destination is permanent failure and sends nothing', async () => {
  const { call, calls } = setup({ rows: [row({ destination: '  ' })] });
  await call();
  assertEquals(calls.fetched.length, 0);
  assertEquals(calls.failed[0].status, 'dead_letter');
  assertEquals(calls.failed[0].error, 'no_destination');
});

Deno.test('network exception is transient', async () => {
  const { call, calls } = setup({ rows: [row()], respond: () => { throw new Error('socket'); } });
  await call();
  assertEquals(calls.failed[0].status, 'pending');
});

Deno.test('one failing row does not block the rest of the batch', async () => {
  let n = 0;
  const { call, calls } = setup({
    rows: [row({ id: 'a' }), row({ id: 'b' })],
    respond: () => (n++ === 0 ? new Response('x', { status: 500 }) : new Response(JSON.stringify({ id: 'ok' }), { status: 200 })),
  });
  await call();
  assertEquals(calls.failed.map((f) => f.id), ['a']);
  assertEquals(calls.sent.map((s) => s.id), ['b']);
});

Deno.test('email carries a settings link only when APP_URL is configured', async () => {
  const withUrl = setup({ rows: [row()], config: { appUrl: 'https://app.example.test/' } });
  await withUrl.call();
  assertEquals(JSON.parse(withUrl.calls.fetched[0].body).text.includes('https://app.example.test/notifications/settings'), true);
  const without = setup({ rows: [row()] });
  await without.call();
  assertEquals(JSON.parse(without.calls.fetched[0].body).text.includes('notifications/settings'), false);
  const sms = setup({ rows: [row({ channel: 'sms', destination: '+2711' })], config: { appUrl: 'https://app.example.test' } });
  await sms.call();
  assertEquals(sms.calls.fetched[0].body.includes('settings'), false);
});

Deno.test('helpers', () => {
  assertEquals(secretsMatch('abc', 'abc'), true);
  assertEquals(secretsMatch('abd', 'abc'), false);
  assertEquals(secretsMatch('ab', 'abc'), false);
  assertEquals(secretsMatch(null, 'abc'), false);
  assertEquals(secretsMatch('', ''), false);
  assertEquals(channelConfigured({ ...fullConfig, twilioSmsFrom: '' }, 'sms'), false);
  assertEquals(channelConfigured(fullConfig, 'whatsapp'), true);
});
