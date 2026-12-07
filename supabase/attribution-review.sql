-- REVIEW ONLY. Do not apply to production before staging, advisors and approval.
-- Schema checked read-only against Home Care project on 2026-12-07.
begin;
alter table public.customers add column if not exists partner_ref text;
-- Invoice-confirmed subscription identity, populated by the signed webhook only.
alter table public.billing_records add column if not exists attribution_stripe_subscription_id text;
create index if not exists billing_attribution_subscription_idx on public.billing_records(attribution_stripe_subscription_id) where attribution_stripe_subscription_id is not null;
-- Existing metadata is self-reported and may have changed since signup.
-- Backfill once only; unattributed records remain NULL (unknown).
update public.customers c
set partner_ref = nullif(left(regexp_replace(lower(btrim(coalesce(u.raw_user_meta_data->>'partner_ref',''))),'[^a-z0-9_-]','','g'),80),'')
from auth.users u
where c.user_id=u.id and c.partner_ref is null
  and nullif(left(regexp_replace(lower(btrim(coalesce(u.raw_user_meta_data->>'partner_ref',''))),'[^a-z0-9_-]','','g'),80),'') is not null;

-- Existing customers RLS already restricts rows to their owner or the business admin.
-- Never trust editable metadata for authorization, payments, discounts or commissions.
-- A private trigger snapshots the signup metadata once at customer creation.
create or replace function private.pc360_snapshot_referral()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if TG_OP = 'UPDATE' then
    new.partner_ref := old.partner_ref;
    return new;
  end if;
  select nullif(left(regexp_replace(lower(btrim(coalesce(u.raw_user_meta_data->>'partner_ref',''))),'[^a-z0-9_-]','','g'),80),'')
    into new.partner_ref from auth.users u where u.id = new.user_id;
  return new;
end;
$$;
revoke all on function private.pc360_snapshot_referral() from public, anon, authenticated;
drop trigger if exists pc360_snapshot_referral on public.customers;
create trigger pc360_snapshot_referral before insert or update on public.customers
for each row execute function private.pc360_snapshot_referral();

-- Admin-only reporting; security invoker respects existing RLS.
-- Checkout and entitlement logic unchanged; invoice webhook adds a reporting identifier.
-- Historical invoice rows without that identifier are not assumed to belong to a new subscription.
create or replace function public.pc360_marketing_summary()
returns table(source text, registrations bigint, paying_customers bigint, active_mrr_pence bigint)
language sql stable security invoker set search_path = ''
as $$
with eligible as (
  select c.id, coalesce(nullif(c.partner_ref,''),'unknown') as source
  from public.customers c
  where (select private.is_home_care_admin())
    and lower(coalesce(c.email,'')) not in ('adamglover561@gmail.com','app-review@propertycare360.co.uk')
), paid_properties as (
  select distinct b.customer_id,b.property_id
  from public.billing_records b
  join eligible e on e.id=b.customer_id
  where b.record_type='subscription' and b.status='paid'
    and b.amount_pence>0 and lower(b.currency)='gbp' and b.stripe_invoice_id is not null
), paid_customers as (
  select distinct customer_id from paid_properties
), confirmed_subscription_properties as (
  select distinct b.customer_id,b.property_id,b.attribution_stripe_subscription_id
  from public.billing_records b
  join eligible e on e.id=b.customer_id
  where b.record_type='subscription' and b.status='paid'
    and b.amount_pence>0 and lower(b.currency)='gbp' and b.stripe_invoice_id is not null
    and b.attribution_stripe_subscription_id is not null
), active_value as (
  select s.customer_id, sum(pc.monthly_price_pence)::bigint as mrr
  from public.subscriptions s
  join public.property_cover pc on pc.subscription_id=s.id and pc.active
  join confirmed_subscription_properties pp on pp.customer_id=s.customer_id
    and pp.property_id=pc.property_id and pp.attribution_stripe_subscription_id=s.stripe_subscription_id
  where s.status='active'
  group by s.customer_id
)
select e.source, count(*), count(p.customer_id), coalesce(sum(a.mrr),0)::bigint
from eligible e left join paid_customers p on p.customer_id=e.id
left join active_value a on a.customer_id=e.id
group by e.source order by count(*) desc,e.source;
$$;
revoke all on function public.pc360_marketing_summary() from public, anon, authenticated;
grant execute on function public.pc360_marketing_summary() to authenticated;
commit;
