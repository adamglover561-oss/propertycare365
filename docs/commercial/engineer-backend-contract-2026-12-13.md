# Commercial engineer access and evidence

This change extends the existing Commercial tables and private buckets. It does not create a separate service-record system, enable customer payments, send authentication invitations, or change the emergency recipient.

## Operator and sign-in APIs

All RPCs require an authenticated Supabase session. Access decisions use the live database and the verified email in `auth.users`; user-editable JWT metadata is never an authority.

| RPC | Parameters | Result |
| --- | --- | --- |
| `pc360_operator_set_engineer` | `p_email text`, `p_display_name text`, `p_active boolean` | `email`, `user_id` (nullable while pending), `display_name`, `active`, `claimed` |
| `pc360_operator_list_engineers` | None | Same fields plus `updated_at`; verified existing engineers and pending approvals |
| `pc360_claim_engineer_access` | None | Zero or one row: `user_id`, `display_name`, `active` |

Only an existing operator can grant, revoke or reactivate an engineer. Approval for an email with no verified account remains pending. The user signs up normally using the copyable portal link, verifies that email, and then claims the already approved access. Claiming without an approval returns no rows so ordinary customer sign-in remains unaffected. Revoked engineers cannot claim the role again. Operators and engineers remain independent roles: revoking an engineer role does not remove operator access.

Reactivation restores access to assignments still attached to that engineer. The operator should reassign obsolete jobs before reactivating if that access should not resume. Assignment creation rejects inactive, unverified or banned engineers. Assignment changes receive a server-generated `assignment_id`; assigning the same person again preserves the existing generation. The notification migration consumes this identity to avoid duplicate or stale assignment messages.

## Assigned jobs and photographs

An active engineer can read only their current assigned jobs and the corresponding properties. The engineer may start a Planned job and complete an In progress job. Existing completion validation and immutability remain enforced. Identity, organisation, property, original report and scheduling fields cannot be changed through the engineer workflow.

Before and after photographs use the existing private `pc360-commercial-photos` bucket and exact paths:

- `{job_id}/before.jpg`
- `{job_id}/after.jpg`

Use `upsert: false`. Active assignees can append these files after the job is Completed; Cancelled jobs reject new evidence. Existing fault-photo access follows the same job read policy. No client UPDATE or DELETE policy is added for evidence.

## Certificate APIs

`pc360_engineer_create_certificate` accepts:

```text
p_request uuid
p_job uuid
p_kind text                  -- boiler_service | gas_safety | electrical | other
p_title text                 -- trimmed, 1–150 characters
p_file_sha256 text           -- 64 lowercase hexadecimal characters
p_due_date date = null
p_evidence_note text = null  -- required when a due date is supplied; maximum 1000 characters
```

The request UUID can be UUIDv8 derived by the client from the signed-in user, job, normalized metadata and file digest. The server accepts any non-null UUID. The certificate ID equals this UUID. The RPC derives organisation and property from the assigned job and creates the existing inspection and certificate rows atomically. An identical retry returns the same certificate and inspection; conflicting details or file digest are rejected.

It returns `certificate_id`, `inspection_id`, `org_id`, `property_id`, `storage_path`, `uploaded_at`. Upload the PDF to the existing private `pc360-business-certificates` bucket at the returned `{org_id}/{certificate_id}.pdf` path with `upsert: false`. The existing bucket limits files to PDF and 10 MB.

Call `pc360_engineer_finalize_certificate(p_request uuid)` after successful storage upload. It checks the current active assignment, uploader, exact storage object and PDF size/type metadata, then returns `certificate_id` and `uploaded_at`. It is idempotent. The file digest is an idempotency/input-integrity field, not a server-side scan or independent hash of the uploaded PDF. The client verifies matching bytes if a storage response is ambiguous before finalizing.

`pc360_engineer_list_certificates(p_job uuid)` returns `certificate_id`, `inspection_id`, `org_id`, `property_id`, `title`, `kind`, `confirmed_due_date`, `evidence_note`, `created_at`, `storage_path`, `uploaded_at`, `file_sha256`. Pending rows are returned only to the current assigned uploader; finalized evidence is available to the current assignee. This supports resuming an upload with its original metadata and the same PDF after a reload.

Customer certificate queries hide pending engineer-created certificate rows until finalization. Existing manager-created certificate records retain their behavior. The underlying inspection is created when the engineer reserves the certificate; it is not evidence that a PDF has already been uploaded. Interfaces must use the certificate upload state when showing document availability.

## Revocation and evidence delivery

New database and storage requests check active status and current assignment immediately; a stale JWT cannot retain engineer access. Prefer authenticated `storage.download()` and temporary Blob URLs in engineer screens. Previously issued signed URLs remain usable until their expiry, and previously downloaded files cannot be recalled. Revoke Blob URLs and clear displayed evidence on sign-out/view changes.

## Verification and rollback

Run `tests/commercial/engineer-access-acceptance.sql` only on isolated Commercial staging after the migration. It exercises actual RLS, column grants, RPC authorization, verified-email claims, client path tampering, immutable completion, uploads after completion, idempotency, cross-tenant access, immediate revocation, reassignment and dual-role administration. All synthetic auth users, tenant rows, storage metadata and queued events run within a transaction that ends in ROLLBACK. The final query must show zero fixture users and zero fixture storage metadata.

The SQL suite checks Storage authorization and metadata; separately exercise authenticated upload/download of harmless JPEG/PDF bytes through the Storage API before production. Verify a revoked or reassigned session cannot download the evidence again, and a wrong job/path upload fails.

Deployment rollback should restore the previous frontend while retaining the stricter database checks and private evidence. Do not drop engineer evidence columns or rows after real records exist. If an access grant was mistaken, revoke that specific engineer through the operator RPC; operator access remains intact. No production user is provisioned by the migration itself.

Supabase sources checked before implementation: [changelog](https://supabase.com/changelog.md), [row-level security](https://supabase.com/docs/guides/database/postgres/row-level-security), [Storage access control](https://supabase.com/docs/guides/storage/security/access-control), [database functions](https://supabase.com/docs/guides/database/functions).
