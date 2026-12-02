# Commercial staging fault alert

This worker is for the one approved, fictional staging test only. Do not deploy it to domestic or production. Its SQL sender slot starts empty. An ordinary queued job cannot be selected.

- `dispatch.sql` adds a private, expiring singleton test slot and service-role-only claim/finish operations.
- `dispatch-smoke.sql` verifies a leased slot, retry and simulated result with all fixtures rolled back.
- `index.ts` is the separately deployed Edge Function. It uses the staging project URL guard and a dedicated `x-pc360-runner-token` header. No secrets or recipient values are committed.
- Without a configured slot the worker is idle. A slot with `allow_send=false` records a simulation and does not contact Resend. A live single-test slot requires the exact same recipient as the deployment setting; the request cannot select a recipient.
- The provider payload always uses the approved fixed fictional caravan message. No job descriptions, user names, park data, fault metadata or links are copied from the database into the email.
- The worker reports provider acceptance, which is not proof of inbox delivery. Retried calls reuse one provider idempotency key. Retries are bounded to three attempts with a short delay; the lease expires after two minutes.

## Configuration and invocation

In the Commercial staging project's Edge Function secret store, set a generated 32+ character `PC360_ALERT_RUNNER_TOKEN`. For a live test only, securely configure `PC360_ALERT_RESEND_KEY` (sending-only, scoped to the verified domain), `PC360_ALERT_TEST_TO` (approved owner inbox), and `PC360_ALERT_MODE=single_test`. Server credentials must never be supplied to the static portal or committed to source.

The dry-run path needs only the runner token and a fictional job armed in the singleton slot with `allow_send=false`. For the approved real test, a privileged administrator separately arms exactly one newly created fictional job with the already approved recipient, an expiry of at most 15 minutes, and `allow_send=true`. Use a server-side POST to the staging function, with the dedicated runner token in `x-pc360-runner-token`; send no request body. Monitor the queue and provider event, then disarm the test and delete the controlled fixture as appropriate. No schedule is enabled at this time.

If bounded automated retry is needed for the single staged test, enable Supabase Cron and pg_net on Commercial staging only and store the same dedicated runner token in staging Vault. Schedule a POST every minute with the dedicated header, never the service-role key. Disable the schedule when the one test is resolved. A permanent production scheduler and recipient routing are separate work.
