-- A later repair can close an earlier review without changing either visit.
-- This migration has no job, notification, allowance or billing writes.
create schema pc360_followup;
revoke all on schema pc360_followup from public, anon, authenticated;
grant usage on schema pc360_followup to authenticated;
create table pc360_followup.links (
 id uuid primary key default gen_random_uuid(),
 original uuid not null references public.pc360_business_jobs(id) on delete restrict,
 repair uuid not null references public.pc360_business_jobs(id) on delete restrict,
 linked_by uuid not null,
 linked_at timestamptz not null default clock_timestamp(),
 reversed_by uuid,
 reversed_at timestamptz,
 check (original<>repair),
 check ((reversed_at is null)=(reversed_by is null))
);
create unique index followup_active_original on pc360_followup.links(original) where reversed_at is null;
create unique index followup_active_repair on pc360_followup.links(repair) where reversed_at is null;
create index followup_original_history on pc360_followup.links(original,linked_at);
create index followup_repair_history on pc360_followup.links(repair,linked_at);
alter table pc360_followup.links enable row level security;
revoke all on table pc360_followup.links from public,anon,authenticated;

-- The invoker joins against jobs visible under the existing job policies.
-- The private reader never returns another job's reference to an assignee.
create function pc360_followup.lookup(p_jobs uuid[])
returns table(original uuid,repair uuid,link_id uuid,linked_at timestamptz)
language plpgsql stable security definer set search_path='' as $fn$
declare who uuid:=auth.uid(); office boolean;
begin
 perform pc360_self_service.verified_email();
 if coalesce(cardinality(p_jobs),0) not between 1 and 100 then
  raise exception 'Invalid review batch' using errcode='22023';
 end if;
 select exists(select 1 from public.pc360_business_operators where user_id=who) into office;
 return query
 select l.original,case when office or m.member then l.repair end,
  case when office then l.id end,l.linked_at
 from pc360_followup.links l
 join public.pc360_business_jobs j on j.id=l.original
 join public.pc360_business_jobs r on r.id=l.repair and r.org_id=j.org_id and r.property_id=j.property_id
 cross join lateral (select exists(select 1 from public.pc360_business_members x
       where x.org_id=j.org_id and x.user_id=who and x.role in ('manager','viewer')) as member) m
 where l.original=any(p_jobs) and l.reversed_at is null
 and j.status='Completed' and j.completion_outcome in ('made_safe','assessment_only','follow_up_required')
 and r.status='Completed' and r.completion_outcome='resolved' and r.completed_at>j.completed_at
 and (office or m.member or exists(select 1 from public.pc360_business_job_assignments a
   where a.job_id=j.id and a.engineer_user_id=who));
end $fn$;
create function public.pc360_follow_up_links(p_jobs uuid[])
returns table(original uuid,repair uuid,link_id uuid,linked_at timestamptz)
language sql stable security invoker set search_path='' as $fn$
 select x.original,case when r.id is not null then x.repair end,x.link_id,x.linked_at
 from pc360_followup.lookup(p_jobs) x
 join public.pc360_business_jobs j on j.id=x.original
 left join public.pc360_business_jobs r on r.id=x.repair
$fn$;

-- Only verified office operators can pair two signed-off visits. A stale reversal
-- cannot undo a later correction because it must match the exact active link.
create function pc360_followup.record(p_original uuid,p_repair uuid,p_reverse uuid)
returns uuid language plpgsql volatile security definer set search_path='' as $fn$
declare who uuid:=auth.uid(); existing uuid;
begin
 perform pc360_self_service.verified_email();
 if who is null or not exists(select 1 from public.pc360_business_operators where user_id=who) then
  raise exception 'Office access required' using errcode='42501';
 end if;
 if p_original is null or p_repair is null or p_original=p_repair then
  raise exception 'Two separate visit references required' using errcode='22023';
 end if;
 perform 1 from public.pc360_business_jobs where id in (p_original,p_repair) order by id for update;
 if p_reverse is not null then
  update pc360_followup.links set reversed_at=clock_timestamp(),reversed_by=who
   where id=p_reverse and original=p_original and repair=p_repair and reversed_at is null
   returning id into existing;
  if not found then raise exception 'Review changed. Refresh first.' using errcode='40001';end if;
  return existing;
 end if;
 if not exists(
  select 1 from public.pc360_business_jobs j
  join public.pc360_business_jobs r on r.org_id=j.org_id and r.property_id=j.property_id
  where j.id=p_original and r.id=p_repair and j.status='Completed'
  and j.completion_outcome in ('made_safe','assessment_only','follow_up_required')
  and r.status='Completed' and r.completion_outcome='resolved' and r.completed_at>j.completed_at
  and nullif(btrim(r.completion_summary),'') is not null
 ) then raise exception 'Check the property, completion times and repair outcome.' using errcode='23514';end if;
 select id into existing from pc360_followup.links
 where original=p_original and repair=p_repair and reversed_at is null;
 if existing is not null then return existing;end if;
 insert into pc360_followup.links(original,repair,linked_by) values(p_original,p_repair,who) returning id into existing;
 return existing;
end $fn$;
create function public.pc360_record_follow_up(p_original uuid,p_repair uuid,p_reverse uuid default null)
returns uuid language sql volatile security invoker set search_path='' as $fn$
 select pc360_followup.record(p_original,p_repair,p_reverse)
$fn$;
revoke all on function pc360_followup.lookup(uuid[]),pc360_followup.record(uuid,uuid,uuid),
 public.pc360_follow_up_links(uuid[]),public.pc360_record_follow_up(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function pc360_followup.lookup(uuid[]),pc360_followup.record(uuid,uuid,uuid),
 public.pc360_follow_up_links(uuid[]),public.pc360_record_follow_up(uuid,uuid,uuid) to authenticated;
notify pgrst,'reload schema';
