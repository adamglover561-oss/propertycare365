-- REVIEW CANDIDATE ONLY. Do not run on production before staging tests.
-- Organisation membership is provisioned by a trusted administrator; no client self-enrolment.
begin;
create table public.pc360_business_orgs (
 id uuid primary key default gen_random_uuid(),
 name text not null check (char_length(trim(name)) between 1 and 150),
 created_at timestamptz not null default now()
);
create table public.pc360_business_members (
 org_id uuid not null references public.pc360_business_orgs(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null check (role in ('manager','viewer')),
 primary key(org_id,user_id)
);
create index pc360_business_members_user on public.pc360_business_members(user_id);
create table public.pc360_business_properties (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.pc360_business_orgs(id) on delete cascade,
 name text not null check (char_length(trim(name)) between 1 and 150),
 property_type text not null check (property_type in ('rental','holiday_let','commercial')),
 fuel text not null default 'unknown' check (fuel in ('gas','lpg','oil','electric','other','unknown')),
 unique(org_id,id)
);
create table public.pc360_business_inspections (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null,
 property_id uuid not null,
 kind text not null check (kind in ('boiler_service','gas_safety','electrical','other')),
 confirmed_due_date date,
 evidence_note text check (char_length(evidence_note)<=1000),
 check (confirmed_due_date is null or nullif(trim(evidence_note),'') is not null),
 foreign key(org_id,property_id) references public.pc360_business_properties(org_id,id),
 unique(org_id,id)
);
create table public.pc360_business_certificates (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null,
 inspection_id uuid not null,
 title text not null check (char_length(trim(title)) between 1 and 150),
 created_at timestamptz not null default now(),
 foreign key(org_id,inspection_id) references public.pc360_business_inspections(org_id,id),
 unique(org_id,id)
);
-- Authorisation uses database memberships, never editable user metadata.
alter table public.pc360_business_orgs enable row level security;
alter table public.pc360_business_members enable row level security;
alter table public.pc360_business_properties enable row level security;
alter table public.pc360_business_inspections enable row level security;
alter table public.pc360_business_certificates enable row level security;
revoke all on public.pc360_business_orgs, public.pc360_business_members, public.pc360_business_properties, public.pc360_business_inspections, public.pc360_business_certificates from public, anon, authenticated;
grant select on public.pc360_business_orgs, public.pc360_business_members to authenticated;
grant select,insert on public.pc360_business_properties, public.pc360_business_inspections, public.pc360_business_certificates to authenticated;
grant update(name,property_type,fuel) on public.pc360_business_properties to authenticated;
grant update(kind,confirmed_due_date,evidence_note) on public.pc360_business_inspections to authenticated;
grant select,insert,update,delete on public.pc360_business_orgs, public.pc360_business_members, public.pc360_business_properties, public.pc360_business_inspections, public.pc360_business_certificates to service_role;
create policy business_self_membership on public.pc360_business_members for select to authenticated using (user_id=(select auth.uid()));
create policy business_org_read on public.pc360_business_orgs for select to authenticated using (exists(select 1 from public.pc360_business_members m where m.org_id=id and m.user_id=(select auth.uid())));
create policy business_properties_read on public.pc360_business_properties for select to authenticated using (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_properties.org_id and m.user_id=(select auth.uid())));
create policy business_properties_insert on public.pc360_business_properties for insert to authenticated with check (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_properties.org_id and m.user_id=(select auth.uid()) and m.role='manager'));
create policy business_inspections_read on public.pc360_business_inspections for select to authenticated using (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_inspections.org_id and m.user_id=(select auth.uid())));
create policy business_inspections_insert on public.pc360_business_inspections for insert to authenticated with check (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_inspections.org_id and m.user_id=(select auth.uid()) and m.role='manager'));
create policy business_certificates_read on public.pc360_business_certificates for select to authenticated using (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_certificates.org_id and m.user_id=(select auth.uid())));
create policy business_certificates_insert on public.pc360_business_certificates for insert to authenticated with check (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_certificates.org_id and m.user_id=(select auth.uid()) and m.role='manager'));
create policy business_properties_update on public.pc360_business_properties for update to authenticated using (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_properties.org_id and m.user_id=(select auth.uid()) and m.role='manager')) with check (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_properties.org_id and m.user_id=(select auth.uid()) and m.role='manager'));
create policy business_inspections_update on public.pc360_business_inspections for update to authenticated using (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_inspections.org_id and m.user_id=(select auth.uid()) and m.role='manager')) with check (exists(select 1 from public.pc360_business_members m where m.org_id=pc360_business_inspections.org_id and m.user_id=(select auth.uid()) and m.role='manager'));
-- PDFs only, immutable files. Upload metadata first, then exactly org_id/certificate_id.pdf.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('pc360-business-certificates','pc360-business-certificates',false,10485760,array['application/pdf']);
create policy business_cert_read on storage.objects for select to authenticated using (
 bucket_id='pc360-business-certificates' and exists(
 select 1 from public.pc360_business_certificates c join public.pc360_business_members m on m.org_id=c.org_id
 where storage.objects.name=c.org_id::text||'/'||c.id::text||'.pdf' and m.user_id=(select auth.uid())));
create policy business_cert_upload on storage.objects for insert to authenticated with check (
 bucket_id='pc360-business-certificates' and exists(
 select 1 from public.pc360_business_certificates c join public.pc360_business_members m on m.org_id=c.org_id
 where storage.objects.name=c.org_id::text||'/'||c.id::text||'.pdf' and m.user_id=(select auth.uid()) and m.role='manager'));
-- Notification outbox deliberately not exposed to browser clients.
create table public.pc360_business_reminder_outbox(
 inspection_id uuid not null references public.pc360_business_inspections(id),
 due_date date not null,
 lead_days integer not null check(lead_days in (60,30,14,7,0)),
 status text not null default 'pending' check(status in ('pending','sending','sent','failed','cancelled')),
 created_at timestamptz not null default now(),
 sent_at timestamptz,
 primary key(inspection_id,due_date,lead_days)
);
alter table public.pc360_business_reminder_outbox enable row level security;
revoke all on public.pc360_business_reminder_outbox from public,anon,authenticated;
grant select,insert,update on public.pc360_business_reminder_outbox to service_role;
commit;
