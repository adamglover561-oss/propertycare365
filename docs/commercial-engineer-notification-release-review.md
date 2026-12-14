# Commercial engineer notification release review

Reviewed 13 December 2026 using read-only Supabase function metadata/source and staging database queries. No deployment, database mutation or email send was performed during this review.

## Deployment settings

| Environment | Project | Function | Existing version | `verify_jwt` | Import map |
|---|---|---|---:|---|---|
| Staging | `enswcgozxupywqxpvits` | `pc360-commercial-notification-worker` | 6 | `false` | None |
| Production | `banoyvyvkbnpbkwktoyo` | `pc360-commercial-production-notifications` | 5 | `false` | None |

The deployment manifest is `docs/commercial-engineer-notification-deploy.json`. It records each previous deployed bundle hash and the SHA-256 of each local release file. For each function, send exactly two files to `deploy_edge_function`:

- `<function-name>/index.ts`, sourced from the matching `supabase/functions/<function-name>/index.ts`.
- `shared/commercial-notifications.mjs`, sourced from `supabase/functions/shared/commercial-notifications.mjs`.

Set `entrypoint_path` to `<function-name>/index.ts` and `verify_jwt` to `false`. Omit `import_map_path`; no Deno configuration or import-map file exists for these workers. The relative `../shared/commercial-notifications.mjs` import must retain this layout. The manifest contains source paths and hashes, so populate the tool's `files[].content` from those files before deployment.

The wrappers preserve their existing project URL, site allowlist, sending key name, sender address, claim/finish RPC names and provider idempotency prefix. The request must still be POST, the environment must match the expected project, and `x-pc360-worker-token` must pass the existing format check and database hash validation. Database calls still use the server-side service-role credential. Browser authentication is not used for this scheduled worker.

Intentional changes are assignment messages, current assignment/access/verified-email/Auth-ban checks before each attempt, bounded same-key provider retries, stronger queue input validation, and retaining queued work when the sender credential is missing. Production urgent fault recipient selection remains the verified bootstrapped operator. Staging retains its verified administrator-only/test-only route.

Apply the access migration and notification migration before deploying the new worker. Deploy the staging worker before committing the acceptance fixture. The old deployed workers support only fault/invitation messages, so do not create assignments during the migration-to-worker deployment interval. Publish the new engineer pilot page before sending its link.

## Staging facts verified

- Adam's existing staging Auth ID is `960f86a5-ad6c-4153-b336-650ee00480ec`, email `adamglover561@gmail.com`. His email is confirmed, his account is not banned, and he has an operator row and an existing engineer row. The access migration adds the active field; the live fixture checks it before proceeding.
- The existing enabled route is `Fictional handover park`, ID `c63ff671-6d99-4822-a98d-f6eda1bb0010`. Its administrator is Adam and `test_only` is true.
- Notifications are enabled for `https://propertycare360-business-testing.onrender.com`.
- Cron job `pc360-commercial-notification-worker` is active every minute. The older mock fault cron is inactive.
- At review time the queue contained three historical provider-accepted messages: two faults and one invitation. No pending message was observed. The new worker RPC contracts were not yet installed at this review snapshot.

## One-email Adam acceptance

Run the rollback suites first. These live acceptance files have been parsed as SQL and PL/pgSQL but have not been executed by the reviewer.

1. Deploy the new staging worker with the settings above, and confirm the pilot page is available at `https://propertycare360-business-testing.onrender.com/business-preview/engineer-pilot/?customer=1&engineer=1`.
2. Execute `supabase/tests/commercial-engineer-notification-adam-create.sql` once. This commits a clearly labelled synthetic property and planned job in the existing fictional park, assigned only to Adam. It removes only that new job's normal fault alert rows inside the same transaction, before any worker can see them. It checks that the one remaining assignment recipient is exactly Adam. It does not change settings, credentials, routes, Adam's access, or other queued work.
3. Let the existing minute scheduler process the event, then run `supabase/tests/commercial-engineer-notification-adam-status.sql`. Expected evidence is one assignment notification, zero ordinary/legacy fault notifications, `provider_accepted`, and a non-null provider receipt. Use the receipt for provider-side delivery lookup if required. Provider acceptance alone is not evidence of inbox delivery.
4. Check Adam can open the labelled job through the pilot diary and that the operator card reports the current assignment's email status. Keep this fixture for notification acceptance only: do not reassign it or upload evidence to it. The access/evidence suites cover those separate behaviours.
5. Record the result and provider receipt, then execute `supabase/tests/commercial-engineer-notification-adam-cleanup.sql`. It removes only the labelled property/job/current assignment and its notification record. It leaves Adam, the existing park, its route and sending configuration intact. Cleanup refuses to discard an in-flight/uncertain provider outcome and stops if the fixture has acquired photos, certificates, quotes or work logs.

Fixture identifiers:

| Record | ID |
|---|---|
| Property | `bc130e41-6ba1-49bf-a43e-dc8fb7499ad1` |
| Job | `effd6580-64b4-46c5-8a7f-48cf147f8f75` |

The assignment and notification IDs are generated transactionally and returned by the create/status queries. Capture them with the receipt before cleanup. Do not rerun the create script after cleanup merely to repeat a provider send.

## Verification status

The notification worker's 17 mocked tests passed. The notification migration and rollback suite passed both PostgreSQL SQL and PL/pgSQL parsing after correction of the daily-cap CASE expression. All three Adam live acceptance scripts also passed SQL/PL/pgSQL parsing. Database execution, deployment, actual email acceptance and cleanup remain root's release steps.
