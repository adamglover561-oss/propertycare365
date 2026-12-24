-- Commercial staging only. Do not add this file to domestic migration discovery.
do $$
begin
 if to_regclass('public.pc360_business_operators') is null
    or to_regclass('public.pc360_business_jobs') is null then
   raise exception 'Commercial staging tables required';
 end if;
end;
$$;

create table public.pc360_business_engineers (
 user_id uuid primary key references auth.users(id) on delete cascade,
 display_name text not null check (char_length(trim(display_name)) between 1 and 100)
);
create table public.pc360_business_job_assignments (
 job_id uuid primary key references public.pc360_business_jobs(id) on delete cascade,
 engineer_user_id uuid not null references public.pc360_business_engineers(user_id) on delete cascade
);
create index pc360_business_job_assignments_engineer_idx
 on public.pc360_business_job_assignments(engineer_user_id);
alter table public.pc360_business_engineers enable row level security;
alter table public.pc360_business_job_assignments enable row level security;
revoke all on public.pc360_business_engineers, public.pc360_business_job_assignments from public, anon, authenticated;
grant select on public.pc360_business_engineers to authenticated;
grant select, delete on public.pc360_business_job_assignments to authenticated;
grant insert(job_id, engineer_user_id), update(engineer_user_id)
 on public.pc360_business_job_assignments to authenticated;

create policy engineers_visible_to_self_or_operator on public.pc360_business_engineers
 for select to authenticated using (user_id=(select auth.uid()) or exists(
   select 1 from public.pc360_business_operators o where o.user_id=(select auth.uid())
 ));
create policy job_assignments_visible_to_assignee_or_operator on public.pc360_business_job_assignments
 for select to authenticated using (engineer_user_id=(select auth.uid()) or exists(
   select 1 from public.pc360_business_operators o where o.user_id=(select auth.uid())
 ));
create policy job_assignments_operator_insert on public.pc360_business_job_assignments
 for insert to authenticated with check (exists(
   select 1 from public.pc360_business_operators o where o.user_id=(select auth.uid())
 ));
create policy job_assignments_operator_update on public.pc360_business_job_assignments
 for update to authenticated using (exists(
   select 1 from public.pc360_business_operators o where o.user_id=(select auth.uid())
 )) with check (exists(
   select 1 from public.pc360_business_operators o where o.user_id=(select auth.uid())
 ));
create policy job_assignments_operator_delete on public.pc360_business_job_assignments
 for delete to authenticated using (exists(
   select 1 from public.pc360_business_operators o where o.user_id=(select auth.uid())
 ));

create policy jobs_assignee_read on public.pc360_business_jobs
 for select to authenticated using (exists(
   select 1 from public.pc360_business_job_assignments a
    where a.job_id=pc360_business_jobs.id and a.engineer_user_id=(select auth.uid())
 ));
create policy jobs_assignee_update on public.pc360_business_jobs
 for update to authenticated using (exists(
   select 1 from public.pc360_business_job_assignments a
    where a.job_id=pc360_business_jobs.id and a.engineer_user_id=(select auth.uid())
 )) with check (exists(
   select 1 from public.pc360_business_job_assignments a
    where a.job_id=pc360_business_jobs.id and a.engineer_user_id=(select auth.uid())
 ));
create policy properties_assignee_read on public.pc360_business_properties
 for select to authenticated using (exists(
   select 1 from public.pc360_business_jobs j
     join public.pc360_business_job_assignments a on a.job_id=j.id
    where j.org_id=pc360_business_properties.org_id
      and j.property_id=pc360_business_properties.id
      and a.engineer_user_id=(select auth.uid())
 ));

create function public.pc360_guard_assignee_job_update()
 returns trigger language plpgsql set search_path to '' as $$
begin
 if current_user <> 'authenticated' or exists(
   select 1 from public.pc360_business_operators o where o.user_id=(select auth.uid())
 ) then return new;
 end if;
 -- Assignees may only advance a planned job and record completion, never reschedule,
 -- reassign, cancel, or reopen it. The existing completion trigger still validates evidence.
 if new.appointment_at is distinct from old.appointment_at
    or not ((old.status='Planned' and new.status='In progress')
         or (old.status='In progress' and new.status='Completed')) then
   raise exception 'Engineer may start a planned job or record completion only.' using errcode='23514';
 end if;
 return new;
end;
$$;
revoke all on function public.pc360_guard_assignee_job_update() from public, anon, authenticated;
create trigger pc360_00_guard_assignee_job_update before update on public.pc360_business_jobs
 for each row execute function public.pc360_guard_assignee_job_update();
