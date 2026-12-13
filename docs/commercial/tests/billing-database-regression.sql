-- Run through authenticated management tooling. Every fixture is rolled back.
-- No jobs, invitations, external network calls, emails or payment calls are made.
BEGIN;
DO $$
DECLARE a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); viewer uuid:=gen_random_uuid(); f text;
BEGIN
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at,created_at,updated_at)
 VALUES(a,'authenticated','authenticated','pc360-billing-audit-'||a||'@example.invalid',now(),now(),now()),
       (b,'authenticated','authenticated','pc360-billing-audit-'||b||'@example.invalid',now(),now(),now()),
       (viewer,'authenticated','authenticated','pc360-billing-audit-'||viewer||'@example.invalid',now(),now(),now());
 PERFORM set_config('pc360.billing_audit_user_a',a::text,true);
 PERFORM set_config('pc360.billing_audit_user_b',b::text,true);
 PERFORM set_config('pc360.billing_audit_viewer',viewer::text,true);
 PERFORM set_config('pc360.billing_audit_request_one',gen_random_uuid()::text,true);
 PERFORM set_config('pc360.billing_audit_request_two',gen_random_uuid()::text,true);
 PERFORM set_config('pc360.billing_audit_request_three',gen_random_uuid()::text,true);
 PERFORM set_config('pc360.billing_audit_portal_request',gen_random_uuid()::text,true);
 PERFORM set_config('pc360.billing_audit_event_prefix','evt_regression_'||replace(a::text,'-',''),true);
 FOREACH f IN ARRAY ARRAY['public.pc360_billing_claim_checkout(jsonb)','public.pc360_billing_attach_session(uuid,jsonb)','public.pc360_billing_apply_event(jsonb)','public.pc360_billing_expire_attempt(uuid,text)','public.pc360_billing_claim_portal(uuid,uuid,uuid,jsonb)'] LOOP
   IF has_function_privilege('anon',f,'EXECUTE') OR has_function_privilege('authenticated',f,'EXECUTE') OR NOT has_function_privilege('service_role',f,'EXECUTE') THEN RAISE EXCEPTION 'Unsafe function grant: %',f; END IF;
 END LOOP;
 IF (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relname IN ('pc360_business_billing_accounts','pc360_business_checkout_attempts','pc360_business_billing_events','pc360_business_billing_portal_operations') AND c.relrowsecurity)<>4 THEN RAISE EXCEPTION 'Billing RLS missing'; END IF;
 -- Static concurrency guard: snapshot locks must conflict with FK key-share inserts.
 SELECT pg_get_functiondef('public.pc360_billing_claim_checkout(jsonb)'::regprocedure) INTO f;
 IF position('pc360_business_properties where org_id=org order by id for update' IN f)=0 OR position('pc360_business_appliances where org_id=org order by id for update' IN f)=0 THEN RAISE EXCEPTION 'Portfolio snapshot row locks missing'; END IF;
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
END $$;
SET LOCAL ROLE authenticated;
DO $$
DECLARE org uuid; p uuid;
BEGIN
 org:=public.pc360_ss_create_owner('PC360 billing rollback audit A');
 p:=public.pc360_add_property_with_appliances(org,'Billing audit six boilers','commercial','gas','PL25',6,0,0,0);
 PERFORM public.pc360_save_estimate_draft(org,'{"v":1,"plan":"custom","rows":[[6,0,0,0]],"calls":5,"service":true,"grouped":false,"review":false}'::jsonb);
 PERFORM set_config('pc360.billing_audit_org_a',org::text,true);
 PERFORM set_config('pc360.billing_audit_property_a',p::text,true);
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('pc360.billing_audit_user_b'),'role','authenticated')::text,true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE org uuid;
BEGIN
 org:=public.pc360_ss_create_owner('PC360 billing rollback audit B');
 PERFORM public.pc360_add_property_with_appliances(org,'Billing audit comparison','commercial','gas','PL25',6,0,0,0);
 PERFORM public.pc360_save_estimate_draft(org,'{"v":1,"plan":"custom","rows":[[6,0,0,0]],"calls":5,"service":true,"grouped":false,"review":false}'::jsonb);
 PERFORM set_config('pc360.billing_audit_org_b',org::text,true);
END $$;
RESET ROLE;
INSERT INTO public.pc360_business_members(org_id,user_id,role) VALUES(current_setting('pc360.billing_audit_org_a')::uuid,current_setting('pc360.billing_audit_viewer')::uuid,'viewer');

SET LOCAL ROLE service_role;
DO $$
DECLARE org uuid:=current_setting('pc360.billing_audit_org_a')::uuid; uid uuid:=current_setting('pc360.billing_audit_user_a')::uuid;
  rid uuid:=current_setting('pc360.billing_audit_request_one')::uuid; d public.pc360_business_estimate_drafts%rowtype;
  payload jsonb; created jsonb; replay jsonb; denied boolean:=false;
BEGIN
 SELECT * INTO d FROM public.pc360_business_estimate_drafts WHERE org_id=org;
 payload:=jsonb_build_object('id',rid,'org_id',org,'user_id',uid,'account_id','acct_regression','livemode',false,'product_id','pc360_regression','monthly_pence',7999,'selections',d.selections,'draft_updated_at',d.updated_at,'terms_version','rollback-fixture','terms_url','https://propertycare360-commercial-website.onrender.com/terms.html','params',jsonb_build_object('fixture','immutable','amount',7999));
 PERFORM set_config('pc360.billing_audit_payload',payload::text,true);
 created:=public.pc360_billing_claim_checkout(payload);
 IF (created->>'monthly_pence')::integer<>7999 OR (created->>'vat_pence')::integer<>0 THEN RAISE EXCEPTION 'Server claim price or VAT incorrect'; END IF;
 IF jsonb_array_length(created->'portfolio_snapshot')<>1 OR jsonb_array_length(created->'portfolio_snapshot'->0->'appliance_ids')<>6 THEN RAISE EXCEPTION 'Purchased property/appliance snapshot incorrect'; END IF;
 IF EXISTS(SELECT 1 FROM public.pc360_business_appliances WHERE org_id=org AND (make IS NOT NULL OR model IS NOT NULL OR serial_number IS NOT NULL)) THEN RAISE EXCEPTION 'Identifiers unexpectedly needed for billing'; END IF;
 replay:=public.pc360_billing_claim_checkout(payload||jsonb_build_object('params',jsonb_build_object('fixture','changed'),'monthly_pence',1));
 IF replay->'params' IS DISTINCT FROM created->'params' OR replay->>'monthly_pence'<>'7999' OR (SELECT count(*) FROM public.pc360_business_checkout_attempts WHERE org_id=org)<>1 THEN RAISE EXCEPTION 'Completed claim did not replay immutable operation'; END IF;
 BEGIN PERFORM public.pc360_billing_claim_checkout(payload||jsonb_build_object('id',gen_random_uuid())); EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'Checkout already in progress' THEN RAISE; END IF; denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Second request created concurrent org checkout'; END IF;
 denied:=false;
 BEGIN PERFORM public.pc360_billing_claim_checkout(payload||jsonb_build_object('org_id',current_setting('pc360.billing_audit_org_b'),'user_id',current_setting('pc360.billing_audit_user_b'))); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Request UUID replayed for another business'; END IF;
 denied:=false;
 BEGIN PERFORM public.pc360_billing_claim_checkout(payload||jsonb_build_object('id',gen_random_uuid(),'user_id',current_setting('pc360.billing_audit_viewer'))); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Service claim did not recheck manager membership'; END IF;
END $$;

DO $$
DECLARE org uuid:=current_setting('pc360.billing_audit_org_b')::uuid; uid uuid:=current_setting('pc360.billing_audit_user_b')::uuid;
  d public.pc360_business_estimate_drafts%rowtype; payload jsonb; denied boolean:=false;
BEGIN
 SELECT * INTO d FROM public.pc360_business_estimate_drafts WHERE org_id=org;
 payload:=current_setting('pc360.billing_audit_payload')::jsonb||jsonb_build_object('id',gen_random_uuid(),'org_id',org,'user_id',uid,'selections',d.selections,'draft_updated_at',d.updated_at,'monthly_pence',1);
 BEGIN PERFORM public.pc360_billing_claim_checkout(payload); EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'Amount changed' THEN RAISE; END IF; denied:=true; END;
 IF NOT denied OR EXISTS(SELECT 1 FROM public.pc360_business_billing_accounts WHERE org_id=org) THEN RAISE EXCEPTION 'Incorrect price claim was not atomically rejected'; END IF;
 -- A directly written malformed draft must still fail the service-only claim.
 UPDATE public.pc360_business_estimate_drafts SET selections=jsonb_set(selections,'{rows}','[[21,0,0,0]]'::jsonb) WHERE org_id=org;
 SELECT * INTO d FROM public.pc360_business_estimate_drafts WHERE org_id=org;
 payload:=payload||jsonb_build_object('selections',d.selections,'draft_updated_at',d.updated_at,'monthly_pence',7999);
 denied:=false;
 BEGIN PERFORM public.pc360_billing_claim_checkout(payload); EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'Invalid quantity' THEN RAISE; END IF; denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Invalid saved appliance counts accepted'; END IF;
 UPDATE public.pc360_business_estimate_drafts SET selections=jsonb_set(selections,'{rows}','[[7,0,0,0]]'::jsonb) WHERE org_id=org;
 SELECT * INTO d FROM public.pc360_business_estimate_drafts WHERE org_id=org;
 payload:=payload||jsonb_build_object('selections',d.selections,'draft_updated_at',d.updated_at,'monthly_pence',8666);
 denied:=false;
 BEGIN PERFORM public.pc360_billing_claim_checkout(payload); EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'Property quantities changed' THEN RAISE; END IF; denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Actual portfolio mismatch accepted'; END IF;
 UPDATE public.pc360_business_estimate_drafts SET selections=jsonb_set(selections,'{rows}','[[6,0,0,0]]'::jsonb) WHERE org_id=org;
END $$;

DO $$
DECLARE org uuid:=current_setting('pc360.billing_audit_org_a')::uuid; rid uuid:=current_setting('pc360.billing_audit_request_one')::uuid;
  next_rid uuid:=current_setting('pc360.billing_audit_request_two')::uuid; p jsonb:=current_setting('pc360.billing_audit_payload')::jsonb;
  prefix text:=current_setting('pc360.billing_audit_event_prefix'); d public.pc360_business_estimate_drafts%rowtype; created jsonb;
BEGIN
 PERFORM public.pc360_billing_attach_session(rid,jsonb_build_object('id','cs_regression_'||rid,'status','open','customer',null,'subscription',null));
 IF NOT public.pc360_billing_expire_attempt(rid,prefix||'_expired') THEN RAISE EXCEPTION 'Verified expired attempt did not expire'; END IF;
 SELECT * INTO d FROM public.pc360_business_estimate_drafts WHERE org_id=org;
 created:=public.pc360_billing_claim_checkout(p||jsonb_build_object('id',next_rid,'draft_updated_at',d.updated_at));
 IF created->>'id'<>next_rid::text OR (SELECT active_attempt_id FROM public.pc360_business_billing_accounts WHERE org_id=org)<>next_rid THEN RAISE EXCEPTION 'Expired checkout blocked fresh attempt'; END IF;
END $$;

DO $$
DECLARE org uuid:=current_setting('pc360.billing_audit_org_a')::uuid; rid uuid:=current_setting('pc360.billing_audit_request_two')::uuid;
 old_rid uuid:=current_setting('pc360.billing_audit_request_one')::uuid; prefix text:=current_setting('pc360.billing_audit_event_prefix');
 version_before bigint; v bigint; state jsonb; event jsonb; outcome text; sub text:='sub_regression_'||rid; customer text:='cus_regression_'||org;
BEGIN
 SELECT version INTO version_before FROM public.pc360_business_billing_accounts WHERE org_id=org;
 state:=jsonb_build_object('stripe_subscription_id',sub,'stripe_customer_id',customer,'subscription_status','active','membership_active',true,'paid_until',now()+interval '1 month','cancel_at_period_end',false,'latest_invoice_id','in_regression_'||rid,'invoice_status','paid');
 event:=jsonb_build_object('event_id',prefix||'_paid','event_type','invoice.paid','attempt_id',rid,'org_id',org,'expected_version',version_before,'state',state);
 -- Webhook can apply before checkout session ID is saved by the API response.
 outcome:=public.pc360_billing_apply_event(event);
 IF outcome<>'applied' OR NOT (SELECT membership_active FROM public.pc360_business_billing_accounts WHERE org_id=org) OR (SELECT stripe_session_id FROM public.pc360_business_checkout_attempts WHERE id=rid) IS NOT NULL THEN RAISE EXCEPTION 'Webhook-before-session-save failed'; END IF;
 PERFORM public.pc360_billing_attach_session(rid,jsonb_build_object('id','cs_regression_'||rid,'status','open','customer',customer,'subscription',sub));
 IF (SELECT status FROM public.pc360_business_checkout_attempts WHERE id=rid)<>'complete' OR NOT (SELECT membership_active FROM public.pc360_business_billing_accounts WHERE org_id=org) THEN RAISE EXCEPTION 'Late API response downgraded completed payment'; END IF;
 SELECT version INTO v FROM public.pc360_business_billing_accounts WHERE org_id=org;
 IF public.pc360_billing_apply_event(event)<>'duplicate' OR (SELECT version FROM public.pc360_business_billing_accounts WHERE org_id=org)<>v THEN RAISE EXCEPTION 'Duplicate event changed billing state'; END IF;
 outcome:=public.pc360_billing_apply_event(event||jsonb_build_object('event_id',prefix||'_conflict','expected_version',v-1));
 IF outcome<>'conflict' OR EXISTS(SELECT 1 FROM public.pc360_business_billing_events WHERE event_id=prefix||'_conflict') THEN RAISE EXCEPTION 'CAS conflict incorrectly processed'; END IF;
 -- An event for an older attempt is receipted without overwriting the current subscription.
 outcome:=public.pc360_billing_apply_event(event||jsonb_build_object('event_id',prefix||'_old','attempt_id',old_rid,'expected_version',v,'state',state||jsonb_build_object('stripe_subscription_id','sub_regression_old_'||old_rid)));
 IF outcome<>'applied' OR (SELECT stripe_subscription_id FROM public.pc360_business_billing_accounts WHERE org_id=org)<>sub OR (SELECT version FROM public.pc360_business_billing_accounts WHERE org_id=org)<>v THEN RAISE EXCEPTION 'Older attempt overwrote current membership'; END IF;
 IF public.pc360_billing_expire_attempt(rid,prefix||'_late_expire') THEN RAISE EXCEPTION 'Completed attempt was incorrectly expired'; END IF;
 PERFORM set_config('pc360.billing_audit_active_state',state::text,true);
 PERFORM set_config('pc360.billing_audit_active_event',event::text,true);
END $$;

DO $$
DECLARE org uuid:=current_setting('pc360.billing_audit_org_a')::uuid; rid uuid:=current_setting('pc360.billing_audit_request_two')::uuid;
 next_rid uuid:=current_setting('pc360.billing_audit_request_three')::uuid; prefix text:=current_setting('pc360.billing_audit_event_prefix');
 state jsonb:=current_setting('pc360.billing_audit_active_state')::jsonb; event jsonb:=current_setting('pc360.billing_audit_active_event')::jsonb;
 p jsonb:=current_setting('pc360.billing_audit_payload')::jsonb; v bigint; outcome text; created jsonb; portal jsonb; denied boolean:=false;
BEGIN
 SELECT version INTO v FROM public.pc360_business_billing_accounts WHERE org_id=org;
 outcome:=public.pc360_billing_apply_event(event||jsonb_build_object('event_id',prefix||'_cancelled','event_type','customer.subscription.deleted','expected_version',v,'state',state||jsonb_build_object('subscription_status','canceled','membership_active',false,'paid_until',null)));
 IF outcome<>'applied' OR (SELECT membership_active FROM public.pc360_business_billing_accounts WHERE org_id=org) THEN RAISE EXCEPTION 'Confirmed cancellation not applied'; END IF;
 created:=public.pc360_billing_claim_checkout(p||jsonb_build_object('id',next_rid));
 SELECT version INTO v FROM public.pc360_business_billing_accounts WHERE org_id=org;
 outcome:=public.pc360_billing_apply_event(event||jsonb_build_object('event_id',prefix||'_older_paid','expected_version',v));
 IF outcome<>'applied' OR (SELECT active_attempt_id FROM public.pc360_business_billing_accounts WHERE org_id=org)<>next_rid OR (SELECT membership_active FROM public.pc360_business_billing_accounts WHERE org_id=org) THEN RAISE EXCEPTION 'Old subscription event reactivated over newer attempt'; END IF;
 portal:=public.pc360_billing_claim_portal(org,current_setting('pc360.billing_audit_user_a')::uuid,current_setting('pc360.billing_audit_portal_request')::uuid,jsonb_build_object('customer',state->>'stripe_customer_id','configuration','bpc_regression','return_url','https://propertycare360-commercial.onrender.com/?customer=1'));
 IF portal->'params'->>'customer'<>state->>'stripe_customer_id' THEN RAISE EXCEPTION 'Portal customer mismatch'; END IF;
 BEGIN PERFORM public.pc360_billing_claim_portal(org,current_setting('pc360.billing_audit_user_a')::uuid,gen_random_uuid(),'{"customer":"cus_wrong"}'::jsonb); EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'Customer unavailable' THEN RAISE; END IF; denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Portal accepted arbitrary customer'; END IF;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('pc360.billing_audit_user_a'),'role','authenticated')::text,true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE denied boolean:=false; org uuid:=current_setting('pc360.billing_audit_org_a')::uuid; n integer;
BEGIN
 SELECT count(org_id) INTO n FROM public.pc360_business_billing_accounts WHERE org_id=org;
 IF n<>1 THEN RAISE EXCEPTION 'Manager cannot read own permitted billing columns'; END IF;
 PERFORM org_id,subscription_status,membership_active,paid_until,cancel_at_period_end,updated_at FROM public.pc360_business_billing_accounts WHERE org_id=org;
 BEGIN PERFORM stripe_customer_id FROM public.pc360_business_billing_accounts WHERE org_id=org; EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Manager directly read server-only billing columns'; END IF;
 denied:=false;
 BEGIN PERFORM public.pc360_billing_claim_checkout('{}'::jsonb); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Authenticated caller invoked service RPC'; END IF;
 denied:=false;
 BEGIN PERFORM 1 FROM public.pc360_business_checkout_attempts; EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Authenticated caller read immutable payment params'; END IF;
 denied:=false;
 BEGIN UPDATE public.pc360_business_billing_accounts SET membership_active=true WHERE org_id=org; EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Authenticated caller changed paid status'; END IF;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('pc360.billing_audit_user_b'),'role','authenticated')::text,true);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
 IF EXISTS(SELECT org_id FROM public.pc360_business_billing_accounts WHERE org_id=current_setting('pc360.billing_audit_org_a')::uuid) THEN RAISE EXCEPTION 'Another business billing visible'; END IF;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('pc360.billing_audit_viewer'),'role','authenticated')::text,true);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
 IF EXISTS(SELECT org_id FROM public.pc360_business_billing_accounts WHERE org_id=current_setting('pc360.billing_audit_org_a')::uuid) THEN RAISE EXCEPTION 'Viewer read manager-only billing state'; END IF;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims','{"role":"anon"}',true);
SET LOCAL ROLE anon;
DO $$
DECLARE denied boolean:=false;
BEGIN
 BEGIN PERFORM org_id FROM public.pc360_business_billing_accounts; EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Anonymous billing read allowed'; END IF;
 denied:=false;
 BEGIN PERFORM public.pc360_billing_claim_checkout('{}'::jsonb); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Anonymous service RPC execution allowed'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
SELECT 'PASS: billing grants/RLS, manager/viewer/foreign/anonymous isolation, £79.99/no VAT, immutable claim replay, duplicate claim/foreign request denial, invalid price/counts/portfolio rejection, expiry and fresh attempt, verified event before session save, event deduplication/CAS, stale attempt isolation, cancellation, portal customer binding and static FK snapshot locks; all fixtures rolled back' AS validation;
