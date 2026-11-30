-- Staging only; apply after existing business jobs schema.
begin;
alter table public.pc360_business_properties add column postcode text check(postcode is null or char_length(postcode)<=10);
grant update(postcode) on public.pc360_business_properties to authenticated;
create table public.pc360_business_work_logs(
 job_id uuid primary key references public.pc360_business_jobs(id) on delete cascade,
 labour_minutes integer not null default 0 check(labour_minutes between 0 and 10080),
 travel_minutes integer not null default 0 check(travel_minutes between 0 and 10080),
 admin_minutes integer not null default 0 check(admin_minutes between 0 and 10080),
 hourly_cost_pence integer not null default 0 check(hourly_cost_pence between 0 and 100000),
 materials_pence integer not null default 0 check(materials_pence between 0 and 10000000),
 other_cost_pence integer not null default 0 check(other_cost_pence between 0 and 10000000),
 job_revenue_pence integer not null default 0 check(job_revenue_pence between 0 and 10000000),
 completion_note text not null default '' check(char_length(completion_note)<=2000)
);
alter table public.pc360_business_work_logs enable row level security;
revoke all on public.pc360_business_work_logs from public,anon,authenticated;
grant select,insert on public.pc360_business_work_logs to authenticated;
grant update(labour_minutes,travel_minutes,admin_minutes,hourly_cost_pence,materials_pence,other_cost_pence,job_revenue_pence,completion_note) on public.pc360_business_work_logs to authenticated;
grant select,insert,update,delete on public.pc360_business_work_logs to service_role;
create policy work_logs_operator_read on public.pc360_business_work_logs for select to authenticated using (exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid())));
create policy work_logs_operator_insert on public.pc360_business_work_logs for insert to authenticated with check (exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid())));
create policy work_logs_operator_update on public.pc360_business_work_logs for update to authenticated using (exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid()))) with check (exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid())));
commit;