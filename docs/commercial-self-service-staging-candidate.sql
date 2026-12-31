-- Commercial staging candidate only. Do not apply to domestic or production.
-- Reporters are deliberately NOT organisation members and have no direct table access.
create schema if not exists pc360_self_service;
revoke all on schema pc360_self_service from public, anon, authenticated;
grant usage on schema pc360_self_service to authenticated;
create table pc360_self_service.owner_accounts(
 user_id uuid primary key references auth.users(id) on delete cascade,
 org_id uuid not null unique references public.pc360_business_orgs(id) on delete cascade
);
create table pc360_self_service.invites(
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null,
 property_id uuid not null,
 email text not null check(length(email) between 3 and 254),
 expires_at timestamptz not null default now()+interval '7 days',
 accepted_by uuid references auth.users(id) on delete cascade,
 revoked_at timestamptz,
 created_at timestamptz not null default now(),
 foreign key(org_id,property_id) references public.pc360_business_properties(org_id,id) on delete cascade
);
create index on pc360_self_service.invites(accepted_by,property_id) where revoked_at is null;
create index on pc360_self_service.invites(org_id,property_id);
alter table pc360_self_service.owner_accounts enable row level security;
alter table pc360_self_service.invites enable row level security;
revoke all on all tables in schema pc360_self_service from public, anon, authenticated;

create function pc360_self_service.verified_email() returns text
language plpgsql security definer set search_path='' as $$
declare e text;
begin
 select lower(u.email) into e from auth.users u where u.id=auth.uid()
 and u.email_confirmed_at is not null and u.email is not null;
 if e is null then raise exception 'Verified email required' using errcode='42501'; end if;
 return e;
end $$;

create function pc360_self_service.create_owner(p_name text) returns uuid
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); o uuid;
begin
 perform pc360_self_service.verified_email();
 if p_name is null or length(btrim(p_name)) not between 2 and 120 then raise exception 'Enter a business name'; end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,0));
 select org_id into o from pc360_self_service.owner_accounts where user_id=u;
 if found then return o; end if;
 if exists(select 1 from public.pc360_business_members where user_id=u)
 or exists(select 1 from public.pc360_business_operators where user_id=u)
 or exists(select 1 from public.pc360_business_engineers where user_id=u)
 or exists(select 1 from pc360_self_service.invites where accepted_by=u and revoked_at is null)
 then raise exception 'Existing account: contact administrator'; end if;
 insert into public.pc360_business_orgs(name) values(btrim(p_name)) returning id into o;
 insert into public.pc360_business_members(org_id,user_id,role) values(o,u,'manager');
 insert into pc360_self_service.owner_accounts values(u,o);
 return o;
end $$;

create function pc360_self_service.make_invite(p_property uuid,p_email text) returns uuid
language plpgsql security definer set search_path='' as $$
declare o uuid; i uuid; e text:=lower(btrim(p_email));
begin
 perform pc360_self_service.verified_email();
 select p.org_id into o from public.pc360_business_properties p
 join public.pc360_business_members m on m.org_id=p.org_id
 where p.id=p_property and m.user_id=auth.uid() and m.role='manager';
 if o is null then raise exception 'Access denied' using errcode='42501'; end if;
 if e is null or length(e)>254 or e !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Enter a valid email'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_property::text||':'||e,0));
 select id into i from pc360_self_service.invites where org_id=o and property_id=p_property and email=e and revoked_at is null and (accepted_by is not null or expires_at>now()) limit 1;
 if found then return i; end if;
 insert into pc360_self_service.invites(org_id,property_id,email) values(o,p_property,e) returning id into i;
 return i;
end $$;

create function pc360_self_service.accept_invite(p_invite uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare e text:=pc360_self_service.verified_email(); p uuid;
begin
 update pc360_self_service.invites i set accepted_by=auth.uid()
 where i.id=p_invite and i.email=e and i.revoked_at is null
 and ((i.accepted_by is null and i.expires_at>now()) or i.accepted_by=auth.uid())
 returning i.property_id into p;
 if p is null then raise exception 'Invitation unavailable for this account' using errcode='42501'; end if;
 return p;
end $$;

create function pc360_self_service.list_invites(p_property uuid)
returns table(id uuid,email text,expires_at timestamptz,accepted boolean,revoked boolean)
language plpgsql security definer set search_path='' as $$
begin
 perform pc360_self_service.verified_email();
 if not exists(select 1 from public.pc360_business_properties p join public.pc360_business_members m on m.org_id=p.org_id where p.id=p_property and m.user_id=auth.uid() and m.role='manager') then raise exception 'Access denied' using errcode='42501'; end if;
 return query select i.id,i.email,i.expires_at,i.accepted_by is not null,i.revoked_at is not null from pc360_self_service.invites i where i.property_id=p_property order by i.created_at desc;
end $$;

create function pc360_self_service.revoke_invite(p_invite uuid) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 perform pc360_self_service.verified_email();
 update pc360_self_service.invites i set revoked_at=coalesce(i.revoked_at,now())
 where i.id=p_invite and exists(select 1 from public.pc360_business_members m where m.org_id=i.org_id and m.user_id=auth.uid() and m.role='manager');
 return found;
end $$;

create function pc360_self_service.my_locations()
returns table(id uuid,name text)
language plpgsql security definer set search_path='' as $$
begin
 perform pc360_self_service.verified_email();
 return query select distinct p.id,p.name from public.pc360_business_properties p join pc360_self_service.invites i on i.property_id=p.id and i.org_id=p.org_id where i.accepted_by=auth.uid() and i.revoked_at is null order by p.name,p.id;
end $$;

create function pc360_self_service.report_fault(p_property uuid,p_issue text,p_impact text) returns uuid
language plpgsql security definer set search_path='' as $$
declare o uuid; j uuid;
begin
 perform pc360_self_service.verified_email();
 if p_issue is null or length(btrim(p_issue)) not between 1 and 500 or p_impact is null or p_impact not in ('unknown','routine','heating_hot_water','active_leak','safety_concern') then raise exception 'Invalid fault details'; end if;
 select i.org_id into o from pc360_self_service.invites i where i.property_id=p_property and i.accepted_by=auth.uid() and i.revoked_at is null limit 1 for share;
 if o is null then raise exception 'Access denied' using errcode='42501'; end if;
 insert into public.pc360_business_jobs(org_id,property_id,requested_by,issue,status,reported_impact) values(o,p_property,auth.uid(),btrim(p_issue),'New',p_impact) returning id into j;
 return j;
end $$;

create function pc360_self_service.my_faults()
returns table(id uuid,property_id uuid,issue text,status text,created_at timestamptz)
language plpgsql security definer set search_path='' as $$
begin
 perform pc360_self_service.verified_email();
 return query select j.id,j.property_id,j.issue,j.status,j.created_at from public.pc360_business_jobs j
 where j.requested_by=auth.uid() and exists(select 1 from pc360_self_service.invites i where i.org_id=j.org_id and i.property_id=j.property_id and i.accepted_by=auth.uid() and i.revoked_at is null) order by j.created_at desc limit 100;
end $$;
revoke all on all functions in schema pc360_self_service from public,anon,authenticated;
grant execute on function pc360_self_service.create_owner(text) to authenticated;
create function public.pc360_ss_create_owner(p_name text) returns uuid language sql security invoker set search_path='' as $$ select pc360_self_service.create_owner(p_name) $$;
revoke all on function public.pc360_ss_create_owner(text) from public,anon,authenticated;
grant execute on function public.pc360_ss_create_owner(text) to authenticated;
grant execute on function pc360_self_service.make_invite(uuid,text) to authenticated;
create function public.pc360_ss_make_invite(p_property uuid,p_email text) returns uuid language sql security invoker set search_path='' as $$ select pc360_self_service.make_invite(p_property,p_email) $$;
revoke all on function public.pc360_ss_make_invite(uuid,text) from public,anon,authenticated;
grant execute on function public.pc360_ss_make_invite(uuid,text) to authenticated;
grant execute on function pc360_self_service.accept_invite(uuid) to authenticated;
create function public.pc360_ss_accept_invite(p_invite uuid) returns uuid language sql security invoker set search_path='' as $$ select pc360_self_service.accept_invite(p_invite) $$;
revoke all on function public.pc360_ss_accept_invite(uuid) from public,anon,authenticated;
grant execute on function public.pc360_ss_accept_invite(uuid) to authenticated;
grant execute on function pc360_self_service.list_invites(uuid) to authenticated;
create function public.pc360_ss_list_invites(p_property uuid) returns table(id uuid,email text,expires_at timestamptz,accepted boolean,revoked boolean) language sql security invoker set search_path='' as $$ select * from pc360_self_service.list_invites(p_property) $$;
revoke all on function public.pc360_ss_list_invites(uuid) from public,anon,authenticated;
grant execute on function public.pc360_ss_list_invites(uuid) to authenticated;
grant execute on function pc360_self_service.revoke_invite(uuid) to authenticated;
create function public.pc360_ss_revoke_invite(p_invite uuid) returns boolean language sql security invoker set search_path='' as $$ select pc360_self_service.revoke_invite(p_invite) $$;
revoke all on function public.pc360_ss_revoke_invite(uuid) from public,anon,authenticated;
grant execute on function public.pc360_ss_revoke_invite(uuid) to authenticated;
grant execute on function pc360_self_service.my_locations() to authenticated;
create function public.pc360_ss_my_locations() returns table(id uuid,name text) language sql security invoker set search_path='' as $$ select * from pc360_self_service.my_locations() $$;
revoke all on function public.pc360_ss_my_locations() from public,anon,authenticated;
grant execute on function public.pc360_ss_my_locations() to authenticated;
grant execute on function pc360_self_service.report_fault(uuid,text,text) to authenticated;
create function public.pc360_ss_report_fault(p_property uuid,p_issue text,p_impact text) returns uuid language sql security invoker set search_path='' as $$ select pc360_self_service.report_fault(p_property,p_issue,p_impact) $$;
revoke all on function public.pc360_ss_report_fault(uuid,text,text) from public,anon,authenticated;
grant execute on function public.pc360_ss_report_fault(uuid,text,text) to authenticated;
grant execute on function pc360_self_service.my_faults() to authenticated;
create function public.pc360_ss_my_faults() returns table(id uuid,property_id uuid,issue text,status text,created_at timestamptz) language sql security invoker set search_path='' as $$ select * from pc360_self_service.my_faults() $$;
revoke all on function public.pc360_ss_my_faults() from public,anon,authenticated;
grant execute on function public.pc360_ss_my_faults() to authenticated;
