# Commercial engineer staging execution status

Checkpoint: both reviewed migrations applied and registered; access and notification acceptance passed; staging worker version 7 verified; Adam-only assignment email delivered.

Project: `enswcgozxupywqxpvits` (Commercial staging only).

## Applied staging changes and validation

- The release coordinator applied the exact committed access and notification migration sources from commit `1cdfe2ab585f0c58b65401d395c571a6292035a2` through the authenticated staging SQL editor. Editor/source equality was verified before execution. Both returned **Success. No rows returned.**
- Fresh read-only database checks confirmed `pc360_engineering`, its approvals table, the engineer `active` column, access claim RPC, assignment delivery RPC and notification revalidation RPC exist.
- The real-database access rollback suite passed: verified approval and claim, assignment scope, immutable completion, private evidence after completion, idempotency, revocation, reassignment and dual-role operator behavior. Post-rollback counts were zero fixture users and zero fixture Storage metadata rows.
- Corrected staging frontend is live at commit `237eff155d9b712bcbb66707b915e18f68587746`.
- The coordinator ran both guarded migration-history registration scripts successfully. Fresh read-only checks confirmed both CLI filename versions, exact migration names, one source entry per migration and the original source SHA256 values below. These scripts registered metadata only; they did not replay DDL.

| Migration version | Name | Verified stored source SHA256 |
| --- | --- | --- |
| `20261213110844` | `commercial_engineer_access_and_evidence` | `93fb339f60d7126f7343aaabf430dd8e059d74af08fd170fdee92c41d661a1c1` |
| `20261213111052` | `commercial_engineer_notifications` | `7d7e107595a99a978538ba1bc3ee07d53c1439d548e1f785a455409c8728ac13` |

## Notification acceptance investigation

The first actual browser execution of the original notification rollback suite failed with **`P0001: Expired event replayed`**. An explicit rollback followed; the fixture-user count was zero.

The failing assertion combined a mutating claim RPC and a read of the resulting outbox state within one SQL expression. Read-only `EXPLAIN` reported independent InitPlans for the function scan and state read. This permits the assertion to observe the earlier queued state rather than the function's cancellation. The preceding stale-lease test already used sequential statements and passed.

The test-only correction:

- Checks that the target fixture is still queued and exactly 25 hours old before claiming.
- Calls the claim RPC in its own statement and rejects any returned row.
- Reads the resulting state in a subsequent statement and requires `cancelled`, using `IS DISTINCT FROM` so a missing row fails too.
- Separates initial late provider acceptance from its duplicate-rejection check to make invocation order explicit.

The revised suite parses successfully: 29 SQL statements and 7 PL/pgSQL blocks. Its SHA256 is `798c68cfd0e67874326165bbf85f212ab3273ccdc28eb843b81e0faa959aac82` (committed in candidate `d72a254ef3281ba047be8637666178a182fd471d`). The coordinator reran that exact committed test in the staging SQL editor and received **PASS** for assignment deduplication, verified recipient, access/reassignment/banned checks, staging recipient restriction, stale lease/expiry, in-flight acknowledgement and operator status scope. Rollback completed with **zero fixture users remaining**. This confirms the original failure was in assertion sequencing; the notification migration is unchanged.

## Staging worker deployment

After the real-database rollback pass, `pc360-commercial-notification-worker` was deployed successfully as **version 7, ACTIVE**, with its existing `verify_jwt=false` configuration. Bundle SHA256: `2d8551bf8fa71cddfe4e87454da06f6cf59b68d6a6c7e58b7a5a44c79c8b8dc0`.

Both source files were checked against the deployment manifest before upload, then fetched back from the deployed function and compared for exact content equality:

| File | SHA256 |
| --- | --- |
| `pc360-commercial-notification-worker/index.ts` | `a887f1593e6ad1eeca7ad4c1ffdc2d5da2a9c51cc766441abcc037b6bde6fc81` |
| `shared/commercial-notifications.mjs` | `4ec01a6b9a1572c0e0f86ebd54bbc6f3b3ec6126770fa0e286d27df95dc1ea9a` |

Only the staging function was deployed. The deployment tool returned successfully without a pending request or approval interruption.

## Adam-only email delivery acceptance

The coordinator created the isolated notification fixture through the staging SQL editor. A fresh read-only query returned:

| Evidence | Observed value |
| --- | --- |
| Fictional job | `effd6580-64b4-46c5-8a7f-48cf147f8f75` |
| Current assignment | `55dbbbde-860b-410a-a4db-0c618ce5b260` |
| Notification | `6b69717d-0697-4caf-b31f-a9fd54361bd1` |
| Queue state | `provider_accepted` |
| Finished at | `2026-12-14 03:12:02.212734+00` (database UTC timestamp) |
| Provider receipt | `01a27289-2c25-7393-9854-f37ca68d3761` |
| Assignment notification count | `1` |
| Ordinary fault notifications | `0` |
| Legacy fault notifications | `0` |

Resend's receipt lookup independently reported **`delivered`**, with Adam as the sole recipient. The subject was `[STAGING TEST] Property Care 360 — job assigned to you`. The body identifies this as a fictional assignment requiring no attendance and includes the correct live staging engineer portal URL: `https://propertycare360-business-testing.onrender.com/business-preview/engineer-pilot/?customer=1&engineer=1`. It contains the assignment reference and generic guidance, with no property/customer details.

The separate private-byte fixture remains available for the authenticated upload test: job `fb86a894-246d-4638-9554-7b92a8a13b54`, current assignment `17ec0b1d-6b66-477e-9f42-5f13ff6f5052`. Read-only verification found **zero** assignment, ordinary fault and legacy fault notification rows for that fixture. No cleanup was performed by this execution agent.

## Tool transport limitation

Three mutable-tool attempts remained unresolved until the coordinator interrupted them: initial migration application (**aborted by user after 383.3s**), migration-history registration (**283.9s**) and notification rollback execution (**154.4s**). None returned a PostgreSQL error, automatic approval rejection, stated review reason or elicitation prompt. These were unresolved tool requests, not demonstrated approval rejections.

Read-only database activity checks showed no active write transaction or lock blocker during the unresolved calls. No duplicate mutation was sent while its outcome was unknown. Mutable SQL tool calls are now stopped; the coordinator is using the authenticated SQL editor.

## Source checksums and remaining release gates

```text
access:        93fb339f60d7126f7343aaabf430dd8e059d74af08fd170fdee92c41d661a1c1
notifications: 7d7e107595a99a978538ba1bc3ee07d53c1439d548e1f785a455409c8728ac13
```

The real private Storage byte upload and final fixture cleanup remain outstanding. Both labelled fixtures are retained for the authenticated diary check; the notification receipt is already delivered and must not be resent. The previously supplied staging sign-in was rejected. A legitimate secure staging sign-in is needed to complete the actual photo/PDF upload and download journey; no password, account, existing token or authentication setting was changed. No production engineer migration, grant, worker or website release has been performed.

Post-DDL advisors completed security, performance and health checks. Existing warnings remain for disabled leaked-password protection and `pg_net` in public. Multiple-permissive-policy performance findings total six: the prior four plus certificate and inspection SELECT policies supporting the different authorized roles. There was no new security warning.

