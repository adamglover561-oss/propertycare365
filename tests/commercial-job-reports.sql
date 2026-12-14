-- Run inside one transaction only. No Storage API calls or writes to storage.objects.
-- Local objects below use the policies and list query installed by the migration.
begin;
set local lock_timeout='2s';
set local statement_timeout='12s';
create temp table objects(
 name text primary key,bucket_id text,user_metadata jsonb,created_at timestamptz default now()
) on commit drop;
alter table pg_temp.objects enable row level security;
grant select,insert,update,delete on pg_temp.objects to authenticated;
do $clone$
declare s text;
begin
 select with_check into strict s from pg_policies where schemaname='storage' and tablename='objects' and policyname='pc360_job_report_file_insert';
 execute format('create policy upload on pg_temp.objects for insert to authenticated with check (%s)',s);
 select qual into strict s from pg_policies where schemaname='storage' and tablename='objects' and policyname='pc360_job_report_file_read';
 execute format('create policy visible on pg_temp.objects for select to authenticated using (%s)',s);
 s:=pg_get_functiondef('public.pc360_commercial_job_reports(uuid,uuid,uuid,integer,text)'::regprocedure);
 execute replace(replace(s,'public.pc360_commercial_job_reports','pg_temp.reports'),'storage.objects','pg_temp.objects');
 if has_function_privilege('anon','public.pc360_commercial_job_reports(uuid,uuid,uuid,integer,text)','execute') then raise exception 'unexpected anonymous grant';end if;
end $clone$;

-- Disposable users, companies and jobs are not committed.
do $fixture$
declare
 eng uuid:=gen_random_uuid(); dual_id uuid:=gen_random_uuid(); manager uuid:=gen_random_uuid();
 staff uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 company uuid:=gen_random_uuid(); other_company uuid:=gen_random_uuid();
 site uuid:=gen_random_uuid(); second_site uuid:=gen_random_uuid();
 finished uuid:=gen_random_uuid(); pending uuid:=gen_random_uuid(); cancelled uuid:=gen_random_uuid();
 u uuid; path text:='job-reports/'||finished||'/'||repeat('a',64)||'.pdf';
begin
 foreach u in array array[eng,dual_id,manager,staff,outsider] loop
  insert into auth.users(id,email,email_confirmed_at) values(u,'qa-report-rollback-'||u||'@example.invalid',now());
 end loop;
 insert into public.pc360_business_orgs(id,name) values(company,'QA REPORT ROLLBACK'),(other_company,'QA REPORT ROLLBACK OTHER');
 insert into public.pc360_business_properties(id,name,property_type,org_id) values(site,'QA first','commercial',company),(second_site,'QA second','commercial',company);
 insert into public.pc360_business_members(user_id,org_id,role) values(manager,company,'manager'),(outsider,other_company,'manager');
 insert into pc360_self_service.invites(org_id,property_id,email,accepted_by) values(company,site,'qa-report-rollback-'||staff||'@example.invalid',staff);
 insert into public.pc360_business_engineers(user_id,display_name) values(eng,'QA engineer'),(dual_id,'QA admin engineer');
 insert into public.pc360_business_operators(user_id) values(dual_id);
 insert into public.pc360_business_jobs(id,org_id,property_id,requested_by,issue,status)
  values(finished,company,site,staff,'QA report test','In progress'),(pending,company,site,staff,'QA pending','In progress'),(cancelled,company,site,staff,'QA cancelled','Cancelled');
 insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values(finished,eng),(pending,eng),(cancelled,eng);
 update public.pc360_business_jobs set status='Completed',completion_outcome='resolved',completion_summary='QA only' where id=finished;
 perform set_config('request.jwt.claims',json_build_object('sub',eng,'role','authenticated')::text,true);
 set local role authenticated;
 -- Refuse open or cancelled jobs, other prefixes, and non-PDF paths.
 foreach u in array array[pending,cancelled] loop
  begin
   insert into pg_temp.objects(name,bucket_id) values(replace(path,finished::text,u::text),'pc360-business-certificates');
   raise exception 'wrong status accepted';
  exception when insufficient_privilege then null;end;
 end loop;
 begin
  insert into pg_temp.objects(name,bucket_id) values(path||'.txt','pc360-business-certificates');
  raise exception 'invalid extension allowed';
 exception when insufficient_privilege then null;end;
 insert into pg_temp.objects(name,bucket_id,user_metadata) values(path,'pc360-business-certificates','{"title":"Service report"}');
 if not exists(select 1 from pg_temp.reports(p_job=>finished,p_file=>path) where title='Service report' and property_id=site) then raise exception 'engineer confirmation failed';end if;
 begin
  insert into pg_temp.objects(name,bucket_id) values(path,'pc360-business-certificates');
  raise exception 'duplicate allowed';
 exception when unique_violation then null;end;
 delete from pg_temp.objects;
 if found then raise exception 'unexpected delete';end if;
 update pg_temp.objects set user_metadata='{}';
 if found then raise exception 'unexpected update';end if;
 reset role;
 foreach u in array array[manager,outsider,staff,dual_id] loop
  perform set_config('request.jwt.claims',json_build_object('sub',u,'role','authenticated')::text,true);
  set local role authenticated;
  if (select count(*) from pg_temp.objects)<>(case when u=manager then 1 else 0 end) then raise exception 'wrong file visibility';end if;
  if (select count(*) from pg_temp.reports(p_org=>company))<>(case when u=manager then 1 else 0 end) then raise exception 'unexpected company access';end if;
  if exists(select 1 from pg_temp.reports(p_job=>finished)) then raise exception 'unassigned diary';end if;
  if exists(select 1 from pg_temp.reports(p_org=>company,p_property=>second_site)) then raise exception 'wrong property';end if;
  begin
   insert into pg_temp.objects(name,bucket_id) values(replace(path,repeat('a',64),repeat('b',64)),'pc360-business-certificates');
   raise exception 'unauthorised upload';
  exception when insufficient_privilege then null;end;
  reset role;
 end loop;
 update public.pc360_business_job_assignments set engineer_user_id=dual_id where job_id=finished;
 perform set_config('request.jwt.claims',json_build_object('sub',eng,'role','authenticated')::text,true);
 set local role authenticated;
 if exists(select 1 from pg_temp.objects) then raise exception 'former engineer retained read access';end if;
 begin
  insert into pg_temp.objects(name,bucket_id) values(replace(path,repeat('a',64),repeat('b',64)),'pc360-business-certificates');
  raise exception 'former engineer uploaded';
 exception when insufficient_privilege then null;end;
 reset role;
 perform set_config('request.jwt.claims',json_build_object('sub',dual_id,'role','authenticated')::text,true);
 set local role authenticated;
 insert into pg_temp.objects(name,bucket_id)
  select 'job-reports/'||finished||'/'||lpad(to_hex(i),64,'0')||'.pdf','pc360-business-certificates' from generate_series(1,28) i;
 if (select count(*) from pg_temp.reports(p_job=>finished))<>26 then raise exception 'admin engineer paging';end if;
 reset role;
 perform set_config('request.jwt.claims',json_build_object('sub',manager,'role','authenticated')::text,true);
 set local role authenticated;
 if (select count(*) from pg_temp.reports(p_org=>company,p_property=>site,p_offset=>25))<>4 then raise exception 'manager paging';end if;
 if not exists(select 1 from pg_temp.reports(p_org=>company,p_file=>path) where title='Service report') then raise exception 'manager lost original';end if;
 reset role;
end $fixture$;
select 'PASS' as report_access_and_reassignment, count(*) as test_files from pg_temp.objects;
rollback;
