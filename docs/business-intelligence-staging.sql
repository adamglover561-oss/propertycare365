-- PC360 Business staging ONLY; review before production.
alter table public.pc360_business_jobs
 add column guest_arrival date,
 add column reported_impact text not null default 'unknown' check (reported_impact in ('unknown','routine','heating_hot_water','active_leak','safety_concern')),
 add column appliance_model text check (char_length(appliance_model)<=160),
 add column fault_code text check (char_length(fault_code)<=80),
 add column fault_context text check (char_length(fault_context)<=500);
grant insert(guest_arrival,reported_impact,appliance_model,fault_code,fault_context) on public.pc360_business_jobs to authenticated;

-- Immutable single-quote pilot: one quote per job; revisions require a future versioned workflow.
create table public.pc360_business_quotes (
 id uuid primary key default gen_random_uuid(),
 job_id uuid not null unique references public.pc360_business_jobs(id),
 scope text not null check(char_length(trim(scope)) between 1 and 1000),
 total_pence integer not null check(total_pence between 1 and 10000000),
 quoted_by uuid not null default auth.uid() references auth.users(id),
 created_at timestamptz not null default now()
);
create table public.pc360_business_quote_decisions (
 quote_id uuid primary key references public.pc360_business_quotes(id),
 decision text not null check(decision in ('approved','declined')),
 decided_by uuid not null default auth.uid() references auth.users(id),
 created_at timestamptz not null default now()
);
alter table public.pc360_business_quotes enable row level security;
alter table public.pc360_business_quote_decisions enable row level security;
revoke all on public.pc360_business_quotes,public.pc360_business_quote_decisions from public,anon,authenticated;
grant select on public.pc360_business_quotes,public.pc360_business_quote_decisions to authenticated;
grant insert(job_id,scope,total_pence) on public.pc360_business_quotes to authenticated;
grant insert(quote_id,decision) on public.pc360_business_quote_decisions to authenticated;
grant select,insert on public.pc360_business_quotes,public.pc360_business_quote_decisions to service_role;
create policy quotes_read on public.pc360_business_quotes for select to authenticated using (
 exists(select 1 from public.pc360_business_jobs j where j.id=job_id)
);
create policy quotes_operator_insert on public.pc360_business_quotes for insert to authenticated with check (
 quoted_by=(select auth.uid()) and exists(select 1 from public.pc360_business_operators where user_id=(select auth.uid()))
 and exists(select 1 from public.pc360_business_jobs j where j.id=job_id and j.status not in ('Completed','Cancelled'))
);
create policy decisions_read on public.pc360_business_quote_decisions for select to authenticated using (
 exists(select 1 from public.pc360_business_quotes q where q.id=quote_id)
);
create policy decisions_manager_insert on public.pc360_business_quote_decisions for insert to authenticated with check (
 decided_by=(select auth.uid()) and exists(
 select 1 from public.pc360_business_quotes q join public.pc360_business_jobs j on j.id=q.job_id
 join public.pc360_business_members m on m.org_id=j.org_id
 where q.id=quote_id and j.status not in ('Completed','Cancelled') and m.user_id=(select auth.uid()) and m.role='manager'
 )
);
