-- No external delivery. Create isolated fictitious fixtures on staging and roll back.
begin;
do $setup$
declare manager uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); eng uuid:=gen_random_uuid(); org uuid:=gen_random_uuid();
begin
 insert into auth.users(id,email,email_confirmed_at) select uid,uid::text||'@example.invalid',now() from unnest(array[manager,op,eng]) uid;
 insert into public.pc360_business_orgs(id,name) values(org,'Fictional maintenance test');
 insert into public.pc360_business_members(org_id,user_id,role) values(org,manager,'manager');
 insert into public.pc360_business_operators(user_id) values(op);
 insert into public.pc360_business_engineers(user_id,display_name) values(eng,'Fictional engineer');
 perform set_config('test.org',org::text,true);
 perform set_config('test.manager',manager::text,true);
 perform set_config('test.operator',op::text,true);
 perform set_config('test.engineer',eng::text,true);
end $setup$;
set local role authenticated;
do $flow$
declare org uuid:=current_setting('test.org')::uuid; prop uuid; req uuid:=gen_random_uuid(); job uuid; repeat_id uuid; cost uuid; inspection uuid; cert uuid;
begin
 perform set_config('request.jwt.claim.sub',current_setting('test.manager'),true);
 prop:=public.pc360_add_property_with_appliances(org,'Fictional building','commercial','gas','PL25',6,0,0,0);
 perform public.pc360_save_estimate_draft(org,'{"v":1,"plan":"professional","rows":[[6,0,0,0]],"calls":5,"service":true,"review":false,"grouped":false}');
 if public.pc360_check_membership_estimate(org)->>'monthly_estimate_pence' is distinct from '9400' then raise exception 'estimate mismatch'; end if;
 job:=public.pc360_ss_report_fault_once(req,prop,'Synthetic test of a maintenance request','routine',org,null,null,null,null);
 repeat_id:=public.pc360_ss_report_fault_once(req,prop,'Synthetic test of a maintenance request','routine',org,null,null,null,null);
 if job is null or job is distinct from repeat_id or (select count(*) from public.pc360_business_jobs where org_id=org)<>1 then raise exception 'missing or repeated job'; end if;
 perform set_config('test.job',job::text,true);
 perform set_config('request.jwt.claim.sub',current_setting('test.engineer'),true);
 if exists(select 1 from public.pc360_business_jobs where id=job) then raise exception 'unassigned access'; end if;
 perform set_config('request.jwt.claim.sub',current_setting('test.operator'),true);
 insert into public.pc360_business_quotes(job_id,scope,total_pence) values(job,'Fictional extra work',3200) returning id into cost;
 perform set_config('request.jwt.claim.sub',current_setting('test.manager'),true);
 insert into public.pc360_business_quote_decisions(quote_id,decision) values(cost,'approved');
 perform set_config('request.jwt.claim.sub',current_setting('test.operator'),true);
 if not exists(select 1 from public.pc360_business_quote_decisions where quote_id=cost and decision='approved') then raise exception 'lost decision'; end if;
 update public.pc360_business_jobs set status='Planned',appointment_at=now()+interval '1 day' where id=job;
 if not found then raise exception 'operator could not plan'; end if;
 insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values(job,current_setting('test.engineer')::uuid);
 perform set_config('request.jwt.claim.sub',current_setting('test.engineer'),true);
 update public.pc360_business_jobs set status='In progress' where id=job;
 if not found then raise exception 'job not visible to assignee'; end if;
 update public.pc360_business_jobs set status='Completed',completion_outcome='resolved',completion_summary='Synthetic test completed',completion_follow_up='None' where id=job;
 if not found then raise exception 'engineer unable to complete'; end if;
 perform set_config('request.jwt.claim.sub',current_setting('test.manager'),true);
 if not exists(select 1 from public.pc360_business_jobs where id=job and property_id=prop and status='Completed' and completed_at is not null and completion_summary='Synthetic test completed') then raise exception 'customer unable to see completion'; end if;
 insert into public.pc360_business_inspections(org_id,property_id,kind,confirmed_due_date,evidence_note) values(org,prop,'boiler_service',current_date+365,'Fictional evidence only') returning id into inspection;
 cert:=gen_random_uuid();
 insert into public.pc360_business_certificates(id,org_id,inspection_id,title) values(cert,org,inspection,'Fictional certificate reference');
 if not exists(select 1 from public.pc360_business_certificates where id=cert and inspection_id=inspection) then raise exception 'missing certificate reference'; end if;
end $flow$;
reset role;
select (select count(*) from pc360_internal.job_alert_outbox where job_id=current_setting('test.job')::uuid) as alerts_queued,
(select count(*) from public.pc360_business_jobs where id=current_setting('test.job')::uuid and status='Completed') as completed,
(select count(*) from public.pc360_business_certificates where org_id=current_setting('test.org')::uuid) as certificate_records;
rollback;
