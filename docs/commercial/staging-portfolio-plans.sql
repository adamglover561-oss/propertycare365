-- Staging-only consolidated draft plans and simulated allowance usage.
BEGIN;
CREATE FUNCTION public.pc360_draft_manage_orgs(p_orgs uuid[]) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO '' AS $$
 SELECT auth.uid() IS NOT NULL AND coalesce(cardinality(p_orgs) BETWEEN 1 AND 100,false)
 AND NOT EXISTS (SELECT 1 FROM unnest(p_orgs) AS x(id) WHERE x.id IS NULL OR NOT EXISTS
 (SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=x.id AND m.user_id=auth.uid() AND m.role='manager'))
$$;
REVOKE ALL ON FUNCTION public.pc360_draft_manage_orgs(uuid[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pc360_draft_manage_orgs(uuid[]) TO authenticated;
CREATE TABLE public.pc360_portfolio_draft_plans(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
 created_at timestamptz NOT NULL DEFAULT now(),
 org_ids uuid[] NOT NULL,
 property_assets jsonb NOT NULL CHECK(octet_length(property_assets::text)<=60000),
 annual_callouts integer NOT NULL CHECK(annual_callouts BETWEEN 0 AND 20),
 first_service_target date NOT NULL,
 grouped_requested boolean NOT NULL DEFAULT false,
 review_requested boolean NOT NULL DEFAULT true,
 pricing jsonb NOT NULL,
 service_schedule jsonb NOT NULL
);
ALTER TABLE public.pc360_portfolio_draft_plans ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pc360_portfolio_draft_plans FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.pc360_portfolio_draft_plans TO authenticated;
GRANT INSERT(org_ids,property_assets,annual_callouts,first_service_target,grouped_requested,review_requested) ON public.pc360_portfolio_draft_plans TO authenticated;
CREATE POLICY portfolio_draft_read ON public.pc360_portfolio_draft_plans FOR SELECT TO authenticated USING(created_by=(SELECT auth.uid()) AND public.pc360_draft_manage_orgs(org_ids));
CREATE POLICY portfolio_draft_insert ON public.pc360_portfolio_draft_plans FOR INSERT TO authenticated WITH CHECK(created_by=(SELECT auth.uid()) AND public.pc360_draft_manage_orgs(org_ids));
CREATE INDEX portfolio_draft_actor_created_idx ON public.pc360_portfolio_draft_plans(created_by,created_at DESC);
CREATE FUNCTION public.pc360_portfolio_draft_validate() RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE r jsonb; pid uuid; seen uuid[]:='{}'; actual_count integer; k text; n integer; schedule jsonb:='[]'::jsonb;
BEGIN
 IF NOT public.pc360_draft_manage_orgs(NEW.org_ids) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
 IF cardinality(NEW.org_ids)<>(SELECT count(DISTINCT x) FROM unnest(NEW.org_ids) x) THEN RAISE EXCEPTION 'Duplicate business' USING ERRCODE='22023'; END IF;
 IF NEW.first_service_target IS NULL OR NEW.first_service_target < (now() AT TIME ZONE 'Europe/London')::date OR NEW.first_service_target > ((now() AT TIME ZONE 'Europe/London')::date+365) THEN RAISE EXCEPTION 'Choose a planning date within the next year' USING ERRCODE='22023'; END IF;
 NEW.pricing:=public.pc360_membership_draft_price(NEW.property_assets,NEW.annual_callouts,NEW.review_requested,NEW.grouped_requested);
 SELECT count(*) INTO actual_count FROM public.pc360_business_properties WHERE org_id=ANY(NEW.org_ids);
 IF actual_count<>jsonb_array_length(NEW.property_assets) OR EXISTS(SELECT 1 FROM unnest(NEW.org_ids) x WHERE NOT EXISTS(SELECT 1 FROM public.pc360_business_properties p WHERE p.org_id=x)) THEN RAISE EXCEPTION 'Include all properties in each selected nonempty business' USING ERRCODE='22023'; END IF;
 FOR r IN SELECT value FROM jsonb_array_elements(NEW.property_assets) LOOP
  IF (SELECT count(*) FROM jsonb_object_keys(r))<>5 OR jsonb_typeof(r->'property_id') IS DISTINCT FROM 'string' OR NOT coalesce(r->>'property_id' ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',false) THEN RAISE EXCEPTION 'Invalid property' USING ERRCODE='22023'; END IF;
  pid:=(r->>'property_id')::uuid;
  IF pid=ANY(seen) OR NOT EXISTS(SELECT 1 FROM public.pc360_business_properties p WHERE p.id=pid AND p.org_id=ANY(NEW.org_ids)) THEN RAISE EXCEPTION 'Duplicate or unavailable property' USING ERRCODE='22023'; END IF;
  seen:=array_append(seen,pid);
  FOREACH k IN ARRAY ARRAY['gas','lpg','oil','cylinder'] LOOP
   n:=(r->>k)::integer;
   IF n>0 THEN schedule:=schedule||jsonb_build_array(jsonb_build_object('property_id',pid,'asset_type',k,'quantity',n,'first_target',NEW.first_service_target,'next_target',(NEW.first_service_target+interval '1 year')::date,'status','proposed_not_booked')); END IF;
  END LOOP;
 END LOOP;
 NEW.service_schedule:=schedule;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.pc360_portfolio_draft_validate() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER portfolio_draft_validate BEFORE INSERT ON public.pc360_portfolio_draft_plans FOR EACH ROW EXECUTE FUNCTION public.pc360_portfolio_draft_validate();
CREATE TABLE public.pc360_portfolio_test_callouts(
 plan_id uuid NOT NULL REFERENCES public.pc360_portfolio_draft_plans(id) ON DELETE CASCADE,
 slot integer NOT NULL CHECK(slot BETWEEN 1 AND 20),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(plan_id,slot)
);
ALTER TABLE public.pc360_portfolio_test_callouts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pc360_portfolio_test_callouts FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.pc360_portfolio_test_callouts TO authenticated;
GRANT INSERT(plan_id,slot) ON public.pc360_portfolio_test_callouts TO authenticated;
CREATE POLICY test_callout_read ON public.pc360_portfolio_test_callouts FOR SELECT TO authenticated USING(EXISTS(SELECT 1 FROM public.pc360_portfolio_draft_plans p WHERE p.id=plan_id AND p.created_by=(SELECT auth.uid()) AND public.pc360_draft_manage_orgs(p.org_ids)));
CREATE POLICY test_callout_insert ON public.pc360_portfolio_test_callouts FOR INSERT TO authenticated WITH CHECK(EXISTS(SELECT 1 FROM public.pc360_portfolio_draft_plans p WHERE p.id=plan_id AND p.created_by=(SELECT auth.uid()) AND public.pc360_draft_manage_orgs(p.org_ids) AND slot<=p.annual_callouts));
COMMIT;