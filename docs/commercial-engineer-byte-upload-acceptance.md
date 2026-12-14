# Staging engineer byte-upload acceptance

## Scope and current state

Prepared only. Do not execute the fixture until the release owner confirms the staged page, both engineer migrations and notification worker are ready. The live upload test also requires Adam's legitimate authenticated staging session. No authentication data or password was created or changed for this fixture.

Project: `enswcgozxupywqxpvits`. Entry: `https://propertycare360-business-testing.onrender.com/business-preview/engineer-pilot/`.

Use the existing verified Adam operator/engineer `960f86a5-ad6c-4153-b336-650ee00480ec`, fictional park `c63ff671-6d99-4822-a98d-f6eda1bb0010`, new property `ccc5fdf4-78b8-47dc-b614-4f101c90dc64` and new job `fb86a894-246d-4638-9554-7b92a8a13b54`.

The notification acceptance job `effd6580-64b4-46c5-8a7f-48cf147f8f75` and its property are unrelated and must not be changed by this check. Do not change Adam's account, engineer access, park, routes or notification settings.

## Files

Run from the release repository only if fixtures need to be regenerated:

```sh
python scripts/prepare-commercial-engineer-byte-fixtures.py
```

The generated files are at `/workspace/shared/pc360-engineer-fixtures/`:

| File | Size | Use |
| --- | ---: | --- |
| `before-test.jpg` | 52,614 bytes | Synthetic BEFORE WORK image |
| `after-test.jpg` | 49,887 bytes | Synthetic AFTER WORK image |
| `service-record-test.pdf` | 2,020 bytes | One-page fictional service-record fixture |
| `manifest.json` | — | Exact IDs, object paths, source sizes and SHA-256 hashes |

PDF SHA-256: `9ac623d8f3cf5a3f8cc3b5a12f0b23543e536151930a398b9fff4d284404e2de`.

Do not compare a downloaded photo's hash against its source JPEG: the product deliberately decodes and re-encodes photographs. Verify returned photo bytes by decoding/viewing the visible BEFORE WORK or AFTER WORK marker, positive size and JPEG content type. The PDF is preserved exactly; its downloaded hash must match.

## Fixture creation

Execute `supabase/tests/commercial-engineer-bytes-adam-create.sql` on staging once. The script refuses existing fixture IDs, unexpected triggers, a changed staging identity, or a changed route. It inserts only the synthetic property, planned job and Adam assignment. It removes this job's ordinary fault alert, legacy fault alert and newly generated assignment alert inside the same transaction. No concurrent worker can see those uncommitted queue rows.

Record the returned assignment ID. Both notification counts must be zero. This setup uses privileged SQL only to create disposable test data; it does not prove authenticated Storage access. Genuine UI upload/download is the separate check below.

## Exact authenticated UI flow

1. Open the staging entry above and sign in securely as Adam. As Adam is an operator as well as an engineer, use the root pilot entry, then **My engineer diary**. A direct `?engineer=1` link intentionally does not retain an operator customer session.
2. Find **[STAGING ONLY] Engineer byte upload acceptance**. Confirm the full synthetic issue text and planned status. Change the status to **In progress**, save, and wait for the saved state.
3. Expand **Job photographs** and select **Load private photos**. Choose `/workspace/shared/pc360-engineer-fixtures/before-test.jpg` under **Before work photo**, then **Upload before work photo**. Require **Private photo recorded.** Select **View before work photo** and confirm the returned image visibly says BEFORE WORK and STAGING ONLY.
4. Complete this synthetic job with outcome **Fault resolved**, summary exactly `STAGING ONLY - upload transport acceptance completed; no real work was carried out.` and no follow-up. Save and verify the completion record. These exact fields are checked by the strict cleanup.
5. After completion, expand **Job photographs**, reload, choose `/workspace/shared/pc360-engineer-fixtures/after-test.jpg` under **After work photo**, then upload and view it. Require the AFTER WORK marker. This also confirms that later evidence is accepted without editing the completed narrative.
6. Expand **Certificates and service reports**. Select **Other inspection**. Enter title exactly `STAGING ONLY - byte upload service record`. Leave next due date and evidence blank. Choose `/workspace/shared/pc360-engineer-fixtures/service-record-test.pdf`, then **Upload job document**.
7. Require **Service document recorded for this job and property.** Select **Load service records**, then **Download STAGING ONLY - byte upload service record**. Verify that the downloaded PDF is readable and hashes to the SHA-256 above. Retry only with the same file/details if a response is interrupted; the app reuses the same request ID.
8. Run `supabase/tests/commercial-engineer-bytes-adam-status.sql`. Require two JPEG objects, one PDF object of 2,020 bytes, exactly one finalized certificate and its associated `other` inspection, matching PDF hash, and zero ordinary/legacy notification rows. Capture the UI state and returned metadata as the acceptance evidence.

Expected private Storage destinations:

| Bucket | Object name |
| --- | --- |
| `pc360-commercial-photos` | `fb86a894-246d-4638-9554-7b92a8a13b54/before.jpg` |
| `pc360-commercial-photos` | `fb86a894-246d-4638-9554-7b92a8a13b54/after.jpg` |
| `pc360-business-certificates` | `c63ff671-6d99-4822-a98d-f6eda1bb0010/6b3831c8-17d2-8eb0-a65e-0b0077db452e.pdf` |

The certificate ID is computed from Adam's ID, job, exact document metadata and PDF digest by the same request-identity algorithm used in the product. If any metadata differs, stop and inspect; do not broaden cleanup to all park certificates.

## Cleanup sequence

1. Save the acceptance evidence and leave/close the fixture diary so no upload is pending.
2. In the authorized Supabase Storage dashboard, or through an already authorized Storage API admin client, remove only the three exact fixture objects above. Check the status output first: if an unexpected object appears, inspect it instead of removing a whole park folder. Engineers cannot delete evidence through the app because evidence is append-only.
3. Confirm those objects no longer exist via the Storage API/UI. Never run a SQL delete against `storage.objects`: removing its metadata alone does not correctly remove stored bytes.
4. Execute `supabase/tests/commercial-engineer-bytes-adam-cleanup.sql`. It refuses remaining Storage objects, unexpected photos/documents, changed property/job content, changed assignment, extra jobs, quotes, work logs, appliances, invitations, reminders, mock routes, alert campaigns or new foreign-key dependency tables. It removes only the known synthetic certificate/inspection, assignment, job and property.
5. Require every returned residual count to be zero. Rerunning creation or cleanup blindly is deliberately rejected. Inspect partial/interrupted runs using the read-only status script.

## Schema findings and limitations

Read-only inspection of the actual staging schema confirmed both the assignment notification trigger and engineer evidence RPCs. Property rows currently contain `id`, `org_id`, `name`, `property_type`, `fuel`, `postcode`; there is no `parent_property_id`. The unused engineer diary selection of that column was removed, without changing its other production uses. Canonical production and regenerated staging scripts passed syntax checks and all 32 focused engineer DOM checks.

The rollback SQL suite verifies policies and metadata paths; this live check must still transfer real JPEG and PDF bytes through the authenticated Storage service. Metadata-only inserts are not a substitute. An existing Adam operator session proves the functional upload/download journey, while the separate restricted-role rollback suite covers assignment isolation and revocation.

If no Adam session is available, use secure user sign-in; do not recover existing tokens, change Adam's password or create a different identity as part of this fixture. A separately authorized future isolated test could use Supabase Auth Admin `createUser` with a verified synthetic address and a random password, then normal password sign-in and user-JWT Storage requests. That requires legitimate Auth Admin access; no such identity, password, token or secret was created or retrieved here.
