// Shared notification delivery logic. Queue permissions and recipient selection stay in SQL.
// Provider retries reuse one frozen payload and idempotency key within this invocation only.
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const email = /^[^\s<>@]+@[^\s<>@]+\.[^\s<>@]+$/;
const allowedKinds = new Set(['fault', 'invitation', 'assignment']);
const response = (value, status = 200) => Response.json(value, {
  status, headers: { 'Cache-Control': 'no-store' },
});

export function notificationMessage(config, item) {
  const staging = config.testOnly === true;
  const signIn = config.site + (staging ? '/business-preview/staging/access/' : '/?customer=1');
  const engineerSignIn = config.site + (staging ? '/business-preview/engineer-pilot/?customer=1&engineer=1' : '/?customer=1&engineer=1');
  if (item.kind === 'assignment') return {
    subject: (staging ? '[STAGING TEST] ' : '') + 'Property Care 360 — job assigned to you',
    text: (staging ? 'This is a fictional engineer assignment test. No attendance is required.\n\n' : '') +
      'A maintenance job has been assigned to you in Property Care 360 Commercial. ' +
      'Sign in to your engineer diary to review the job and its current status.\n\n' +
      'Assignment reference: ' + item.event_id + '\n' + engineerSignIn + '\n\n' +
      'An assignment does not confirm an appointment. Agree attendance with the operator. ' +
      'If the job no longer appears, check with the operator before travelling.',
  };
  if (item.kind === 'invitation') return {
    subject: staging ? '[STAGING TEST] Property Care 360 staff invitation' : 'Your Property Care 360 property invitation',
    text: (staging ? 'Fictional invitation test. No real maintenance contract is created.\n\n' : '') +
      'You have been invited by your business owner to report maintenance issues through Property Care 360 Commercial. ' +
      'Use your invited email address. This invitation expires after seven days.\n\n' +
      signIn + '#invite=' + item.event_id + '\n\nIf you did not expect this invitation, ignore this email.',
  };
  return {
    subject: staging ? '[STAGING TEST] Property Care 360 new fault' : 'Property Care 360 — new maintenance request',
    text: (staging ? 'This is a fictional fault test. No attendance is required.\n\n' : '') +
      'A new maintenance request is available in Property Care 360 Commercial. ' +
      'Sign in to review the property, reported issue and urgency.\n\nReference: ' + item.event_id + '\n' +
      config.site + (staging ? '/business-preview/staging/?admin=1' : '/') +
      '\n\nA recorded request does not confirm attendance.',
  };
}

export function createNotificationHandler(config, dependencies = {}) {
  const fetcher = dependencies.fetch ?? globalThis.fetch;
  const env = dependencies.env ?? ((name) => globalThis.Deno?.env.get(name));
  const delay = dependencies.delay ?? ((ms) => new Promise((resolve) => setTimeout(resolve, ms)));
  const attempts = 3;

  return async function handleNotification(request) {
    if (request.method !== 'POST') return response({ ok: false }, 405);
    const token = request.headers.get('x-pc360-worker-token') ?? '';
    const service = env('SUPABASE_SERVICE_ROLE_KEY') ?? '';
    if (env('SUPABASE_URL') !== config.project || !service || !/^[0-9a-f-]{72}$/.test(token)) {
      return response({ ok: false }, 401);
    }
    const key = env(config.keyName) ?? '';
    // Do not consume queued work when the sending credential is unavailable.
    if (!key) return response({ state: 'sender_unconfigured' }, 503);

    async function rpc(name, params) {
      const result = await fetcher(config.project + '/rest/v1/rpc/' + name, {
        method: 'POST',
        headers: { apikey: service, Authorization: 'Bearer ' + service, 'Content-Type': 'application/json' },
        body: JSON.stringify(params), signal: AbortSignal.timeout(6500),
      });
      if (!result.ok) throw new Error('queue');
      return result.json();
    }

    try {
      const claimed = await rpc(config.claimRpc, { p_token: token });
      if (!Array.isArray(claimed)) return response({ ok: false }, 503);
      const item = claimed[0];
      if (!item) return response({ processed: 0 });
      if (!uuid.test(item.id ?? '') || !uuid.test(item.lease ?? '')) return response({ ok: false }, 503);

      let state = 'sender_unconfigured';
      let providerRef = null;
      const valid = item.site_url === config.site && uuid.test(item.event_id ?? '') &&
        typeof item.recipient === 'string' && item.recipient.length <= 254 && email.test(item.recipient) &&
        allowedKinds.has(item.kind) && (!config.testOnly || item.test_only === true);

      if (valid) {
        const message = notificationMessage(config, item);
        // Freeze the recipient/content across retries: one key always means one exact email.
        const payload = JSON.stringify({
          from: 'Property Care 360 <alerts@propertycare360.co.uk>',
          to: [item.recipient], subject: message.subject, text: message.text,
        });
        const idempotencyKey = config.idempotencyPrefix + item.id;
        state = 'provider_unknown';
        let uncertainAttempt = false;
        for (let attempt = 0; attempt < attempts; attempt += 1) {
          // The current lease, assignment generation, role and email are checked before every attempt.
          // A failed RPC never falls through to the provider.
          const stillAllowed = await rpc(config.revalidateRpc, {
            p_token: token, p_id: item.id, p_lease: item.lease, p_recipient: item.recipient,
          });
          if (stillAllowed !== true) return response({ processed: 0, state: attempt === 0 ? 'cancelled' : 'provider_unknown' });

          let retryable = false;
          let retryAfter = 500 * (2 ** attempt);
          try {
            const result = await fetcher('https://api.resend.com/emails', {
              method: 'POST',
              headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json', 'Idempotency-Key': idempotencyKey },
              body: payload, signal: AbortSignal.timeout(8000),
            });
            if (result.ok) {
              const data = await result.json();
              if (typeof data.id === 'string' && uuid.test(data.id)) {
                state = 'provider_accepted'; providerRef = data.id;
              }
              break;
            }
            retryable = result.status === 429 || result.status >= 500;
            const requestedWait = Number(result.headers.get('retry-after'));
            if (requestedWait > 0 && Number.isFinite(requestedWait)) retryAfter = Math.min(5000, Math.max(retryAfter, requestedWait * 1000));
            if (result.status >= 500) uncertainAttempt = true;
            if (!retryable) { state = uncertainAttempt ? 'provider_unknown' : 'provider_rejected'; break; }
          } catch {
            // A lost response can follow acceptance. Resend's same-key retry prevents a second email.
            retryable = true;
            uncertainAttempt = true;
          }
          if (!retryable || attempt === attempts - 1) break;
          await delay(retryAfter);
        }
      }

      const finished = await rpc(config.finishRpc, {
        p_token: token, p_id: item.id, p_lease: item.lease, p_state: state, p_ref: providerRef,
      });
      return response({ processed: finished === true ? 1 : 0, state: finished === true ? state : 'provider_unknown' });
    } catch {
      // A stale lease is retained as provider_unknown for reconciliation, never automatically requeued.
      return response({ ok: false }, 503);
    }
  };
}
