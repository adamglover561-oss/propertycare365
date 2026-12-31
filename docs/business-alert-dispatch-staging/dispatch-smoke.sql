-- Run after staging-only dispatcher migration; all QA data rolls back.
begin;

insert into auth.users(id) values ('cd50ba82-40c3-4dcf-9172-8c70fd992001');
insert into public.pc360_business_orgs(id,name) values ('cd50ba82-40c3-4dcf-9172-8c70fd992010','Fictional rollback QA');
insert into public.pc360_business_properties(id,org_id,name,property_type,fuel) values ('cd50ba82-40c3-4dcf-9172-8c70fd992020','cd50ba82-40c3-4dcf-9172-8c70fd992010','Fictional caravan','caravan','unknown');
insert into public.pc360_business_jobs(id,org_id,property_id,issue,requested_by) values ('cd50ba82-40c3-4dcf-9172-8c70fd992030','cd50ba82-40c3-4dcf-9172-8c70fd992010','cd50ba82-40c3-4dcf-9172-8c70fd992020','synthetic disposable armed','cd50ba82-40c3-4dcf-9172-8c70fd992001'),('cd50ba82-40c3-4dcf-9172-8c70fd992031','cd50ba82-40c3-4dcf-9172-8c70fd992010','cd50ba82-40c3-4dcf-9172-8c70fd992020','synthetic unrelated','cd50ba82-40c3-4dcf-9172-8c70fd992001');
insert into pc360_internal.job_alert_staging_slot(job_id,allow_send) values ('cd50ba82-40c3-4dcf-9172-8c70fd992030',false);
set local role service_role;
do $q$ declare c record; d record; begin
 select * into c from public.pc360_staging_claim_one_alert();
 if c.job_id is distinct from 'cd50ba82-40c3-4dcf-9172-8c70fd992030'::uuid or c.attempt<>1 or c.allow_send then raise exception 'Wrong first claim'; end if;
 select * into d from public.pc360_staging_claim_one_alert(); if found then raise exception 'Exclusive lease was not honored'; end if;
 if public.pc360_staging_finish_alert(c.job_id,gen_random_uuid(),'dry_run') then raise exception 'Invalid lease accepted'; end if;
 if not public.pc360_staging_finish_alert(c.job_id,c.lease_token,'temporary_error') then raise exception 'Retry not recorded'; end if;
end $q$;
reset role;
update pc360_internal.job_alert_outbox set available_at=now() where job_id='cd50ba82-40c3-4dcf-9172-8c70fd992030';
set local role service_role;
do $q$ declare c record; begin
 select * into c from public.pc360_staging_claim_one_alert();
 if c.job_id is distinct from 'cd50ba82-40c3-4dcf-9172-8c70fd992030'::uuid or c.attempt<>2 then raise exception 'Retry did not increase attempts'; end if;
 if public.pc360_staging_finish_alert(c.job_id,c.lease_token,'provider_accepted',gen_random_uuid()::text) then raise exception 'Non-send slot accepted provider result'; end if;
 if not public.pc360_staging_finish_alert(c.job_id,c.lease_token,'dry_run') then raise exception 'Dry-run result failed'; end if;
end $q$;
reset role;
do $q$ begin
 if (select state||':'||attempts from pc360_internal.job_alert_outbox where job_id='cd50ba82-40c3-4dcf-9172-8c70fd992030') is distinct from 'simulated:2' then raise exception 'No dry-run completion'; end if;
 if (select state||':'||attempts from pc360_internal.job_alert_outbox where job_id='cd50ba82-40c3-4dcf-9172-8c70fd992031') is distinct from 'pending:0' then raise exception 'Unarmed row touched'; end if;
 if has_function_privilege('authenticated','public.pc360_staging_claim_one_alert()','EXECUTE') then raise exception 'RPC exposed'; end if;
end $q$;
rollback;
select 'pass: only armed job claimed; exclusive + invalid lease, retry, dry run, and no ordinary role access' result;