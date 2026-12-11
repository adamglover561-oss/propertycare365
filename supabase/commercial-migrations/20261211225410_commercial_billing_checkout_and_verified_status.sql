-- Candidate for Supabase apply_migration after review. No payment enablement.
-- Requires existing pc360_business_* org/member/property/appliance/estimate tables.
begin;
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
commit;
