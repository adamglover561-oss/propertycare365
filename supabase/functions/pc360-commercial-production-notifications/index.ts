import { createNotificationHandler } from '../shared/commercial-notifications.mjs';

// Production only. Preserve the existing sender credential and idempotency namespace.
Deno.serve(createNotificationHandler({
  project: 'https://banoyvyvkbnpbkwktoyo.supabase.co',
  site: 'https://propertycare360-commercial.onrender.com',
  keyName: 'PC360_COMMERCIAL_RESEND_KEY',
  claimRpc: 'pc360_prod_notify_claim',
  revalidateRpc: 'pc360_prod_notify_revalidate',
  finishRpc: 'pc360_prod_notify_finish',
  idempotencyPrefix: 'pc360-commercial-prod-',
  testOnly: false,
}));
