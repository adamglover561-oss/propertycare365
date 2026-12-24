-- Apply phase 1 before deploying the portal. This function inherits the caller's Storage permissions.
BEGIN;
CREATE FUNCTION public.pc360_commercial_pdf_digest(p_file text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY INVOKER
 SET search_path TO ''
AS $function$
 select o.user_metadata->>'sha256'
 from storage.objects o
 where o.bucket_id='pc360-business-certificates' and o.name=p_file
 and o.user_metadata->>'validated'='pc360-pdf-1'
 and o.user_metadata->>'sha256' ~ '^[0-9a-f]{64}$'
 and (select auth.uid()) is not null
 limit 1
$function$
;
REVOKE EXECUTE ON FUNCTION public.pc360_commercial_pdf_digest(text) FROM public,anon;
GRANT EXECUTE ON FUNCTION public.pc360_commercial_pdf_digest(text) TO authenticated;
COMMIT;

-- Phase 2 applies only to certificate and completed-job PDF uploads after portal verification.
BEGIN;
CREATE POLICY pc360_pdf_server_only_insert ON storage.objects
 AS RESTRICTIVE FOR INSERT TO anon, authenticated
 WITH CHECK (bucket_id <> 'pc360-business-certificates');
COMMIT;
