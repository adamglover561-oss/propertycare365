-- Commercial release candidate; apply in an isolated test project first.
-- New RPC is additive. Existing clients are not modified until coordinated rollout.
BEGIN;
CREATE OR REPLACE FUNCTION pc360_self_service.report_fault_once(
 p_request uuid,p_property uuid,p_issue text,p_impact text,p_org uuid,
 p_guest_arrival date,p_model text,p_code text,p_context text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
 actor uuid := auth.uid();
 o uuid;
 existing public.pc360_business_jobs%ROWTYPE;
 created uuid;
 issue_text text := pg_catalog.btrim(p_issue);
BEGIN
 PERFORM pc360_self_service.verified_email();
 IF p_request IS NULL OR p_property IS NULL OR issue_text IS NULL
    OR pg_catalog.length(issue_text) NOT BETWEEN 1 AND 500
    OR p_impact IS NULL OR p_impact NOT IN ('unknown','routine','heating_hot_water','active_leak','safety_concern')
    OR pg_catalog.length(p_model)>160 OR pg_catalog.length(p_code)>80 OR pg_catalog.length(p_context)>500
 THEN RAISE EXCEPTION 'Invalid request details' USING ERRCODE='22023'; END IF;
 IF p_org IS NOT NULL THEN
   SELECT p.org_id INTO o FROM public.pc360_business_properties p
   JOIN public.pc360_business_members m ON m.org_id=p.org_id
   WHERE p.id=p_property AND p.org_id=p_org AND m.user_id=actor AND m.role='manager'
   FOR SHARE OF p,m;
 ELSE
   IF p_guest_arrival IS NOT NULL OR p_model IS NOT NULL OR p_code IS NOT NULL OR p_context IS NOT NULL
   THEN RAISE EXCEPTION 'Invalid staff request details' USING ERRCODE='22023'; END IF;
   SELECT i.org_id INTO o FROM pc360_self_service.invites i
   WHERE i.property_id=p_property AND i.accepted_by=actor AND i.revoked_at IS NULL
   LIMIT 1 FOR SHARE;
 END IF;
 IF o IS NULL THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
 INSERT INTO public.pc360_business_jobs(id,org_id,property_id,requested_by,issue,status,reported_impact,guest_arrival,appliance_model,fault_code,fault_context)
 VALUES(p_request,o,p_property,actor,issue_text,'New',p_impact,p_guest_arrival,p_model,p_code,p_context)
 ON CONFLICT(id) DO NOTHING RETURNING id INTO created;
 IF created IS NOT NULL THEN RETURN created; END IF;
 -- The existing PK serializes concurrent inserts with the same ID.
 -- Recheck ownership and the complete original payload, never reveal another user's job.
 SELECT * INTO existing FROM public.pc360_business_jobs WHERE id=p_request;
 IF FOUND AND existing.requested_by=actor AND existing.org_id=o AND existing.property_id=p_property
   AND existing.issue=issue_text AND existing.reported_impact=p_impact
   AND existing.guest_arrival IS NOT DISTINCT FROM p_guest_arrival
   AND existing.appliance_model IS NOT DISTINCT FROM p_model
   AND existing.fault_code IS NOT DISTINCT FROM p_code
   AND existing.fault_context IS NOT DISTINCT FROM p_context
 THEN RETURN existing.id; END IF;
 RAISE EXCEPTION 'Request reference unavailable' USING ERRCODE='42501';
END $$;
REVOKE ALL ON FUNCTION pc360_self_service.report_fault_once(uuid,uuid,text,text,uuid,date,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION pc360_self_service.report_fault_once(uuid,uuid,text,text,uuid,date,text,text,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.pc360_ss_report_fault_once(
 p_request uuid,p_property uuid,p_issue text,p_impact text,p_org uuid,
 p_guest_arrival date,p_model text,p_code text,p_context text
) RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path TO '' AS $$
 SELECT pc360_self_service.report_fault_once(p_request,p_property,p_issue,p_impact,p_org,p_guest_arrival,p_model,p_code,p_context)
$$;
REVOKE ALL ON FUNCTION public.pc360_ss_report_fault_once(uuid,uuid,text,text,uuid,date,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pc360_ss_report_fault_once(uuid,uuid,text,text,uuid,date,text,text,text) TO authenticated;
COMMIT;
-- Rollout: verify in isolated database and browser first; deploy RPC before HTML.
-- Legacy unkeyed paths remain available during compatibility window; retire them only
-- after checking old clients and any reminder/administrative integrations.
