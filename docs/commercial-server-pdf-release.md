# Commercial PDF validation and download integrity
24 December 2026

The customer portal submits the original bytes of certificates and completed-job reports to the authenticated pc360-commercial-pdf function. Keep verify_jwt enabled. The handler checks a confirmed user, uses that user's permissions to verify each record and rechecks access after parsing. Only an immutable insert into the private PDF bucket uses the server credential. Neither photos nor checkout use that credential.

## Supported files and retry behaviour

The server admits supported, unlocked PDFs of up to 10 MiB after structural checks, including the cross-reference chain, catalog and page tree. A structural check cannot establish the truth of the contents, verify a digital signature or scan for malware. Export a new unlocked copy if a valid file uses an unsupported format. An identical retry uses the same inspection and file reference. A failed storage write can leave an incomplete record. Retry on that record. Never replace an existing object. Downloads verify the original SHA-256 against either the job path or the certificate digest returned under the caller's read permissions.

## Release order

1. Confirm the current server matches the three files under supabase/functions/pc360-commercial-pdf and the private production bucket has no pre-validation records. Verify fictional manager and engineer uploads, retries, wrong roles, wrong files and download scope on staging. The staged job read policy is confined to the isolated job. No real alerts or payments are needed.
2. Apply the digest function and grants in commercial-server-pdf-storage-gate.sql first. Ship the updated portal while retaining the existing foreground membership refresh. Check the exact deployed revision.
3. Apply the restrictive insert policy for this one bucket and confirm it is active. Existing files, authenticated read policies and unrelated buckets stay unchanged. A previously opened page must reload before attaching a PDF.
4. If a rollback is needed, revert to a compatible server-validated portal. Keep direct writes closed. Restore the previous production revision only in coordination with its upload policy. Avoid deleting or overwriting any stored document.

## Checks

Run with Node 24 in the repository root.

- node --experimental-strip-types tests/commercial-pdf-server.mjs
- node tests/commercial-pdf-client.mjs
- node tests/commercial-fault-reporting.cjs public/commercial-production-admin/index.html

App modules inspected for the 1.0.2 release and the current Commercial app did not upload PDFs directly. The upload controls are in the portal. Simulator results are separate evidence from an installed iPhone.
