-- Rollback for Commercial sandbox only. Apply to the staging project after checking for saved test activity.
-- Preserve the existing roles, calculation checks, billing locks and permissions.
do $trial$
declare
 old_rule constant text:='platform:=2900+greatest(0,least(props,50)-25)*80+greatest(0,props-50)*60;';
 new_rule constant text:='platform:=case when props<=5 then 1499 when props<=15 then 2499 else 2900+greatest(0,least(props,50)-25)*80+greatest(0,props-50)*60 end;';
 source_body text;
 target record;
begin
 if not exists(select 1 from pg_proc p join pg_namespace n on p.pronamespace=n.oid where n.nspname='public' and p.proname='pc360_staging_my_fault_alert_states')
    or to_regprocedure('public.pc360_prod_enrolment_status()') is not null then
  raise exception 'The tier experiment belongs to Commercial staging only';
 end if;
 if exists(select 1 from public.pc360_business_estimate_drafts)
    or exists(select 1 from public.pc360_business_checkout_attempts)
    or exists(select 1 from public.pc360_business_billing_accounts) then
   raise exception 'Existing sandbox activity needs review before testing different fees';
 end if;
 for target in select * from (values
    ('public.pc360_check_membership_estimate(uuid)'::regprocedure,'201b68cf81d431c532f335bd3de9bfc0'),
    ('public.pc360_billing_claim_checkout(jsonb)'::regprocedure,'6189cbdebaf0f342a28ef1df5b2c0217')
 ) as checks(signature,expected_hash) loop
   source_body:=pg_get_functiondef(target.signature);
   if md5(source_body) is distinct from target.expected_hash or strpos(source_body,new_rule)=0 then
     raise exception 'Pricing source has changed for %',target.signature;
   end if;
   execute replace(source_body,new_rule,old_rule);
 end loop;
end $trial$;
