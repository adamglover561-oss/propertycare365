import test from 'node:test';
import assert from 'node:assert/strict';
import { createNotificationHandler, notificationMessage } from '../shared/commercial-notifications.mjs';

const config = {
  project: 'https://banoyvyvkbnpbkwktoyo.supabase.co',
  site: 'https://propertycare360-commercial.onrender.com',
  keyName: 'PC360_COMMERCIAL_RESEND_KEY',
  claimRpc: 'pc360_prod_notify_claim',
  revalidateRpc: 'pc360_prod_notify_revalidate',
  finishRpc: 'pc360_prod_notify_finish',
  idempotencyPrefix: 'pc360-commercial-prod-', testOnly: false,
};
const staging = {
  ...config, project: 'https://enswcgozxupywqxpvits.supabase.co',
  site: 'https://propertycare360-business-testing.onrender.com',
  keyName: 'PC360_ALERT_RESEND_KEY', claimRpc: 'pc360_notify_claim',
  revalidateRpc: 'pc360_notify_revalidate', finishRpc: 'pc360_notify_finish',
  idempotencyPrefix: 'pc360-commercial-notify-', testOnly: true,
};
const token = 'a'.repeat(72);
const queueItem = {
  id: '10000000-0000-4000-8000-000000000001',
  lease: '20000000-0000-4000-8000-000000000002',
  event_id: '30000000-0000-4000-8000-000000000003',
  kind: 'assignment', recipient: 'engineer@example.test', site_url: config.site,
};
const providerId = '40000000-0000-4000-8000-000000000004';
const json = (value, status = 200, headers = {}) => Response.json(value, { status, headers });
const request = (options = {}) => new Request('https://worker.example.test/', {
  method: 'POST', headers: { 'x-pc360-worker-token': token }, ...options,
});

function harness(options = {}) {
  const current = options.config ?? config;
  const calls = [], delays = [], queue = options.claimed ?? [{ ...queueItem, site_url: current.site, test_only: current.testOnly }];
  const env = {
    SUPABASE_URL: current.project, SUPABASE_SERVICE_ROLE_KEY: 'test-service-role',
    [current.keyName]: 'test-provider-key', ...options.env,
  };
  let providerAttempt = 0, validationAttempt = 0;
  const handler = createNotificationHandler(current, {
    env: (name) => env[name], delay: async (ms) => { delays.push(ms); },
    fetch: async (url, init) => {
      const body = JSON.parse(init.body);
      calls.push({ url, init, body });
      if (url.endsWith('/' + current.claimRpc)) return json(queue);
      if (url.endsWith('/' + current.revalidateRpc)) {
        validationAttempt += 1;
        return options.validate ? options.validate(validationAttempt, body) : json(true);
      }
      if (url.endsWith('/' + current.finishRpc)) return options.finish ? options.finish(body) : json(true);
      assert.equal(url, 'https://api.resend.com/emails');
      providerAttempt += 1;
      return options.provider ? options.provider(providerAttempt, body, init) : json({ id: providerId });
    },
  });
  return { handler, calls, delays,
    providerCalls: () => calls.filter((call) => call.url === 'https://api.resend.com/emails'),
    finishCalls: () => calls.filter((call) => call.url.endsWith('/' + current.finishRpc)),
  };
}

test('worker rejects wrong method, token and project before reading the queue', async () => {
  for (const [options, req, status] of [
    [{}, request({ method: 'GET' }), 405],
    [{}, request({ headers: { 'x-pc360-worker-token': 'wrong' } }), 401],
    [{ env: { SUPABASE_URL: staging.project } }, request(), 401],
    [{ env: { SUPABASE_SERVICE_ROLE_KEY: '' } }, request(), 401],
  ]) {
    const h = harness(options);
    assert.equal((await h.handler(req)).status, status);
    assert.equal(h.calls.length, 0);
  }
});

test('missing provider key does not consume queued work', async () => {
  const h = harness({ env: { PC360_COMMERCIAL_RESEND_KEY: '' } });
  const result = await h.handler(request());
  assert.equal(result.status, 503);
  assert.deepEqual(await result.json(), { state: 'sender_unconfigured' });
  assert.equal(h.calls.length, 0);
});

test('empty claim sends nothing and returns no recipient or server credential', async () => {
  const h = harness({ claimed: [] });
  assert.deepEqual(await (await h.handler(request())).json(), { processed: 0 });
  assert.equal(h.calls.length, 1);
});

test('assignment sends only to the verified queue recipient after a lease recheck', async () => {
  const h = harness();
  const result = await h.handler(request());
  assert.equal(result.headers.get('Cache-Control'), 'no-store');
  assert.deepEqual(await result.json(), { processed: 1, state: 'provider_accepted' });
  assert.deepEqual(h.calls.map((call) => call.url.split('/').at(-1)), [config.claimRpc, config.revalidateRpc, 'emails', config.finishRpc]);
  const send = h.providerCalls()[0];
  assert.deepEqual(send.body.to, [queueItem.recipient]);
  assert.equal(send.body.from, 'Property Care 360 <alerts@propertycare360.co.uk>');
  assert.equal(send.init.headers['Idempotency-Key'], config.idempotencyPrefix + queueItem.id);
  assert.match(send.body.text, /\?customer=1&engineer=1/);
  assert.match(send.body.text, /does not confirm an appointment/);
  assert.doesNotMatch(send.body.text, /test-service-role|test-provider-key|customer@example/);
  assert.deepEqual(h.calls[1].body, { p_token: token, p_id: queueItem.id, p_lease: queueItem.lease, p_recipient: queueItem.recipient });
  assert.equal(h.finishCalls()[0].body.p_ref, providerId);
});

test('owner fault and invitation links retain the existing production routes', async () => {
  const owner = 'approved-owner@example.test';
  const h = harness({ claimed: [{ ...queueItem, kind: 'fault', recipient: owner }] });
  await h.handler(request());
  assert.deepEqual(h.providerCalls()[0].body.to, [owner]);
  assert.match(h.providerCalls()[0].body.text, /https:\/\/propertycare360-commercial.onrender.com\/\n/);
  assert.doesNotMatch(h.providerCalls()[0].body.text, /engineer=1/);
  const invite = notificationMessage(config, { ...queueItem, kind: 'invitation' });
  assert.ok(invite.text.includes(config.site + '/?customer=1#invite=' + queueItem.event_id));
});

test('staging assignments use the isolated pilot while owner and invitation routes stay unchanged', async () => {
  const h = harness({ config: staging });
  await h.handler(request());
  assert.match(h.providerCalls()[0].body.subject, /^\[STAGING TEST\]/);
  assert.ok(h.providerCalls()[0].body.text.includes(staging.site + '/business-preview/engineer-pilot/?customer=1&engineer=1'));
  assert.equal(h.providerCalls()[0].init.headers['Idempotency-Key'], staging.idempotencyPrefix + queueItem.id);
  assert.ok(notificationMessage(staging, { ...queueItem, kind: 'fault' }).text.includes(staging.site + '/business-preview/staging/?admin=1'));
  assert.ok(notificationMessage(staging, { ...queueItem, kind: 'invitation' }).text.includes(staging.site + '/business-preview/staging/access/#invite='));
});

test('staging refuses a non-test route and both workers refuse unexpected sites or recipients', async () => {
  const invalid = [
    { config: staging, claimed: [{ ...queueItem, site_url: staging.site, test_only: false }] },
    { claimed: [{ ...queueItem, site_url: 'https://unexpected.example.test' }] },
    { claimed: [{ ...queueItem, recipient: 'bad@example.test\nCc:other@example.test' }] },
    { claimed: [{ ...queueItem, kind: 'customer-update' }] },
  ];
  for (const options of invalid) {
    const h = harness(options);
    assert.deepEqual(await (await h.handler(request())).json(), { processed: 1, state: 'sender_unconfigured' });
    assert.equal(h.providerCalls().length, 0);
  }
});

test('revoked, reassigned or stale lease fails closed before the first provider attempt', async () => {
  const h = harness({ validate: async () => json(false) });
  assert.deepEqual(await (await h.handler(request())).json(), { processed: 0, state: 'cancelled' });
  assert.equal(h.providerCalls().length, 0);
  assert.equal(h.finishCalls().length, 0);
});

test('a validation outage never falls through to the email provider', async () => {
  const h = harness({ validate: async () => json({ error: 'unavailable' }, 503) });
  assert.equal((await h.handler(request())).status, 503);
  assert.equal(h.providerCalls().length, 0);
});

test('network loss, rate limits and server errors retry one frozen payload and key', async () => {
  for (const failure of [
    () => { throw new Error('lost response after possible acceptance'); },
    () => json({ error: 'rate limit' }, 429, { 'Retry-After': '2' }),
    () => json({ error: 'unavailable' }, 503),
  ]) {
    const h = harness({ provider: async (attempt) => attempt < 3 ? failure() : json({ id: providerId }) });
    assert.deepEqual(await (await h.handler(request())).json(), { processed: 1, state: 'provider_accepted' });
    const sends = h.providerCalls();
    assert.equal(sends.length, 3);
    assert.equal(new Set(sends.map((call) => call.init.body)).size, 1);
    assert.equal(new Set(sends.map((call) => call.init.headers['Idempotency-Key'])).size, 1);
    assert.equal(h.calls.filter((call) => call.url.endsWith('/' + config.revalidateRpc)).length, 3);
    assert.equal(h.delays.length, 2);
    assert.ok(h.delays.every((ms) => ms >= 500 && ms <= 5000));
  }
});

test('revocation during retry stops further delivery attempts and preserves uncertainty', async () => {
  const h = harness({
    provider: async () => { throw new Error('response lost'); },
    validate: async (attempt) => json(attempt === 1),
  });
  assert.deepEqual(await (await h.handler(request())).json(), { processed: 0, state: 'provider_unknown' });
  assert.equal(h.providerCalls().length, 1);
  assert.equal(h.finishCalls().length, 0);
});

test('permanent provider rejection is recorded without retries', async () => {
  const h = harness({ provider: async () => json({ error: 'bad sender' }, 422) });
  assert.deepEqual(await (await h.handler(request())).json(), { processed: 1, state: 'provider_rejected' });
  assert.equal(h.providerCalls().length, 1);
  assert.equal(h.delays.length, 0);
});

test('a later rejection cannot hide an earlier ambiguous provider attempt', async () => {
  const h = harness({ provider: async (attempt) => {
    if (attempt === 1) throw new Error('response lost');
    return json({ error: 'rejected' }, 400);
  } });
  assert.deepEqual(await (await h.handler(request())).json(), { processed: 1, state: 'provider_unknown' });
  assert.equal(h.providerCalls().length, 2);
});

test('exhausted transient failures remain unknown for reconciliation and are not looped forever', async () => {
  const h = harness({ provider: async () => json({ error: 'unavailable' }, 503) });
  assert.deepEqual(await (await h.handler(request())).json(), { processed: 1, state: 'provider_unknown' });
  assert.equal(h.providerCalls().length, 3);
  assert.equal(h.finishCalls()[0].body.p_ref, null);
});

test('success without a valid provider receipt remains unknown', async () => {
  const h = harness({ provider: async () => json({ id: 'untrusted-receipt' }) });
  assert.deepEqual(await (await h.handler(request())).json(), { processed: 1, state: 'provider_unknown' });
  assert.equal(h.providerCalls().length, 1);
});

test('lost final acknowledgement does not send again in the same invocation', async () => {
  const h = harness({ finish: async () => json({ error: 'unavailable' }, 503) });
  assert.equal((await h.handler(request())).status, 503);
  assert.equal(h.providerCalls().length, 1);
  const next = harness({ claimed: [] });
  assert.deepEqual(await (await next.handler(request())).json(), { processed: 0 });
  assert.equal(next.providerCalls().length, 0);
});

test('malformed queue identities are never sent or acknowledged with an arbitrary ID', async () => {
  const h = harness({ claimed: [{ ...queueItem, lease: 'not-a-lease' }] });
  assert.equal((await h.handler(request())).status, 503);
  assert.equal(h.providerCalls().length, 0);
  assert.equal(h.finishCalls().length, 0);
});
