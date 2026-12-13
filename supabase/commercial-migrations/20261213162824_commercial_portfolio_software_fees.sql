-- Commercial only. Replace only the portfolio fee, keeping the original function
-- signatures, authorisation, grants, asset rates, call-out rules and locking.
do $fees$
declare
  before_rule constant text := 'platform:=2900+greatest(0,least(props,50)-25)*80+greatest(0,props-50)*60;';
  after_rule constant text := 'platform:=case when props<=5 then 1499 when props<=15 then 2499 else 2900+greatest(0,least(props,50)-25)*80+greatest(0,props-50)*60 end;';
  item record;
  definition text;
  permissions aclitem[];
begin
  if to_regprocedure('public.pc360_prod_enrolment_status()') is null
     or to_regprocedure('public.pc360_staging_my_fault_alert_states()') is not null then
    raise exception 'Expected Commercial pilot database';
  end if;
  if exists(select 1 from public.pc360_business_billing_accounts)
    or exists(select 1 from public.pc360_business_checkout_attempts)
    or exists(select 1 from public.pc360_business_billing_events) then
    raise exception 'Review committed amounts before changing this schedule';
  end if;
  for item in select * from (values
    ('public.pc360_check_membership_estimate(uuid)'::regprocedure,'ccf01174c7e7684af8c6cf5155e976a3','201b68cf81d431c532f335bd3de9bfc0'),
    ('public.pc360_billing_claim_checkout(jsonb)'::regprocedure,'7391653c27cbaae57186566cef15f917','6189cbdebaf0f342a28ef1df5b2c0217')
  ) as expected(fn,original,updated) loop
    select pg_get_functiondef(oid),proacl into definition,permissions from pg_proc where oid=item.fn;
    if md5(definition) is distinct from item.original or
       md5(replace(definition,before_rule,after_rule)) is distinct from item.updated then
      raise exception 'Unexpected Commercial pricing definition for %', item.fn;
    end if;
    execute replace(definition,before_rule,after_rule);
    if md5(pg_get_functiondef(item.fn)) is distinct from item.updated or
       (select proacl from pg_proc where oid=item.fn) is distinct from permissions then
      raise exception 'Unexpected function or permissions after update to %',item.fn;
    end if;
  end loop;
end $fees$;
