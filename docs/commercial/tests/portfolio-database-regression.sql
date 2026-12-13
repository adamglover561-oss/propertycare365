-- Production-safe regression: every fixture is rolled back, no email is sent.
-- Run as the database administrator through an authenticated management tool.
BEGIN;
DO $$
DECLARE a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
BEGIN
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at,created_at,updated_at)
 VALUES(a,'authenticated','authenticated','pc360-audit-'||a||'@example.invalid',now(),now(),now()),
       (b,'authenticated','authenticated','pc360-audit-'||b||'@example.invalid',now(),now(),now()),
       (c,'authenticated','authenticated','pc360-audit-'||c||'@example.invalid',now(),now(),now());
 PERFORM set_config('pc360.audit_user_a',a::text,true);
 PERFORM set_config('pc360.audit_user_b',b::text,true);
 PERFORM set_config('pc360.audit_user_c',c::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
END $$;
SET LOCAL ROLE authenticated;
DO $$
DECLARE o uuid; p uuid; q jsonb; denied boolean:=false;
BEGIN
 o:=public.pc360_ss_create_owner('PC360 transactional audit A');
 IF public.pc360_ss_create_owner('PC360 transactional audit A')<>o THEN RAISE EXCEPTION 'Business setup was not idempotent'; END IF;
 PERFORM set_config('pc360.audit_org_a',o::text,true);
 p:=public.pc360_add_property_with_appliances(o,'Six boilers','commercial','gas','pl25',6,0,0,0);
 PERFORM set_config('pc360.audit_property_a',p::text,true);
 IF (SELECT count(*) FROM public.pc360_business_appliances WHERE property_id=p)<>6 THEN RAISE EXCEPTION 'Six appliances were not added atomically'; END IF;
 IF EXISTS(SELECT 1 FROM public.pc360_business_appliances WHERE property_id=p AND (make IS NOT NULL OR model IS NOT NULL OR serial_number IS NOT NULL)) THEN RAISE EXCEPTION 'Optional identifiers unexpectedly required'; END IF;
 PERFORM public.pc360_save_estimate_draft(o,'{"v":1,"plan":"custom","rows":[[6,0,0,0]],"calls":5,"service":true,"grouped":false,"review":false}'::jsonb);
 q:=public.pc360_check_membership_estimate(o);
 IF (q->>'monthly_estimate_pence')::integer<>7999 OR NOT (q->>'portfolio_counts_match')::boolean THEN RAISE EXCEPTION 'Six-boiler estimate did not match £79.99'; END IF;
 UPDATE public.pc360_business_appliances SET make='Audit make',model='Audit model',serial_number='Audit serial' WHERE id=(SELECT id FROM public.pc360_business_appliances WHERE property_id=p LIMIT 1);
 IF (SELECT count(*) FROM public.pc360_business_appliances WHERE property_id=p AND serial_number='Audit serial')<>1 THEN RAISE EXCEPTION 'Deferred appliance details could not be saved'; END IF;
 BEGIN PERFORM public.pc360_add_property_with_appliances(o,'Invalid quantity','commercial','gas','PL25',21,0,0,0); EXCEPTION WHEN invalid_parameter_value THEN denied:=true; END;
 IF NOT denied OR (SELECT count(*) FROM public.pc360_business_properties WHERE org_id=o)<>1 THEN RAISE EXCEPTION 'Invalid property creation not rejected atomically'; END IF;
 denied:=false;
 BEGIN PERFORM public.pc360_save_estimate_draft(o,'{"v":1,"plan":"custom","rows":[[1.5,0,0,0]],"calls":5,"service":true,"grouped":false,"review":false}'::jsonb); EXCEPTION WHEN invalid_parameter_value THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Fractional quantities accepted'; END IF;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('pc360.audit_user_b'),'role','authenticated')::text,true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE o uuid; q jsonb; denied boolean:=false; foreign_org uuid:=current_setting('pc360.audit_org_a')::uuid;
BEGIN
 IF EXISTS(SELECT 1 FROM public.pc360_business_properties WHERE org_id=foreign_org) OR EXISTS(SELECT 1 FROM public.pc360_business_appliances WHERE org_id=foreign_org) OR EXISTS(SELECT 1 FROM public.pc360_business_estimate_drafts WHERE org_id=foreign_org) THEN RAISE EXCEPTION 'Another business data was visible'; END IF;
 BEGIN PERFORM public.pc360_save_estimate_draft(foreign_org,'{}'::jsonb); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Another business estimate write accepted'; END IF;
 denied:=false;
 BEGIN PERFORM public.pc360_add_property_with_appliances(foreign_org,'Forbidden','commercial','gas','PL25',1,0,0,0); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Another business property write accepted'; END IF;
 o:=public.pc360_ss_create_owner('PC360 transactional audit B');
 PERFORM public.pc360_add_property_with_appliances(o,'Gas property','rental','gas','PL25',1,0,0,0);
 PERFORM public.pc360_add_property_with_appliances(o,'Oil property','rental','oil','PL25',0,0,1,0);
 PERFORM public.pc360_add_property_with_appliances(o,'Cylinder property A','rental','unknown','PL25',0,0,0,1);
 PERFORM public.pc360_add_property_with_appliances(o,'Cylinder property B','rental','unknown','PL25',0,0,0,1);
 PERFORM public.pc360_save_estimate_draft(o,'{"v":1,"plan":"custom","rows":[[1,0,0,0],[0,0,1,0],[0,0,0,1],[0,0,0,1]],"calls":10,"service":true,"grouped":false,"review":false}'::jsonb);
 q:=public.pc360_check_membership_estimate(o);
 IF (q->>'monthly_estimate_pence')::integer<>9583 OR NOT (q->>'portfolio_counts_match')::boolean THEN RAISE EXCEPTION 'Four-property estimate did not match £95.83'; END IF;
 PERFORM public.pc360_save_estimate_draft(o,'{"v":1,"plan":"custom","rows":[[2,0,0,0],[0,0,1,0],[0,0,0,1],[0,0,0,1]],"calls":10,"service":true,"grouped":false,"review":false}'::jsonb);
 q:=public.pc360_check_membership_estimate(o);
 IF (q->>'portfolio_counts_match')::boolean THEN RAISE EXCEPTION 'Mismatched portfolio quantities not detected'; END IF;
END $$;
RESET ROLE;
INSERT INTO public.pc360_business_members(org_id,user_id,role) VALUES(current_setting('pc360.audit_org_a')::uuid,current_setting('pc360.audit_user_c')::uuid,'viewer');
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('pc360.audit_user_c'),'role','authenticated')::text,true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE denied boolean:=false; changed integer;
BEGIN
 BEGIN PERFORM public.pc360_add_property_with_appliances(current_setting('pc360.audit_org_a')::uuid,'Viewer forbidden','commercial','gas','PL25',1,0,0,0); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Viewer created property'; END IF;
 UPDATE public.pc360_business_appliances SET model='Forbidden viewer edit' WHERE property_id=current_setting('pc360.audit_property_a')::uuid;
 GET DIAGNOSTICS changed=ROW_COUNT;
 IF changed<>0 THEN RAISE EXCEPTION 'Viewer edited appliances'; END IF;
 IF EXISTS(SELECT 1 FROM public.pc360_business_estimate_drafts) THEN RAISE EXCEPTION 'Viewer saw manager-only estimate'; END IF;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims','{"role":"anon"}',true);
SET LOCAL ROLE anon;
DO $$
DECLARE denied boolean:=false;
BEGIN
 BEGIN PERFORM public.pc360_check_membership_estimate(current_setting('pc360.audit_org_a')::uuid); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Anonymous caller accessed membership estimate'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
SELECT 'PASS: verified account setup, duplicate setup, multi-appliance creation, optional details, deferred details, £79.99 and £95.83 calculations, invalid input, portfolio mismatch, manager/viewer/anonymous isolation; all fixtures rolled back' AS validation;
