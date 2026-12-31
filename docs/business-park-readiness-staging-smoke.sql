-- Staging only; all QA fixtures roll back.
begin;

insert into auth.users(id) values ('f0a601c9-40e3-46ed-ba8e-30edd7350001'),('f0a601c9-40e3-46ed-ba8e-30edd7350002');
insert into public.pc360_business_orgs(id,name) values ('f0a601c9-40e3-46ed-ba8e-30edd7350010','Fictional readiness park');
insert into public.pc360_business_members(org_id,user_id,role) values ('f0a601c9-40e3-46ed-ba8e-30edd7350010','f0a601c9-40e3-46ed-ba8e-30edd7350001','manager');
insert into public.pc360_business_properties(id,org_id,name,property_type,fuel) values ('f0a601c9-40e3-46ed-ba8e-30edd7350020','f0a601c9-40e3-46ed-ba8e-30edd7350010','Caravan test 1','caravan','lpg'),('f0a601c9-40e3-46ed-ba8e-30edd7350021','f0a601c9-40e3-46ed-ba8e-30edd7350010','Showers test','shared_facility','unknown'),('f0a601c9-40e3-46ed-ba8e-30edd7350022','f0a601c9-40e3-46ed-ba8e-30edd7350010','Office Boiler Room','commercial','gas');
insert into public.pc360_business_inspections(org_id,property_id,kind,confirmed_due_date,evidence_note) values ('f0a601c9-40e3-46ed-ba8e-30edd7350010','f0a601c9-40e3-46ed-ba8e-30edd7350020','boiler_service','2026-12-15','Fictional service record ref'),('f0a601c9-40e3-46ed-ba8e-30edd7350010','f0a601c9-40e3-46ed-ba8e-30edd7350021','gas_safety','2026-12-20','Fictional safety evidence must not show as boiler service');
set local role authenticated; set local "request.jwt.claims"='{"sub":"f0a601c9-40e3-46ed-ba8e-30edd7350001","role":"authenticated"}';
insert into public.pc360_business_jobs(org_id,property_id,issue,reported_impact) values ('f0a601c9-40e3-46ed-ba8e-30edd7350010','f0a601c9-40e3-46ed-ba8e-30edd7350020','Fictional urgent fault','active_leak'),('f0a601c9-40e3-46ed-ba8e-30edd7350010','f0a601c9-40e3-46ed-ba8e-30edd7350021','Fictional repair','routine');
reset role;
update public.pc360_business_jobs set status='Planned',appointment_at=now()+interval '1 day' where property_id='f0a601c9-40e3-46ed-ba8e-30edd7350020';
insert into public.pc360_business_quotes(job_id,scope,total_pence,quoted_by) select id,'Fictional review quote',12500,'f0a601c9-40e3-46ed-ba8e-30edd7350001' from public.pc360_business_jobs where property_id='f0a601c9-40e3-46ed-ba8e-30edd7350020';
update public.pc360_business_jobs set status='Completed',completion_outcome='resolved',completion_summary='Fictional QA resolved repair' where property_id='f0a601c9-40e3-46ed-ba8e-30edd7350021';
set local role authenticated; set local "request.jwt.claims"='{"sub":"f0a601c9-40e3-46ed-ba8e-30edd7350001","role":"authenticated"}';
do $q$ declare c record; b record; begin
 select * into c from public.pc360_commercial_park_readiness('f0a601c9-40e3-46ed-ba8e-30edd7350010') where location_id='f0a601c9-40e3-46ed-ba8e-30edd7350020';
 if c.open_jobs is distinct from 1 or c.urgent_jobs is distinct from 1 or c.booked_jobs is distinct from 1 or c.quote_pending_jobs is distinct from 1 or c.service_due is distinct from '2026-12-15'::date or c.last_resolved_job_at is not null then raise exception 'Caravan readiness count/date mismatch'; end if;
 select * into b from public.pc360_commercial_park_readiness('f0a601c9-40e3-46ed-ba8e-30edd7350010') where location_id='f0a601c9-40e3-46ed-ba8e-30edd7350021';
 if b.open_jobs is distinct from 0 or b.urgent_jobs is distinct from 0 or b.service_due is not null or b.last_resolved_job_at is null then raise exception 'Shared facilities readiness count/date mismatch'; end if;
 if not exists(select 1 from public.pc360_commercial_park_readiness('f0a601c9-40e3-46ed-ba8e-30edd7350010') where location_type='commercial' and open_jobs=0 and service_due is null) then raise exception 'Generic commercial location missing'; end if;
end $q$;
reset role;
insert into public.pc360_business_inspections(org_id,property_id,kind,confirmed_due_date,evidence_note) values ('f0a601c9-40e3-46ed-ba8e-30edd7350010','f0a601c9-40e3-46ed-ba8e-30edd7350020','boiler_service','2027-01-15','Fictional conflicting record');
set local role authenticated; set local "request.jwt.claims"='{"sub":"f0a601c9-40e3-46ed-ba8e-30edd7350001","role":"authenticated"}';
do $q$ begin
 if not exists(select 1 from public.pc360_commercial_park_readiness('f0a601c9-40e3-46ed-ba8e-30edd7350010') where location_id='f0a601c9-40e3-46ed-ba8e-30edd7350020' and service_due_conflict and service_due is null) then raise exception 'Conflicting dates must not select an inferred due date'; end if;
end $q$;
set local role authenticated; set local "request.jwt.claims"='{"sub":"f0a601c9-40e3-46ed-ba8e-30edd7350002","role":"authenticated"}';
do $q$ begin if exists(select 1 from public.pc360_commercial_park_readiness('f0a601c9-40e3-46ed-ba8e-30edd7350010')) then raise exception 'Unrelated identity accessed site'; end if; end $q$;
rollback;
select 'pass: priority flags, open vs resolved records, verified due date, no inferred service dates, conflict, unrelated account' result;