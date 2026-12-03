-- Commercial staging only. No privileged functions: all reads retain existing park RLS.
create index if not exists pc360_jobs_open_location_idx
 on public.pc360_business_jobs(org_id,property_id)
 where status not in ('Completed','Cancelled');
create index if not exists pc360_inspections_boiler_location_idx
 on public.pc360_business_inspections(org_id,property_id)
 where kind='boiler_service';

create function public.pc360_commercial_park_readiness(p_org uuid)
returns table(location_id uuid,location_name text,location_type text,open_jobs integer,
 urgent_jobs integer,booked_jobs integer,quote_pending_jobs integer,last_resolved_job_at timestamptz,service_due date,service_due_conflict boolean)
language sql stable security invoker set search_path='' as $$
 select p.id,p.name,p.property_type,j.open_jobs,j.urgent_jobs,j.booked_jobs,j.quote_pending_jobs,h.last_resolved_job_at,
  case when d.distinct_dates=1 then d.latest_date else null end,d.distinct_dates>1
 from public.pc360_business_properties p
 cross join lateral (
  select count(*)::int open_jobs,
   count(*) filter(where j.reported_impact in ('active_leak','safety_concern'))::int urgent_jobs,
   count(*) filter(where j.status='Planned' and j.appointment_at is not null)::int booked_jobs,
   count(*) filter(where exists (
    select 1 from public.pc360_business_quotes q where q.job_id=j.id and not exists (
     select 1 from public.pc360_business_quote_decisions d where d.quote_id=q.id
    )
   ))::int quote_pending_jobs
  from public.pc360_business_jobs j where j.org_id=p.org_id and j.property_id=p.id
   and j.status not in ('Completed','Cancelled')
 ) j
 cross join lateral (
  select max(j.completed_at) last_resolved_job_at from public.pc360_business_jobs j
  where j.org_id=p.org_id and j.property_id=p.id and j.status='Completed' and j.completion_outcome='resolved'
 ) h
 cross join lateral (
  select count(distinct i.confirmed_due_date)::int distinct_dates,max(i.confirmed_due_date) latest_date
  from public.pc360_business_inspections i where i.org_id=p.org_id and i.property_id=p.id
   and i.kind='boiler_service' and i.confirmed_due_date is not null and nullif(trim(i.evidence_note),'') is not null
 ) d
 where p.org_id=p_org
 and exists(select 1 from public.pc360_business_members m where m.org_id=p_org and m.user_id=(select auth.uid()))
 order by j.urgent_jobs desc,j.open_jobs desc,p.property_type,p.name,p.id;
$$;
revoke all on function public.pc360_commercial_park_readiness(uuid) from public,anon,authenticated,service_role;
grant execute on function public.pc360_commercial_park_readiness(uuid) to authenticated;
