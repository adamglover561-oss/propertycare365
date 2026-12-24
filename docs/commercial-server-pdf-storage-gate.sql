-- REVIEW ONLY. Do not auto-apply. Activate only after every supported web/native
-- evidence uploader uses the validated function and real isolated fixtures pass.
-- Existing SELECT and certificate/job metadata policies are left unchanged.
BEGIN;
CREATE POLICY pc360_pdf_server_only_insert ON storage.objects
 AS RESTRICTIVE FOR INSERT TO anon, authenticated
 WITH CHECK (bucket_id <> 'pc360-business-certificates');
COMMIT;
-- Rollback only this new policy if an approved legacy client cannot upload:
-- DROP POLICY IF EXISTS pc360_pdf_server_only_insert ON storage.objects;
-- This does not alter objects, read policies, photos, or other buckets.
