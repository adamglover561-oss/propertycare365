import { createNotificationHandler } from '../shared/commercial-notifications.mjs';

// Isolated staging only. SQL and this worker both require the approved test route.
Deno.serve(createNotificationHandler({
  project: 'https://enswcgozxupywqxpvits.supabase.co',
  site: 'https://propertycare360-business-testing.onrender.com',
  keyName: 'PC360_ALERT_RESEND_KEY',
  claimRpc: 'pc360_notify_claim',
  revalidateRpc: 'pc360_notify_revalidate',
  finishRpc: 'pc360_notify_finish',
  idempotencyPrefix: 'pc360-commercial-notify-',
  testOnly: true,
}));
