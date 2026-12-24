-- Staging only. Operator bootstrap is deliberately specific to the verified test account; review before any other deployment.
begin;
create table public.pc360_business_operators (
 user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.pc360_business_operators enable row level security;
revoke all on public.pc360_business_operators from public,anon,authenticated;
grant select on public.pc360_business_operators to authenticated;
grant select,insert,delete on public.pc360_business_operators to service_role;
create policy operator_self on public.pc360_business_operators for select to authenticated using (user_id=(select auth.uid()));
insert into public.pc360_business_operators(user_id) select u.id from auth.users u join public.pc360_business_members m on m.user_id=u.id where lower(u.email)='adamglover91@hotmail.com' and u.email_confirmed_at is not null and m.org_id='341c3ec8-08b5-413e-8ea5-fe918c784451' and m.role='manager' on conflict do nothing;
create table public.pc360_business_jobs (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null,
 property_id uuid not null,
 requested_by uuid not null default auth.uid() references auth.users(id),
 issue text not null check(char_length(trim(issue)) between 1 and 500),
 status text not null default 'New' check(status in ('New','Planned','In progress','Completed','Cancelled')),
 appointment_at timestamptz,
 created_at timestamptz not null default now(),
 foreign key(org_id,property_id) references public.pc360_business_properties(org_id,id)
);
create index business_jobs_org_created on public.pc360_business_jobs(org_id,created_at desc);
create index business_jobs_property on public.pc360_business_jobs(org_id,property_id);
create index business_jobs_requested_by on public.pc360_business_jobs(requested_by);
alter table public.pc360_business_jobs enable row level security;
revoke all on public.pc360_business_jobs from public,anon,authenticated;
grant select on public.pc360_business_jobs to authenticated;
grant insert(org_id,property_id,issue) on public.pc360_business_jobs to authenticated;
grant update(status,appointment_at) on public.pc360_business_jobs to authenticated;
grant select,insert,update,delete on public.pc360_business_jobs to service_role;
create policy operator_read_orgs on public.pc360_business_orgs for select to authenticated using (exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid())));
create policy operator_read_properties on public.pc360_business_properties for select to authenticated using (exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid())));
create policy jobs_read on public.pc360_business_jobs for select to authenticated using (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_jobs.org_id and m.user_id=(select auth.uid())) or exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid())));
create policy jobs_create on public.pc360_business_jobs for insert to authenticated with check (requested_by=(select auth.uid()) and status='New' and appointment_at is null and exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_jobs.org_id and m.user_id=(select auth.uid()) and m.role='manager'));
create policy jobs_operator_update on public.pc360_business_jobs for update to authenticated using (exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid()))) with check (exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid())));
commit;