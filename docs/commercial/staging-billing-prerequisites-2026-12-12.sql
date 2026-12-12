-- REVIEW CANDIDATE ONLY: schema prerequisites for isolated Stripe test-mode checkout.
-- Intended Supabase project: enswcgozxupywqxpvits (existing business testing).
-- Apply only with an explicitly targeted project_id; SQL cannot authenticate a project ref.
-- Never apply to production banoyvyvkbnpbkwktoyo or the domestic project.
-- No account, identity, portfolio, payment, seed, cron, trigger, or notification data is inserted.
-- This file is not registered or applied as a migration.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $pc360_staging_preconditions$
declare
  object_name text;
begin
  if not exists (
    select 1 from supabase_migrations.schema_migrations
    where version = '20261210213007' and name = 'commercial_portfolio_draft_plans'
  ) then
    raise exception 'Expected business-testing migration marker is absent; stop and inspect target';
  end if;
  if to_regnamespace('pc360_launch') is not null
     or to_regnamespace('pc360_prod_admin') is not null
     or exists (
       select 1 from supabase_migrations.schema_migrations
       where version in ('20261211211605','20261211214039','20261211215404','20261211220428','20261211225410')
     ) then
    raise exception 'Production or previously prepared schema detected; this staging-only candidate must not run';
  end if;
  foreach object_name in array array[
    'pc360_business_orgs','pc360_business_members',
    'pc360_business_properties','pc360_business_operators'
  ] loop
    if to_regclass('public.' || object_name) is null then
      raise exception 'Required existing table % is missing', object_name;
    end if;
    if not (select relrowsecurity from pg_class where oid = to_regclass('public.' || object_name)) then
      raise exception 'Required existing RLS on % is missing', object_name;
    end if;
  end loop;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.pc360_business_properties'::regclass
      and contype = 'u' and pg_get_constraintdef(oid) = 'UNIQUE (org_id, id)'
  ) then
    raise exception 'Existing composite property uniqueness is missing; do not alter the base schema here';
  end if;
  if to_regprocedure('public.pc360_ss_create_owner(text)') is null
     or to_regprocedure('pc360_self_service.create_owner(text)') is null
     or to_regprocedure('pc360_self_service.verified_email()') is null then
    raise exception 'Expected staging verified-email onboarding is missing; preserve and inspect it separately';
  end if;
  foreach object_name in array array[
    'pc360_business_appliances','pc360_business_estimate_drafts',
    'pc360_business_billing_accounts','pc360_business_checkout_attempts',
    'pc360_business_billing_events','pc360_business_billing_portal_operations'
  ] loop
    if to_regclass('public.' || object_name) is not null then
      raise exception 'New target object % already exists; stop rather than overwrite or merge', object_name;
    end if;
  end loop;
  if exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in (
      'pc360_add_property_with_appliances','pc360_save_estimate_draft',
      'pc360_check_membership_estimate','pc360_billing_claim_checkout',
      'pc360_billing_attach_session','pc360_billing_apply_event',
      'pc360_billing_expire_attempt','pc360_billing_claim_portal'
    )
  ) then
    raise exception 'A target RPC already exists; stop rather than replace it';
  end if;
end
$pc360_staging_preconditions$;

-- BEGIN SOURCE 20261211214039_commercial_property_individual_appliance_register
CREATE TABLE public.pc360_business_appliances (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 org_id uuid NOT NULL,
 property_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN ('gas','lpg','oil','cylinder')),
 label text NOT NULL CHECK(length(btrim(label)) BETWEEN 1 AND 100),
 make text CHECK(length(make)<=120),
 model text CHECK(length(model)<=120),
 serial_number text CHECK(length(serial_number)<=120),
 reported_last_service date,
 reported_next_service date,
 created_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(org_id,property_id) REFERENCES public.pc360_business_properties(org_id,id) ON DELETE CASCADE
);
CREATE INDEX pc360_appliances_property_idx ON public.pc360_business_appliances(org_id,property_id);
ALTER TABLE public.pc360_business_appliances ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pc360_business_appliances FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT ON public.pc360_business_appliances TO authenticated;
GRANT UPDATE(label,make,model,serial_number,reported_last_service,reported_next_service) ON public.pc360_business_appliances TO authenticated;
CREATE POLICY pc360_appliances_read ON public.pc360_business_appliances FOR SELECT TO authenticated USING (
 EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_business_appliances.org_id AND m.user_id=(SELECT auth.uid()))
 OR EXISTS(SELECT 1 FROM public.pc360_business_operators o WHERE o.user_id=(SELECT auth.uid()))
);
CREATE POLICY pc360_appliances_insert ON public.pc360_business_appliances FOR INSERT TO authenticated WITH CHECK (
 EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_business_appliances.org_id AND m.user_id=(SELECT auth.uid()) AND m.role='manager')
);
CREATE POLICY pc360_appliances_update ON public.pc360_business_appliances FOR UPDATE TO authenticated USING (
 EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_business_appliances.org_id AND m.user_id=(SELECT auth.uid()) AND m.role='manager')
) WITH CHECK (
 EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_business_appliances.org_id AND m.user_id=(SELECT auth.uid()) AND m.role='manager')
);
CREATE FUNCTION public.pc360_add_property_with_appliances(p_org uuid,p_name text,p_type text,p_fuel text,p_postcode text,p_gas integer,p_lpg integer,p_oil integer,p_cylinder integer)
RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path TO ''
AS $fn$
DECLARE new_property uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=p_org AND m.user_id=auth.uid() AND m.role='manager') THEN RAISE EXCEPTION 'Manager access required' USING errcode='42501'; END IF;
 IF p_gas IS NULL OR p_lpg IS NULL OR p_oil IS NULL OR p_cylinder IS NULL OR p_gas NOT BETWEEN 0 AND 20 OR p_lpg NOT BETWEEN 0 AND 20 OR p_oil NOT BETWEEN 0 AND 20 OR p_cylinder NOT BETWEEN 0 AND 20 THEN RAISE EXCEPTION 'Each quantity must be 0 to 20' USING errcode='22023'; END IF;
 INSERT INTO public.pc360_business_properties(org_id,name,property_type,fuel,postcode) VALUES(p_org,btrim(p_name),p_type,p_fuel,nullif(upper(btrim(p_postcode)),'')) RETURNING id INTO new_property;
 INSERT INTO public.pc360_business_appliances(org_id,property_id,kind,label)
 SELECT p_org,new_property,v.kind,v.label||' '||n
 FROM (VALUES ('gas','Gas boiler',p_gas),('lpg','LPG boiler',p_lpg),('oil','Oil boiler',p_oil),('cylinder','Unvented cylinder',p_cylinder)) v(kind,label,qty)
 CROSS JOIN LATERAL generate_series(1,v.qty) n;
 RETURN new_property;
END $fn$;
REVOKE ALL ON FUNCTION public.pc360_add_property_with_appliances(uuid,text,text,text,text,integer,integer,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.pc360_add_property_with_appliances(uuid,text,text,text,text,integer,integer,integer,integer) TO authenticated;
-- END SOURCE 20261211214039

-- BEGIN SOURCE 20261211215404_commercial_saved_membership_estimate_drafts
CREATE TABLE public.pc360_business_estimate_drafts (
 org_id uuid PRIMARY KEY REFERENCES public.pc360_business_orgs(id) ON DELETE CASCADE,
 selections jsonb NOT NULL CHECK(jsonb_typeof(selections)='object' AND length(selections::text)<=4000),
 updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.pc360_business_estimate_drafts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pc360_business_estimate_drafts FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT ON public.pc360_business_estimate_drafts TO authenticated;
GRANT UPDATE(selections,updated_at) ON public.pc360_business_estimate_drafts TO authenticated;
CREATE POLICY pc360_estimate_draft_read ON public.pc360_business_estimate_drafts FOR SELECT TO authenticated USING (
 EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_business_estimate_drafts.org_id AND m.user_id=(SELECT auth.uid()) AND m.role='manager')
 OR EXISTS(SELECT 1 FROM public.pc360_business_operators o WHERE o.user_id=(SELECT auth.uid()))
);
CREATE POLICY pc360_estimate_draft_insert ON public.pc360_business_estimate_drafts FOR INSERT TO authenticated WITH CHECK (
 EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_business_estimate_drafts.org_id AND m.user_id=(SELECT auth.uid()) AND m.role='manager')
);
CREATE POLICY pc360_estimate_draft_update ON public.pc360_business_estimate_drafts FOR UPDATE TO authenticated USING (
 EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_business_estimate_drafts.org_id AND m.user_id=(SELECT auth.uid()) AND m.role='manager')
) WITH CHECK (
 EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=pc360_business_estimate_drafts.org_id AND m.user_id=(SELECT auth.uid()) AND m.role='manager')
);
CREATE FUNCTION public.pc360_save_estimate_draft(p_org uuid,p_selections jsonb)
RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path TO ''
AS $fn$
DECLARE r jsonb; n jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=p_org AND m.user_id=auth.uid() AND m.role='manager') THEN RAISE EXCEPTION 'Manager access required' USING errcode='42501'; END IF;
 IF jsonb_typeof(p_selections) IS DISTINCT FROM 'object' OR length(p_selections::text)>4000 OR (p_selections->>'v') IS DISTINCT FROM '1' OR coalesce(p_selections->>'plan','') NOT IN ('essential','professional','premium','custom') OR jsonb_typeof(p_selections->'rows') IS DISTINCT FROM 'array' OR jsonb_typeof(p_selections->'calls') IS DISTINCT FROM 'number' OR jsonb_typeof(p_selections->'service') IS DISTINCT FROM 'boolean' OR jsonb_typeof(p_selections->'grouped') IS DISTINCT FROM 'boolean' OR jsonb_typeof(p_selections->'review') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Invalid estimate' USING errcode='22023'; END IF;
 IF jsonb_array_length(p_selections->'rows') NOT BETWEEN 1 AND 100 OR (p_selections->>'calls') !~ '^([0-9]|1[0-9]|20)$' THEN RAISE EXCEPTION 'Invalid estimate counts' USING errcode='22023'; END IF;
 FOR r IN SELECT value FROM jsonb_array_elements(p_selections->'rows') LOOP
 IF jsonb_typeof(r) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Invalid property quantities' USING errcode='22023'; END IF;
 IF jsonb_array_length(r)<>4 THEN RAISE EXCEPTION 'Invalid property quantities' USING errcode='22023'; END IF;
 FOR n IN SELECT value FROM jsonb_array_elements(r) LOOP
 IF jsonb_typeof(n) IS DISTINCT FROM 'number' OR n::text !~ '^([0-9]|1[0-9]|20)$' THEN RAISE EXCEPTION 'Invalid appliance quantity' USING errcode='22023'; END IF;
 END LOOP;
 END LOOP;
 INSERT INTO public.pc360_business_estimate_drafts(org_id,selections) VALUES(p_org,p_selections)
 ON CONFLICT(org_id) DO UPDATE SET selections=excluded.selections,updated_at=now();
 RETURN true;
END $fn$;
REVOKE ALL ON FUNCTION public.pc360_save_estimate_draft(uuid,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.pc360_save_estimate_draft(uuid,jsonb) TO authenticated;
-- END SOURCE 20261211215404

-- BEGIN SOURCE 20261211220428_commercial_server_side_membership_price_preflight
CREATE FUNCTION public.pc360_check_membership_estimate(p_org uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path TO ''
AS $fn$
DECLARE s jsonb; r jsonb; n jsonb; selections jsonb; actual jsonb; props integer; calls integer; assets integer:=0; service_pence bigint:=0; platform bigint; discount integer:=0; std bigint; estimate bigint; include_service boolean; review_needed boolean; grouped boolean;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM public.pc360_business_members m WHERE m.org_id=p_org AND m.user_id=auth.uid() AND m.role='manager') THEN RAISE EXCEPTION 'Manager access required' USING errcode='42501'; END IF;
 SELECT d.selections INTO s FROM public.pc360_business_estimate_drafts d WHERE d.org_id=p_org;
 IF NOT FOUND THEN RETURN jsonb_build_object('status','no_saved_estimate'); END IF;
 IF jsonb_typeof(s) IS DISTINCT FROM 'object' OR (s->>'v') IS DISTINCT FROM '1' OR coalesce(s->>'plan','') NOT IN ('essential','professional','premium','custom') OR jsonb_typeof(s->'rows') IS DISTINCT FROM 'array' OR jsonb_typeof(s->'calls') IS DISTINCT FROM 'number' OR jsonb_typeof(s->'service') IS DISTINCT FROM 'boolean' OR jsonb_typeof(s->'grouped') IS DISTINCT FROM 'boolean' OR jsonb_typeof(s->'review') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Invalid saved estimate' USING errcode='22023'; END IF;
 props:=jsonb_array_length(s->'rows');
 IF props NOT BETWEEN 1 AND 100 OR (s->>'calls') !~ '^([0-9]|1[0-9]|20)$' THEN RAISE EXCEPTION 'Invalid estimate counts' USING errcode='22023'; END IF;
 calls:=(s->>'calls')::integer;include_service:=(s->>'service')::boolean;review_needed:=(s->>'review')::boolean;grouped:=(s->>'grouped')::boolean;
 FOR r IN SELECT value FROM jsonb_array_elements(s->'rows') LOOP
 IF jsonb_typeof(r) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Invalid property quantities' USING errcode='22023'; END IF;
 IF jsonb_array_length(r)<>4 THEN RAISE EXCEPTION 'Invalid property quantities' USING errcode='22023'; END IF;
 FOR n IN SELECT value FROM jsonb_array_elements(r) LOOP
 IF jsonb_typeof(n) IS DISTINCT FROM 'number' OR n::text !~ '^([0-9]|1[0-9]|20)$' THEN RAISE EXCEPTION 'Invalid appliance quantity' USING errcode='22023'; END IF;
 assets:=assets+n::text::integer;
 END LOOP;
 IF include_service THEN service_pence:=service_pence+(r->>0)::integer*8000+(r->>1)::integer*8000+(r->>2)::integer*11000+(r->>3)::integer*9000; END IF;
 END LOOP;
 platform:=2900+greatest(0,least(props,50)-25)*80+greatest(0,props-50)*60;
 IF include_service AND grouped AND NOT review_needed THEN discount:=CASE WHEN assets>=25 THEN 10 WHEN assets>=10 THEN 5 ELSE 0 END; END IF;
 std:=(platform*12+service_pence+calls*6000+11)/12;estimate:=(platform*12+service_pence-service_pence*discount/100+calls*6000+11)/12;
 SELECT coalesce(jsonb_agg(value ORDER BY value::text),'[]'::jsonb) INTO selections FROM jsonb_array_elements(s->'rows');
 SELECT coalesce(jsonb_agg(row_counts ORDER BY row_counts::text),'[]'::jsonb) INTO actual FROM (
 SELECT jsonb_build_array(count(a.id) FILTER (WHERE a.kind='gas'),count(a.id) FILTER (WHERE a.kind='lpg'),count(a.id) FILTER (WHERE a.kind='oil'),count(a.id) FILTER (WHERE a.kind='cylinder')) row_counts
 FROM public.pc360_business_properties pr LEFT JOIN public.pc360_business_appliances a ON a.org_id=pr.org_id AND a.property_id=pr.id WHERE pr.org_id=p_org GROUP BY pr.id
 ) x;
 RETURN jsonb_build_object('status','estimate_only','currency','GBP','properties',props,'appliances',assets,'shared_annual_calls',calls,'monthly_standard_pence',std,'monthly_estimate_pence',estimate,'conditional_discount_pct',discount,'portfolio_counts_match',selections=actual,'specialist_review_requested',review_needed,'payment_enabled',false);
END $fn$;
REVOKE ALL ON FUNCTION public.pc360_check_membership_estimate(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.pc360_check_membership_estimate(uuid) TO authenticated;
-- END SOURCE 20261211220428

-- BEGIN SOURCE 20261211225410_commercial_billing_checkout_and_verified_status
create table public.pc360_business_billing_accounts (
  org_id uuid primary key references public.pc360_business_orgs(id) on delete restrict,
  stripe_account_id text not null,
  livemode boolean not null,
  stripe_customer_id text,
  stripe_subscription_id text unique,
  active_attempt_id uuid,
  subscription_status text not null default 'none',
  membership_active boolean not null default false,
  paid_until timestamptz,
  cancel_at_period_end boolean not null default false,
  latest_invoice_id text,
  invoice_status text,
  version bigint not null default 0,
  updated_at timestamptz not null default now(),
  constraint pc360_billing_active_paid check (not membership_active or (subscription_status='active' and paid_until is not null))
);
create table public.pc360_business_checkout_attempts (
  id uuid primary key,
  org_id uuid not null references public.pc360_business_orgs(id) on delete restrict,
  user_id uuid not null,
  account_id text not null,
  livemode boolean not null,
  product_id text not null,
  monthly_pence integer not null check(monthly_pence>0),
  currency text not null default 'gbp' check(currency='gbp'),
  vat_pence integer not null default 0 check(vat_pence=0),
  selections jsonb not null,
  portfolio_snapshot jsonb not null,
  draft_updated_at timestamptz not null,
  terms_version text not null,
  terms_url text not null,
  terms_accepted_at timestamptz not null default now(),
  params jsonb not null,
  stripe_session_id text unique,
  stripe_subscription_id text unique,
  status text not null default 'pending' check(status in ('pending','open','complete','expired')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.pc360_business_billing_accounts add constraint pc360_billing_active_attempt_fk foreign key(active_attempt_id) references public.pc360_business_checkout_attempts(id) on delete restrict;
create index pc360_billing_active_attempt on public.pc360_business_billing_accounts(active_attempt_id);
create index pc360_checkout_attempts_org on public.pc360_business_checkout_attempts(org_id);
create table public.pc360_business_billing_events (
  event_id text primary key,
  event_type text not null,
  org_id uuid not null references public.pc360_business_orgs(id) on delete restrict,
  attempt_id uuid not null references public.pc360_business_checkout_attempts(id) on delete restrict,
  processed_at timestamptz not null default now()
);
create index pc360_billing_events_org on public.pc360_business_billing_events(org_id);
create index pc360_billing_events_attempt on public.pc360_business_billing_events(attempt_id);
create table public.pc360_business_billing_portal_operations (
  id uuid primary key,
  org_id uuid not null references public.pc360_business_orgs(id) on delete restrict,
  user_id uuid not null,
  params jsonb not null,
  result_url text,
  created_at timestamptz not null default now()
);
create index pc360_billing_portal_org on public.pc360_business_billing_portal_operations(org_id);

alter table public.pc360_business_billing_accounts enable row level security;
alter table public.pc360_business_checkout_attempts enable row level security;
alter table public.pc360_business_billing_events enable row level security;
alter table public.pc360_business_billing_portal_operations enable row level security;
revoke all on public.pc360_business_billing_accounts,public.pc360_business_checkout_attempts,public.pc360_business_billing_events,public.pc360_business_billing_portal_operations from public,anon,authenticated;
grant all on public.pc360_business_billing_accounts,public.pc360_business_checkout_attempts,public.pc360_business_billing_events,public.pc360_business_billing_portal_operations to service_role;
-- Only non-sensitive billing state is readable directly. Immutable operation parameters stay server-only.
grant select(org_id,subscription_status,membership_active,paid_until,cancel_at_period_end,updated_at) on public.pc360_business_billing_accounts to authenticated;
create policy pc360_billing_manager_read on public.pc360_business_billing_accounts for select to authenticated using (
  exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_billing_accounts.org_id and m.user_id=(select auth.uid()) and m.role='manager')
);

create function public.pc360_billing_claim_checkout(p_attempt jsonb) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare org uuid:=(p_attempt->>'org_id')::uuid; uid uuid:=(p_attempt->>'user_id')::uuid;
  request uuid:=(p_attempt->>'id')::uuid; current public.pc360_business_billing_accounts%rowtype;
  existing public.pc360_business_checkout_attempts%rowtype; draft public.pc360_business_estimate_drafts%rowtype;
  actual jsonb; expected jsonb; snapshot jsonb; r jsonb; n jsonb; counts integer:=0;
  props integer; service bigint:=0; platform bigint; amount bigint;
begin
  -- Service-only EXECUTE, plus fresh ownership and estimate checks in the transaction.
  if not exists(select 1 from public.pc360_business_members m where m.org_id=org and m.user_id=uid and m.role='manager') then raise exception 'Manager access required' using errcode='42501'; end if;
  perform 1 from public.pc360_business_orgs where id=org for update;
  if not found then raise exception 'Business unavailable'; end if;
  select * into existing from public.pc360_business_checkout_attempts where id=request;
  if found then
    if existing.org_id<>org then raise exception 'Request mismatch' using errcode='42501'; end if;
    return to_jsonb(existing);
  end if;
  insert into public.pc360_business_billing_accounts(org_id,stripe_account_id,livemode)
  values(org,p_attempt->>'account_id',(p_attempt->>'livemode')::boolean) on conflict(org_id) do nothing;
  select * into current from public.pc360_business_billing_accounts where org_id=org for update;
  if current.stripe_account_id<>p_attempt->>'account_id' or current.livemode<>(p_attempt->>'livemode')::boolean then raise exception 'Billing environment mismatch'; end if;
  if current.stripe_subscription_id is not null and current.subscription_status not in ('canceled','incomplete_expired') then raise exception 'Subscription already exists'; end if;
  if current.active_attempt_id is not null then
    select * into existing from public.pc360_business_checkout_attempts where id=current.active_attempt_id;
    if existing.status<>'expired' and not(existing.status='complete' and current.subscription_status in ('canceled','incomplete_expired')) then raise exception 'Checkout already in progress'; end if;
  end if;
  select * into draft from public.pc360_business_estimate_drafts where org_id=org for update;
  if not found or draft.selections is distinct from p_attempt->'selections' or draft.updated_at<>(p_attempt->>'draft_updated_at')::timestamptz then raise exception 'Estimate changed'; end if;
  if jsonb_typeof(draft.selections->'rows')<>'array' or jsonb_typeof(draft.selections->'service')<>'boolean' or jsonb_typeof(draft.selections->'review')<>'boolean' or jsonb_typeof(draft.selections->'grouped')<>'boolean' or draft.selections->>'review'<>'false' or (draft.selections->>'calls')!~ '^([0-9]|1[0-9]|20)$' then raise exception 'Estimate not eligible'; end if;
  props:=jsonb_array_length(draft.selections->'rows');if props not between 1 and 100 then raise exception 'Invalid property count'; end if;
  for r in select value from jsonb_array_elements(draft.selections->'rows') loop
    if jsonb_typeof(r)<>'array' or jsonb_array_length(r)<>4 then raise exception 'Invalid quantities'; end if;
    for n in select value from jsonb_array_elements(r) loop
      if jsonb_typeof(n)<>'number' or n::text!~'^([0-9]|1[0-9]|20)$' then raise exception 'Invalid quantity'; end if;
      counts:=counts+n::text::integer;
    end loop;
    if (draft.selections->>'service')::boolean then service:=service+(r->>0)::integer*8000+(r->>1)::integer*8000+(r->>2)::integer*11000+(r->>3)::integer*9000; end if;
  end loop;
  if (draft.selections->>'service')::boolean and (draft.selections->>'grouped')::boolean and counts>=10 then raise exception 'Discount approval required'; end if;
  platform:=2900+greatest(0,least(props,50)-25)*80+greatest(0,props-50)*60;
  amount:=(platform*12+service+(draft.selections->>'calls')::integer*6000+11)/12;
  if amount<>(p_attempt->>'monthly_pence')::integer then raise exception 'Amount changed'; end if;
  -- FOR UPDATE conflicts with FK key-share checks, blocking concurrent appliance inserts
  -- against the composite (org_id,property_id) FK while this portfolio is snapshotted.
  perform 1 from public.pc360_business_properties where org_id=org order by id for update;
  perform 1 from public.pc360_business_appliances where org_id=org order by id for update;
  select coalesce(jsonb_agg(value order by value::text),'[]'::jsonb) into expected from jsonb_array_elements(draft.selections->'rows');
  select coalesce(jsonb_agg(row_counts order by row_counts::text),'[]'::jsonb) into actual from (
    select jsonb_build_array(count(a.id) filter(where a.kind='gas'),count(a.id) filter(where a.kind='lpg'),count(a.id) filter(where a.kind='oil'),count(a.id) filter(where a.kind='cylinder')) row_counts
    from public.pc360_business_properties pr left join public.pc360_business_appliances a on a.org_id=pr.org_id and a.property_id=pr.id where pr.org_id=org group by pr.id
  ) x;
  if expected<>actual then raise exception 'Property quantities changed'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('property_id',pr.id,'appliance_ids',coalesce((select jsonb_agg(a.id order by a.id) from public.pc360_business_appliances a where a.org_id=org and a.property_id=pr.id),'[]'::jsonb)) order by pr.id),'[]'::jsonb)
    into snapshot from public.pc360_business_properties pr where pr.org_id=org;
  insert into public.pc360_business_checkout_attempts(id,org_id,user_id,account_id,livemode,product_id,monthly_pence,selections,portfolio_snapshot,draft_updated_at,terms_version,terms_url,params)
    values(request,org,uid,p_attempt->>'account_id',(p_attempt->>'livemode')::boolean,p_attempt->>'product_id',amount,draft.selections,snapshot,draft.updated_at,p_attempt->>'terms_version',p_attempt->>'terms_url',p_attempt->'params') returning * into existing;
  update public.pc360_business_billing_accounts set active_attempt_id=request,version=version+1,updated_at=now() where org_id=org;
  return to_jsonb(existing);
end $$;

create function public.pc360_billing_attach_session(p_attempt uuid,p_session jsonb) returns boolean
language plpgsql security invoker set search_path='' as $$
declare a public.pc360_business_checkout_attempts%rowtype; customer text:=p_session->>'customer'; subscription text:=p_session->>'subscription';
begin
  select * into a from public.pc360_business_checkout_attempts where id=p_attempt;
  if not found then raise exception 'Attempt unavailable'; end if;
  perform 1 from public.pc360_business_orgs where id=a.org_id for update;
  perform 1 from public.pc360_business_billing_accounts where org_id=a.org_id for update;
  select * into a from public.pc360_business_checkout_attempts where id=p_attempt for update;
  if a.stripe_session_id is not null and a.stripe_session_id<>p_session->>'id' then raise exception 'Session mismatch'; end if;
  if a.stripe_subscription_id is not null and subscription is not null and a.stripe_subscription_id<>subscription then raise exception 'Subscription mismatch'; end if;
  if exists(select 1 from public.pc360_business_billing_accounts where org_id=a.org_id and stripe_customer_id is not null and customer is not null and stripe_customer_id<>customer) then raise exception 'Customer mismatch'; end if;
  update public.pc360_business_checkout_attempts set stripe_session_id=p_session->>'id',stripe_subscription_id=coalesce(stripe_subscription_id,subscription),status=case when status='complete' then status else p_session->>'status' end,updated_at=now() where id=p_attempt;
  -- Attach IDs even if a signed webhook arrived before the checkout API response was saved.
  update public.pc360_business_billing_accounts set stripe_customer_id=coalesce(stripe_customer_id,customer),version=version+1,updated_at=now() where org_id=a.org_id;
  return true;
end $$;

create function public.pc360_billing_apply_event(p_event jsonb) returns text
language plpgsql security invoker set search_path='' as $$
declare b public.pc360_business_billing_accounts%rowtype; a public.pc360_business_checkout_attempts%rowtype;
  s jsonb:=p_event->'state'; org uuid:=(p_event->>'org_id')::uuid;
begin
  -- Same org -> account -> attempt order as claim/attach/expire, including FK locks.
  perform 1 from public.pc360_business_orgs where id=org for update;
  select * into b from public.pc360_business_billing_accounts where org_id=org for update;
  if not found then return 'not_ready'; end if;
  if exists(select 1 from public.pc360_business_billing_events where event_id=p_event->>'event_id') then return 'duplicate'; end if;
  if b.version<>(p_event->>'expected_version')::bigint then return 'conflict'; end if;
  select * into a from public.pc360_business_checkout_attempts where id=(p_event->>'attempt_id')::uuid and org_id=org for update;
  if not found then return 'not_ready'; end if;
  if a.account_id<>b.stripe_account_id or a.livemode<>b.livemode or (a.stripe_subscription_id is not null and a.stripe_subscription_id<>s->>'stripe_subscription_id') or (b.stripe_customer_id is not null and b.stripe_customer_id<>s->>'stripe_customer_id') then raise exception 'Billing reference mismatch'; end if;
  -- An older canceled subscription must not replace a later subscription for this org.
  if b.active_attempt_id<>a.id then
    insert into public.pc360_business_billing_events(event_id,event_type,org_id,attempt_id) values(p_event->>'event_id',p_event->>'event_type',org,a.id);
    return 'applied';
  end if;
  update public.pc360_business_billing_accounts set stripe_customer_id=s->>'stripe_customer_id',stripe_subscription_id=s->>'stripe_subscription_id',subscription_status=s->>'subscription_status',membership_active=(s->>'membership_active')::boolean,paid_until=(s->>'paid_until')::timestamptz,cancel_at_period_end=(s->>'cancel_at_period_end')::boolean,latest_invoice_id=s->>'latest_invoice_id',invoice_status=s->>'invoice_status',version=version+1,updated_at=now() where org_id=org;
  update public.pc360_business_checkout_attempts set stripe_subscription_id=s->>'stripe_subscription_id',status='complete',updated_at=now() where id=a.id;
  insert into public.pc360_business_billing_events(event_id,event_type,org_id,attempt_id) values(p_event->>'event_id',p_event->>'event_type',org,a.id);
  return 'applied';
end $$;

create function public.pc360_billing_expire_attempt(p_attempt uuid,p_event_id text) returns boolean
language plpgsql security invoker set search_path='' as $$
declare a public.pc360_business_checkout_attempts%rowtype;
begin
  select * into a from public.pc360_business_checkout_attempts where id=p_attempt;
  if not found then raise exception 'Attempt unavailable'; end if;
  perform 1 from public.pc360_business_orgs where id=a.org_id for update;
  perform 1 from public.pc360_business_billing_accounts where org_id=a.org_id for update;
  select * into a from public.pc360_business_checkout_attempts where id=p_attempt for update;
  if a.stripe_subscription_id is not null or a.status='complete' then return false; end if;
  update public.pc360_business_checkout_attempts set status='expired',updated_at=now() where id=p_attempt;
  insert into public.pc360_business_billing_events(event_id,event_type,org_id,attempt_id) values(p_event_id,'checkout.session.expired',a.org_id,a.id) on conflict(event_id) do nothing;
  return true;
end $$;

create function public.pc360_billing_claim_portal(p_org uuid,p_user uuid,p_request uuid,p_params jsonb) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare existing public.pc360_business_billing_portal_operations%rowtype;
begin
  if not exists(select 1 from public.pc360_business_members where org_id=p_org and user_id=p_user and role='manager') then raise exception 'Manager access required' using errcode='42501'; end if;
  if not exists(select 1 from public.pc360_business_billing_accounts where org_id=p_org and stripe_customer_id=p_params->>'customer') then raise exception 'Customer unavailable'; end if;
  insert into public.pc360_business_billing_portal_operations(id,org_id,user_id,params) values(p_request,p_org,p_user,p_params) on conflict(id) do nothing;
  select * into existing from public.pc360_business_billing_portal_operations where id=p_request;
  if existing.org_id<>p_org or existing.user_id<>p_user then raise exception 'Request mismatch' using errcode='42501'; end if;
  return to_jsonb(existing);
end $$;

revoke all on function public.pc360_billing_claim_checkout(jsonb),public.pc360_billing_attach_session(uuid,jsonb),public.pc360_billing_apply_event(jsonb),public.pc360_billing_expire_attempt(uuid,text),public.pc360_billing_claim_portal(uuid,uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.pc360_billing_claim_checkout(jsonb),public.pc360_billing_attach_session(uuid,jsonb),public.pc360_billing_apply_event(jsonb),public.pc360_billing_expire_attempt(uuid,text),public.pc360_billing_claim_portal(uuid,uuid,uuid,jsonb) to service_role;
-- END SOURCE 20261211225410

-- Make the existing production service_role access explicit for reproducibility.
-- This changes privileges only on the newly created objects, not global defaults.
grant all on public.pc360_business_appliances,public.pc360_business_estimate_drafts to service_role;
grant execute on function
  public.pc360_add_property_with_appliances(uuid,text,text,text,text,integer,integer,integer,integer),
  public.pc360_save_estimate_draft(uuid,jsonb),
  public.pc360_check_membership_estimate(uuid)
to service_role;

do $pc360_staging_postconditions$
declare
  object_name text;
  function_signature text;
begin
  foreach object_name in array array[
    'pc360_business_appliances','pc360_business_estimate_drafts',
    'pc360_business_billing_accounts','pc360_business_checkout_attempts',
    'pc360_business_billing_events','pc360_business_billing_portal_operations'
  ] loop
    if not (select relrowsecurity from pg_class where oid = to_regclass('public.' || object_name)) then
      raise exception 'RLS postcondition failed for %', object_name;
    end if;
    if has_table_privilege('anon','public.' || object_name,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
       or has_any_column_privilege('anon','public.' || object_name,'SELECT,INSERT,UPDATE,REFERENCES') then
      raise exception 'Anonymous access postcondition failed for %', object_name;
    end if;
    if not has_table_privilege('service_role','public.' || object_name,'SELECT')
       or not has_table_privilege('service_role','public.' || object_name,'INSERT')
       or not has_table_privilege('service_role','public.' || object_name,'UPDATE') then
      raise exception 'Server access postcondition failed for %', object_name;
    end if;
  end loop;
  foreach object_name in array array[
    'pc360_business_billing_accounts','pc360_business_checkout_attempts',
    'pc360_business_billing_events','pc360_business_billing_portal_operations'
  ] loop
    if has_table_privilege('authenticated','public.' || object_name,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
       or has_any_column_privilege('authenticated','public.' || object_name,'INSERT,UPDATE,REFERENCES') then
      raise exception 'Customer billing table access postcondition failed for %', object_name;
    end if;
  end loop;
  foreach object_name in array array[
    'pc360_business_checkout_attempts','pc360_business_billing_events',
    'pc360_business_billing_portal_operations'
  ] loop
    if has_any_column_privilege('authenticated','public.' || object_name,'SELECT') then
      raise exception 'Customer private billing access postcondition failed for %', object_name;
    end if;
  end loop;
  if not has_column_privilege('authenticated','public.pc360_business_billing_accounts','membership_active','SELECT')
     or has_column_privilege('authenticated','public.pc360_business_billing_accounts','stripe_account_id','SELECT')
     or has_column_privilege('authenticated','public.pc360_business_billing_accounts','stripe_customer_id','SELECT') then
    raise exception 'Limited customer billing status column access postcondition failed';
  end if;
  foreach function_signature in array array[
    'public.pc360_add_property_with_appliances(uuid,text,text,text,text,integer,integer,integer,integer)',
    'public.pc360_save_estimate_draft(uuid,jsonb)',
    'public.pc360_check_membership_estimate(uuid)'
  ] loop
    if has_function_privilege('anon',function_signature,'EXECUTE')
       or not has_function_privilege('authenticated',function_signature,'EXECUTE')
       or not has_function_privilege('service_role',function_signature,'EXECUTE')
       or (select prosecdef from pg_proc where oid = to_regprocedure(function_signature)) then
      raise exception 'Customer RPC permissions postcondition failed for %', function_signature;
    end if;
  end loop;
  foreach function_signature in array array[
    'public.pc360_billing_claim_checkout(jsonb)',
    'public.pc360_billing_attach_session(uuid,jsonb)',
    'public.pc360_billing_apply_event(jsonb)',
    'public.pc360_billing_expire_attempt(uuid,text)',
    'public.pc360_billing_claim_portal(uuid,uuid,uuid,jsonb)'
  ] loop
    if has_function_privilege('anon',function_signature,'EXECUTE')
       or has_function_privilege('authenticated',function_signature,'EXECUTE')
       or not has_function_privilege('service_role',function_signature,'EXECUTE')
       or (select prosecdef from pg_proc where oid = to_regprocedure(function_signature)) then
      raise exception 'Server-only RPC permissions postcondition failed for %', function_signature;
    end if;
  end loop;
end
$pc360_staging_postconditions$;

commit;

