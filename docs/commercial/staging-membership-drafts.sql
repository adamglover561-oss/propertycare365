-- Staging only. Additive; no checkout, billing, entitlement or service activation.
BEGIN;
CREATE FUNCTION public.pc360_membership_draft_price(p_rows jsonb,p_calls integer,p_review boolean,p_grouped boolean)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path TO '' AS $$
DECLARE r jsonb; k text; n integer; units integer:=0; service integer:=0; platform integer; discount integer; rate integer; annual integer; pct integer; calls integer; total_rows integer;
BEGIN
 IF p_rows IS NULL OR jsonb_typeof(p_rows)<>'array' OR p_calls IS NULL OR p_calls NOT BETWEEN 0 AND 20 OR p_review IS NULL OR p_grouped IS NULL THEN RAISE EXCEPTION 'Invalid quote inputs' USING ERRCODE='22023'; END IF;
 total_rows:=jsonb_array_length(p_rows);
 IF total_rows NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Portfolio must have 1 to 100 properties' USING ERRCODE='22023'; END IF;
 FOR r IN SELECT value FROM jsonb_array_elements(p_rows) LOOP
  IF jsonb_typeof(r)<>'object' THEN RAISE EXCEPTION 'Invalid appliance row' USING ERRCODE='22023'; END IF;
  FOREACH k IN ARRAY ARRAY['gas','lpg','oil','cylinder'] LOOP
   IF jsonb_typeof(r->k) IS DISTINCT FROM 'number' OR NOT coalesce(r->>k ~ '^(0|[1-9]|1[0-9]|20)$',false) THEN RAISE EXCEPTION 'Invalid appliance quantity' USING ERRCODE='22023'; END IF;
   n:=(r->>k)::integer; rate:=CASE k WHEN 'oil' THEN 13000 WHEN 'cylinder' THEN 9000 ELSE 8500 END;
   units:=units+n; service:=service+n*rate;
  END LOOP;
 END LOOP;
 platform:=2900+greatest(0,least(total_rows,50)-25)*80+greatest(0,total_rows-50)*60;
 pct:=CASE WHEN p_grouped AND NOT p_review AND units>=25 THEN 10 WHEN p_grouped AND NOT p_review AND units>=10 THEN 5 ELSE 0 END;
 discount:=service*pct/100; calls:=p_calls*7500; annual:=platform*12+service+calls;
 RETURN jsonb_build_object('version','v3.1-staging','properties',total_rows,'assets',units,'platform',platform,'service',service,'calls',calls,'conditional_discount',discount,'discount_percent',pct,'annual',annual,'monthly',(annual+11)/12,'indicative_discounted_monthly',(annual-discount+11)/12,'manual_review',true,'billing_enabled',false);
END $$;
REVOKE ALL ON FUNCTION public.pc360_membership_draft_price(jsonb,integer,boolean,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pc360_membership_draft_price(jsonb,integer,boolean,boolean) TO authenticated;
CREATE TABLE public.pc360_membership_draft_quotes(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 org_id uuid NOT NULL REFERENCES public.pc360_business_orgs(id) ON DELETE CASCADE,
 created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
 created_at timestamptz NOT NULL DEFAULT now(),
 property_assets jsonb NOT NULL,
 annual_callouts integer NOT NULL CHECK(annual_callouts BETWEEN 0 AND 20),
 review_requested boolean NOT NULL DEFAULT true,
 grouped_requested boolean NOT NULL DEFAULT false,
 pricing jsonb NOT NULL,
 CHECK(octet_length(property_assets::text)<=60000)
);
ALTER TABLE public.pc360_membership_draft_quotes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pc360_membership_draft_quotes FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.pc360_membership_draft_quotes TO authenticated;
GRANT INSERT(org_id,property_assets,annual_callouts,review_requested,grouped_requested) ON public.pc360_membership_draft_quotes TO authenticated;
CREATE POLICY draft_manager_read ON public.pc360_membership_draft_quotes FOR SELECT TO authenticated USING (EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_membership_draft_quotes.org_id AND m.user_id=(SELECT auth.uid()) AND m.role='manager'));
CREATE POLICY draft_manager_insert ON public.pc360_membership_draft_quotes FOR INSERT TO authenticated WITH CHECK (created_by=(SELECT auth.uid()) AND EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_membership_draft_quotes.org_id AND m.user_id=(SELECT auth.uid()) AND m.role='manager'));
CREATE INDEX pc360_draft_quotes_org_created_idx ON public.pc360_membership_draft_quotes(org_id,created_at DESC);
CREATE FUNCTION public.pc360_membership_draft_validate() RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE r jsonb; pid uuid; seen uuid[]:='{}'; actual_count integer;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=NEW.org_id AND m.user_id=auth.uid() AND m.role='manager') THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
 NEW.pricing:=public.pc360_membership_draft_price(NEW.property_assets,NEW.annual_callouts,NEW.review_requested,NEW.grouped_requested);
 SELECT count(*) INTO actual_count FROM public.pc360_business_properties WHERE org_id=NEW.org_id;
 IF actual_count<>jsonb_array_length(NEW.property_assets) THEN RAISE EXCEPTION 'Include all current properties in this business' USING ERRCODE='22023'; END IF;
 FOR r IN SELECT value FROM jsonb_array_elements(NEW.property_assets) LOOP
  IF (SELECT count(*) FROM jsonb_object_keys(r))<>5 OR jsonb_typeof(r->'property_id') IS DISTINCT FROM 'string' OR NOT coalesce(r->>'property_id' ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',false) THEN RAISE EXCEPTION 'Invalid property reference' USING ERRCODE='22023'; END IF;
  pid:=(r->>'property_id')::uuid;
  IF pid=ANY(seen) OR NOT EXISTS(SELECT 1 FROM public.pc360_business_properties p WHERE p.id=pid AND p.org_id=NEW.org_id) THEN RAISE EXCEPTION 'Duplicate or unavailable property' USING ERRCODE='22023'; END IF;
  seen:=array_append(seen,pid);
 END LOOP;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.pc360_membership_draft_validate() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER pc360_membership_draft_validate BEFORE INSERT ON public.pc360_membership_draft_quotes FOR EACH ROW EXECUTE FUNCTION public.pc360_membership_draft_validate();
COMMIT;