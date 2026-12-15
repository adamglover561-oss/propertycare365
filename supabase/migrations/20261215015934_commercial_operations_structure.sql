-- Commercial visit accounting. Record the first verified payment per invoice.
create schema pc360_ops;
revoke all on schema pc360_ops from public,anon;
grant usage on schema pc360_ops to authenticated,service_role;
create table pc360_ops.receipts(invoice text primary key,org_id uuid not null,attempt uuid not null,amount integer not null,received timestamptz not null default now());
create index pc360_receipts_account on pc360_ops.receipts(org_id,attempt,received);
create table pc360_ops.decisions(job_id uuid primary key references public.pc360_business_jobs on delete cascade,
 mode text not null check(mode in ('callout','service','separate')), reason text not null,authorised_by uuid not null,changed_at timestamptz not null default now());
create table pc360_ops.visits(job_id uuid primary key references public.pc360_business_jobs on delete cascade,
 org_id uuid not null,attempt uuid,cycle date,kind text not null,used_at timestamptz);
create index pc360_ops_pool on pc360_ops.visits(attempt,cycle,kind);
create table pc360_ops.slots(job_id uuid primary key references public.pc360_business_jobs on delete cascade,
 engineer uuid not null, starts timestamptz,unique(engineer,starts));
create table pc360_ops.notices(id uuid primary key default gen_random_uuid(),org_id uuid not null,recipient uuid not null,
 topic text not null,unique_key text not null,job_id uuid,property_id uuid,due date,booked_at timestamptz,created timestamptz not null default now(),
 unique(recipient,org_id,topic,unique_key));
create index pc360_ops_notices_by_user on pc360_ops.notices(recipient,org_id,created desc);
create index pc360_ops_notices_job on pc360_ops.notices(job_id,topic);
create table pc360_ops.reports(org_id uuid not null,month_start date not null,summary jsonb not null,primary key(org_id,month_start));
create table pc360_ops.ack(job_id uuid primary key references public.pc360_business_jobs on delete cascade,operator uuid not null,seen_at timestamptz not null default now());
alter table pc360_ops.receipts enable row level security;
alter table pc360_ops.visits enable row level security;
alter table pc360_ops.decisions enable row level security;
alter table pc360_ops.slots enable row level security;
alter table pc360_ops.notices enable row level security;
alter table pc360_ops.reports enable row level security;
alter table pc360_ops.ack enable row level security;
revoke all on all tables in schema pc360_ops from public,anon,authenticated;
