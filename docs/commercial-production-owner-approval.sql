-- Production owner onboarding: verified-email approval before any portfolio is created.
create schema pc360_launch;
revoke all on schema pc360_launch from public,anon,authenticated;
grant usage on schema pc360_launch to authenticated;
create table pc360_launch.owner_approvals(
 email text primary key check(length(email) between 3 and 254),
 approved_by uuid not null references auth.users(id),
 approved_at timestamptz not null default now(),
 revoked_at timestamptz,
 claimed_org uuid references public.pc360_business_orgs(id)
);
alter table pc360_launch.owner_approvals enable row level security;
revoke all on pc360_launch.owner_approvals from public,anon,authenticated;
create function pc360_launch.approve_owner(p_email text) returns boolean language plpgsql security definer set search_path='' as $$
declare e text:=lower(btrim(p_email)); u uuid:=auth.uid();
begin
 if not exists(select 1 from public.pc360_business_operators o join auth.users a on a.id=o.user_id where o.user_id=u and a.email_confirmed_at is not null) then raise exception 'Administrator access required' using errcode='42501'; end if;
 if e is null or length(e)>254 or e !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Enter a valid email';end if;
 insert into pc360_launch.owner_approvals(email,approved_by) values(e,u)
 on conflict(email) do update set approved_by=u,approved_at=now(),revoked_at=null where pc360_launch.owner_approvals.claimed_org is null;
 return true;
end $$;
create function pc360_launch.list_owners() returns table(email text,approved_at timestamptz,claimed_org uuid,revoked boolean)
language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.pc360_business_operators where user_id=auth.uid()) then raise exception 'Administrator access required' using errcode='42501';end if;
 return query select a.email,a.approved_at,a.claimed_org,a.revoked_at is not null from pc360_launch.owner_approvals a order by a.approved_at desc limit 250;
end $$;
create function pc360_launch.revoke_owner(p_email text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.pc360_business_operators where user_id=auth.uid()) then raise exception 'Administrator access required' using errcode='42501';end if;
 update pc360_launch.owner_approvals set revoked_at=now() where email=lower(btrim(p_email)) and claimed_org is null;
 return found;
end $$;
create function pc360_launch.can_create_owner() returns boolean language plpgsql security definer set search_path='' as $$
declare e text;
begin
 e:=pc360_self_service.verified_email();
 return exists(select 1 from pc360_launch.owner_approvals a where a.email=e and a.revoked_at is null and a.claimed_org is null);
end $$;
create or replace function pc360_self_service.create_owner(p_name text) returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); o uuid; e text; a pc360_launch.owner_approvals%rowtype;
begin
 e:=pc360_self_service.verified_email();
 if p_name is null or length(btrim(p_name)) not between 2 and 120 then raise exception 'Enter a business name';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,0));
 select org_id into o from pc360_self_service.owner_accounts where user_id=u;
 if found then return o;end if;
 select * into a from pc360_launch.owner_approvals where email=e for update;
 if not found or a.revoked_at is not null or a.claimed_org is not null then raise exception 'Business activation requires administrator approval' using errcode='42501';end if;
 if exists(select 1 from public.pc360_business_members where user_id=u)
 or exists(select 1 from public.pc360_business_operators where user_id=u)
 or exists(select 1 from public.pc360_business_engineers where user_id=u)
 or exists(select 1 from pc360_self_service.invites where accepted_by=u and revoked_at is null)
 then raise exception 'Existing account: contact administrator';end if;
 insert into public.pc360_business_orgs(name) values(btrim(p_name)) returning id into o;
 insert into public.pc360_business_members(org_id,user_id,role) values(o,u,'manager');
 insert into pc360_self_service.owner_accounts values(u,o);
 update pc360_launch.owner_approvals set claimed_org=o where email=e;
 return o;
end $$;
revoke all on function pc360_launch.approve_owner(text),pc360_launch.list_owners(),pc360_launch.revoke_owner(text),pc360_launch.can_create_owner() from public,anon,authenticated;
grant execute on function pc360_launch.approve_owner(text),pc360_launch.list_owners(),pc360_launch.revoke_owner(text),pc360_launch.can_create_owner() to authenticated;
create function public.pc360_prod_approve_owner(p_email text) returns boolean language sql security invoker set search_path='' as $$ select pc360_launch.approve_owner(p_email) $$;
create function public.pc360_prod_list_owners() returns table(email text,approved_at timestamptz,claimed_org uuid,revoked boolean) language sql security invoker set search_path='' as $$ select * from pc360_launch.list_owners() $$;
create function public.pc360_prod_revoke_owner(p_email text) returns boolean language sql security invoker set search_path='' as $$ select pc360_launch.revoke_owner(p_email) $$;
create function public.pc360_prod_can_create_owner() returns boolean language sql security invoker set search_path='' as $$ select pc360_launch.can_create_owner() $$;
revoke all on function public.pc360_prod_approve_owner(text),public.pc360_prod_list_owners(),public.pc360_prod_revoke_owner(text),public.pc360_prod_can_create_owner() from public,anon,authenticated;
grant execute on function public.pc360_prod_approve_owner(text),public.pc360_prod_list_owners(),public.pc360_prod_revoke_owner(text),public.pc360_prod_can_create_owner() to authenticated;
