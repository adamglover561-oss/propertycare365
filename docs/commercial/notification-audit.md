# Commercial notification audit

Checked on 11 December 2026, approximately 22:50 GMT. This was a read-only review: no settings changed, queue entries created, worker calls triggered or emails sent. No credential or token-hash values were retrieved.

## Subsequent authorized activation

Later in the same work session the main task verified the sender domain and existing credential, locked and checked the empty outbox, and enabled notification sending. The activation result was `enabled=true` with zero queued rows; a later independent read also confirmed it remained enabled. No test email was sent. The original read-only snapshot below records the earlier disabled state. Delivery to an inbox remains unverified.

## Original audit result

At the original audit snapshot, automatic fault and invitation email sending was disabled by the notification setting. The deployed worker, database triggers and scheduled job are present. At the time of the check there was no queue backlog, no open fault and no pending invitation.

Enabling the setting at that snapshot would leave the next worker run with nothing to send. This is a time-specific observation, not a guarantee about a later activation: inserting a fault or invitation creates an outbox row even while sending is disabled. Eligible queued events could therefore be sent after activation.

## Evidence and scope

The review used repository commit `47a149d8635cb2fce96cae0a08c48d769c156b53` on `feature/pc360-commercial-production`, plus read-only metadata from production project `banoyvyvkbnpbkwktoyo`.

Sources:

- [Notification worker](https://github.com/adamglover561-oss/propertycare365/blob/47a149d8635cb2fce96cae0a08c48d769c156b53/docs/commercial-production-notification-worker/index.ts)
- [Launch and notification SQL](https://github.com/adamglover561-oss/propertycare365/blob/47a149d8635cb2fce96cae0a08c48d769c156b53/docs/commercial-production-launch-and-notifications.sql)
- [Earlier owner-approval SQL](https://github.com/adamglover561-oss/propertycare365/blob/47a149d8635cb2fce96cae0a08c48d769c156b53/docs/commercial-production-owner-approval.sql)

The deployed `pc360-commercial-production-notifications` Edge Function, version 2, was ACTIVE. Its retrieved `index.ts` content was byte-for-byte equal to the worker source at the commit above. The live `enqueue`, `is_enabled`, `pc360_prod_notify_claim` and `pc360_prod_notify_finish` definitions matched the reviewed notification behavior. The earlier owner-approval script is historical context; this audit does not assert that its onboarding restrictions remain current.

| Live check | Result |
|---|---|
| Notification setting | `enabled=false` |
| Portal URL | `https://propertycare360-commercial.onrender.com` |
| Outbox rows, all states | 0 |
| Open faults | 0 |
| Pending, unexpired invitations | 0 |
| Fault enqueue trigger | Enabled, after insert on `pc360_business_jobs` |
| Invitation enqueue trigger | Enabled, after insert on `pc360_self_service.invites` |
| Verified bootstrap-operator recipient binding | Exactly 1 valid binding |
| Scheduled job | Active, every minute |
| Last 15 cron job runs | All recorded as succeeded |
| Service-role claim and finish privileges | Granted |
| Anonymous and authenticated claim privileges | Denied |

The broader review separately confirmed the sender domain and presence of the Resend credential. Those checks do not prove a successful send. A successful cron scheduler record also does not establish delivery by the worker or provider.

## Behavior reviewed

The notification setting is independent of customer enrolment. The migration defaults notification sending to disabled. The original snapshot was disabled; the inspected settings table does not record who last changed it or why. The later activation is recorded above.

Both insert triggers enqueue records without checking the sending switch. The claim function checks the switch and the worker token before claiming anything. While disabled it returns no work. There is no bulk backfill of earlier faults or invitations in the reviewed implementation.

The worker supports two message types:

| Event | Recipient | Message |
|---|---|---|
| New maintenance request | The single verified administrator bound through bootstrap and operator records | Request reference and administrator portal link |
| New property invitation | The email address on that invitation | Customer portal invitation link and seven-day expiry wording |

It does not send assigned-engineer alerts, customer job-status updates, quotation-decision messages, account-setup messages or membership/payment notifications. Those would require separate event handling.

## Reliability and remaining gaps

1. **Sending has not been tested end to end in this audit.** No email was sent. Provider acceptance, delivery to an inbox and bounce handling remain unverified.

2. **Recipient coverage is limited.** Fault notifications route to the bootstrap administrator rather than every relevant business manager or assigned engineer. Invitations route to their specified invitee. Activation does not add other recipients or notification types.

3. **Failure outcomes require reconciliation.** Provider rejection, unknown provider response and expired processing leases become terminal outcome states. They are not automatically returned to the queue. The worker uses a stable per-outbox idempotency key and avoids automatic resends after ambiguous outcomes, but this implementation has no operational reconciliation UI or delivery/bounce webhook tracking.

4. **Queue capacity is deliberately bounded.** Each worker invocation claims at most one message. The claim function limits attempts to 100 globally per rolling 24 hours, 30 per organisation and 10 invitations per organisation. Queued events older than 24 hours are cancelled. Faults are prioritised ahead of invitations.

5. **Stopping new claims does not retract an already claimed send.** The completion function can record an in-flight outcome after the sending switch is disabled. There were no in-flight or queued rows at the audited snapshot.

## If reactivating after a future pause

Recheck the queue and intended recipient binding immediately before activation. Any end-to-end test should use an explicitly authorised recipient. A successful test should distinguish worker execution, provider acceptance and actual receipt. Operational monitoring should surface rejected or unknown outcomes rather than describing a saved request as a delivered email or confirmed attendance.

The original audit was read-only. The later authorized activation and its limitations are recorded above.
