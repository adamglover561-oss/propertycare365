-- Execute only against isolated Commercial staging after all three feature migrations.
-- Uses synthetic rows and rolls back; no authentication email or job alert sent.
begin;

insert into auth.users(id) values ('a65e02b4-0000-4000-8000-000000000001'),('a65e02b4-0000-4000-8000-000000000002'),('a65e02b4-0000-4000-8000-000000000003'),('a65e02b4-0000-4000-8000-000000000004');
insert into public.pc360_business_orgs(id,name) values ('a65e02b4-0000-4000-8000-000000000010','Fictional rollback-only QA park'),('a65e02b4-0000-4000-8000-000000000011','Fictional unrelated QA park');
insert into public.pc360_business_members(org_id,user_id,role) values ('a65e02b4-0000-4000-8000-000000000010','a65e02b4-0000-4000-8000-000000000001','manager'),('a65e02b4-0000-4000-8000-000000000011','a65e02b4-0000-4000-8000-000000000003','manager');
insert into public.pc360_business_operators(user_id) values ('a65e02b4-0000-4000-8000-000000000002');
insert into public.pc360_business_properties(id,org_id,name,property_type,fuel) values ('a65e02b4-0000-4000-8000-000000000020','a65e02b4-0000-4000-8000-000000000010','Fictional Caravan A1','caravan','lpg'),('a65e02b4-0000-4000-8000-000000000021','a65e02b4-0000-4000-8000-000000000010','Fictional Shared Shower Block','shared_facility','unknown');

insert into public.pc360_business_engineers values ('a65e02b4-0000-4000-8000-000000000004','Fictional Engineer');
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a65e02b4-0000-4000-8000-000000000001","role":"authenticated"}';
insert into public.pc360_business_jobs(org_id,property_id,issue) values ('a65e02b4-0000-4000-8000-000000000010','a65e02b4-0000-4000-8000-000000000020','QA: no hot water'),('a65e02b4-0000-4000-8000-000000000010','a65e02b4-0000-4000-8000-000000000021','QA: leaking shower');
set local "request.jwt.claims" = '{"sub":"a65e02b4-0000-4000-8000-000000000002","role":"authenticated"}';
update public.pc360_business_jobs set status='Planned' where org_id='a65e02b4-0000-4000-8000-000000000010';
insert into public.pc360_business_job_assignments (job_id,engineer_user_id)
 select id,'a65e02b4-0000-4000-8000-000000000004' from public.pc360_business_jobs where property_id='a65e02b4-0000-4000-8000-000000000020';
insert into public.pc360_business_quotes (job_id,scope,total_pence)
 select id,'Fictional quote',12500 from public.pc360_business_jobs where property_id='a65e02b4-0000-4000-8000-000000000020';
set local "request.jwt.claims" = '{"sub":"a65e02b4-0000-4000-8000-000000000004","role":"authenticated"}';
do $q$ declare n int; begin
 if (select count(*) from public.pc360_business_jobs where org_id='a65e02b4-0000-4000-8000-000000000010')<>1 then raise exception 'Engineer must see one job, not two'; end if;
 if (select count(*) from public.pc360_business_properties where org_id='a65e02b4-0000-4000-8000-000000000010')<>1 then raise exception 'Engineer must see one location, not two'; end if;
 update public.pc360_business_jobs set status='In progress' where property_id='a65e02b4-0000-4000-8000-000000000021';
 if found then raise exception 'Engineer updated unassigned block'; end if;
 begin
  update public.pc360_business_job_assignments set engineer_user_id='a65e02b4-0000-4000-8000-000000000004';
  if found then raise exception 'Engineer updated assignment'; end if;
 exception when insufficient_privilege then null; end;
 begin
  update public.pc360_business_jobs set status='In progress',appointment_at=now() where property_id='a65e02b4-0000-4000-8000-000000000020';
  raise exception 'Engineer rescheduled assigned job';
 exception when check_violation then null; end;
 update public.pc360_business_jobs set status='In progress' where property_id='a65e02b4-0000-4000-8000-000000000020';
 get diagnostics n=row_count;
 if n<>1 then raise exception 'One assigned job was not started'; end if;
 begin
  update public.pc360_business_jobs set status='Completed',completion_outcome='resolved',completion_summary='QA findings' where property_id='a65e02b4-0000-4000-8000-000000000020';
  raise exception 'Engineer resolved job before manager approved pending quote';
 exception when check_violation then null; end;
end $q$;
set local "request.jwt.claims" = '{"sub":"a65e02b4-0000-4000-8000-000000000001","role":"authenticated"}';
insert into public.pc360_business_quote_decisions(quote_id,decision)
 select q.id,'approved' from public.pc360_business_quotes q join public.pc360_business_jobs j on j.id=q.job_id where j.property_id='a65e02b4-0000-4000-8000-000000000020';
set local "request.jwt.claims" = '{"sub":"a65e02b4-0000-4000-8000-000000000002","role":"authenticated"}';
insert into public.pc360_business_job_assignments(job_id,engineer_user_id)
 select id,'a65e02b4-0000-4000-8000-000000000004' from public.pc360_business_jobs where property_id='a65e02b4-0000-4000-8000-000000000021';
set local "request.jwt.claims" = '{"sub":"a65e02b4-0000-4000-8000-000000000004","role":"authenticated"}';
update public.pc360_business_jobs set status='In progress' where property_id='a65e02b4-0000-4000-8000-000000000021';
update public.pc360_business_jobs set status='Completed',completion_outcome='resolved',completion_summary='Fictional QA findings' where org_id='a65e02b4-0000-4000-8000-000000000010';
set local "request.jwt.claims" = '{"sub":"a65e02b4-0000-4000-8000-000000000003","role":"authenticated"}';
do $q$ begin if exists(select 1 from public.pc360_business_jobs where org_id='a65e02b4-0000-4000-8000-000000000010') then raise exception 'Different park saw fixture jobs'; end if; end $q$;
set local "request.jwt.claims" = '{"sub":"a65e02b4-0000-4000-8000-000000000001","role":"authenticated"}';
do $q$ begin if (select count(*) from public.pc360_business_jobs where org_id='a65e02b4-0000-4000-8000-000000000010' and status='Completed' and completed_at is not null)<>2 then raise exception 'Park manager must see completed caravan and block jobs'; end if; end $q$;
reset role;
do $q$ begin
 if (select count(*) from pc360_internal.job_alert_outbox a join public.pc360_business_jobs j on j.id=a.job_id where j.org_id='a65e02b4-0000-4000-8000-000000000010' and a.event_type='maintenance_requested' and a.state='pending' and a.attempts=0 and a.provider_ref is null)<>2 then
   raise exception 'Exactly one undelivered alert must be queued for each new report';
 end if;
 if has_schema_privilege('authenticated','pc360_internal','USAGE')
   or has_table_privilege('authenticated','pc360_internal.job_alert_outbox','SELECT')
   or has_table_privilege('anon','pc360_internal.job_alert_outbox','SELECT') then
   raise exception 'Client roles must not see the alert outbox';
 end if;
end $q$;
rollback;
select 'PASS: scoped role, both completions, quote approval required, other park blocked, 2 private alerts queued without delivery, rollback' result,
 (select count(*) from auth.users where id='a65e02b4-0000-4000-8000-000000000004') as fixture_engineers_remaining;