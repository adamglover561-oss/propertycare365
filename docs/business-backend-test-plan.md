# Business backend staging acceptance tests

Do not apply business-backend-candidate.sql to the production Home Care database. No separate database branch was available at inspection. Provision an isolated staging environment using fictional records, review costs first if a new service is needed.

## Organisation access
Create two test organisations A and B, with a manager and viewer in A, a manager in B, and an authenticated domestic user with no business membership. Test using their actual authenticated sessions, not service-role credentials:
- A manager can read A properties and add A inspections; cannot read or write B records.
- A viewer can read A but cannot add or alter properties, inspections or certificate metadata.
- Domestic and unauthenticated sessions cannot access any business records or storage files.
- No browser user can enrol a member, elevate roles, or change an existing record's organisation.
- Cross-organisation property/inspection and inspection/certificate relationships fail.
- Revoking organisation membership removes subsequent database and file access.

## Certificate storage
- Private PDF bucket only; maximum 10 MiB. Validate actual file contents before accepting customer uploads, not only claimed MIME. Use a trusted malware scanning and quarantine process before release.
- Verify authorised upload/download, deny cross-tenant paths and unauthenticated access. No public URLs. Prefer authenticated downloads; any signed URL should have a short lifetime and be treated as a bearer credential.
- Test missing/failed upload and retry with identical metadata; define privileged orphan cleanup, retention, deletion and audit rules. The candidate does not implement these operations.
- Verify no pre-existing permissive storage policies bypass the new bucket policies.

## Reminders
- Preview 60, 30, 14, 7 and 0 days before a manually confirmed due date; no reminders for an unknown date.
- Worker must use Europe/London calendar dates and recheck inspection date and recipient before dispatch; cancel stale unsent events when dates change.
- Unique outbox key prevents duplicate enqueue; it does not guarantee exactly-once email delivery. Implement claim/lease, retry, provider idempotency where supported, delivery logs and bounce handling.
- Test leap years, daylight-saving changes, year boundaries, overdue and newly entered dates. Do not silently send historic reminders.
- Scheduler, worker, recipients and delivery provider are not implemented in the candidate.

## Release
Run database security advisors and all tests above in staging; review deletion and privacy requirements; verify homeowner sign-in, billing, booking and existing report access are unchanged. No production deployment until review and user approval.
