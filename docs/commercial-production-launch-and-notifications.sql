-- Production only. No external sends or new owner enrolment until separately enabled.
create table pc360_launch.settings (
 singleton boolean primary key default true check(singleton),
 enrolment_open boolean not null default false
);
alter table pc360_launch.settings enable row level security;
revoke all on pc360_launch.settings from public,anon,authenticated;
insert into pc360_launch.settings default values;

create function pc360_launch.enrolment_status() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((select enrolment_open from pc360_launch.settings where singleton),false)
$$;
revoke all on function pc360_launch.enrolment_status() from public,anon,authenticated;
grant execute on function pc360_launch.enrolment_status() to authenticated;
create function public.pc360_prod_enrolment_status() returns boolean language sql stable security invoker set search_path='' as $$ select pc360_launch.enrolment_status() $$;
revoke all on function public.pc360_prod_enrolment_status() from public,anon,authenticated;
grant execute on function public.pc360_prod_enrolment_status() to authenticated;
create or replace function pc360_launch.can_create_owner() returns boolean language plpgsql security definer set search_path='' as $$
declare e text;
begin
 e:=pc360_self_service.verified_email();
 return pc360_launch.enrolment_status() and exists(select 1 from pc360_launch.owner_approvals a where a.email=e and a.revoked_at is null and a.claimed_org is null);
end $$;
create or replace function pc360_self_service.create_owner(p_name text) returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); o uuid; e text; a pc360_launch.owner_approvals%rowtype;
begin
 e:=pc360_self_service.verified_email();
 if p_name is null or length(btrim(p_name)) not between 2 and 120 then raise exception 'Enter a business name';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,0));
 select org_id into o from pc360_self_service.owner_accounts where user_id=u;
 if found then return o;end if;
 if not pc360_launch.enrolment_status() then raise exception 'Customer enrolment is not open' using errcode='42501';end if;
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
create schema pc360_notify;
revoke all on schema pc360_notify from public,anon,authenticated;
grant usage on schema pc360_notify to service_role,authenticated;
create table pc360_notify.settings (
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false,
 token_hash bytea not null,
 site_url text not null check(site_url='https://propertycare360-commercial.onrender.com')
);
create table pc360_notify.outbox (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.pc360_business_orgs(id) on delete cascade,
 kind text not null check(kind in ('fault','invitation')),
 event_id uuid not null,
 state text not null default 'queued' check(state in ('queued','processing','provider_accepted','provider_rejected','provider_unknown','sender_unconfigured','cancelled')),
 created_at timestamptz not null default now(),lease uuid,leased_at timestamptz,finished_at timestamptz,provider_ref text,
 unique(kind,event_id)
);
alter table pc360_notify.settings enable row level security;
alter table pc360_notify.outbox enable row level security;
revoke all on all tables in schema pc360_notify from public,anon,authenticated;
grant select on pc360_notify.settings to service_role;
grant select,update on pc360_notify.outbox to service_role;
grant select on pc360_self_service.invites to service_role;
grant usage on schema pc360_self_service,pc360_prod_admin to service_role;
grant select on pc360_prod_admin.bootstrap to service_role;
grant select(id,email,email_confirmed_at) on auth.users to service_role;
create index pc360_prod_notify_queue on pc360_notify.outbox(state,created_at);
create function pc360_notify.enqueue() returns trigger language plpgsql security definer set search_path='' as $$
declare k text;
begin
 k:=case when TG_TABLE_NAME='pc360_business_jobs' then 'fault' when TG_TABLE_NAME='invites' then 'invitation' end;
 if k is not null then
 insert into pc360_notify.outbox(org_id,kind,event_id) values(new.org_id,k,new.id) on conflict(kind,event_id) do nothing;
 end if;return new;
end $$;
revoke all on function pc360_notify.enqueue() from public,anon,authenticated;
create trigger pc360_prod_fault_notify after insert on public.pc360_business_jobs for each row execute function pc360_notify.enqueue();
create trigger pc360_prod_invite_notify after insert on pc360_self_service.invites for each row execute function pc360_notify.enqueue();
create function public.pc360_prod_notify_claim(p_token text)
returns table(id uuid,lease uuid,kind text,event_id uuid,recipient text,site_url text)
language plpgsql security invoker set search_path='' as $$
begin
 if p_token is null or length(p_token)<>72 or not exists(select 1 from pc360_notify.settings s where s.enabled and s.token_hash=sha256(convert_to(p_token,'UTF8'))) then return;end if;
 perform pg_advisory_xact_lock(hashtextextended('pc360-prod-notification-worker',0));
 update pc360_notify.outbox o set state='provider_unknown',finished_at=now() where o.state='processing' and o.leased_at<now()-interval '3 minutes';
 update pc360_notify.outbox o set state='cancelled',finished_at=now()
 where o.state='queued' and (o.created_at<now()-interval '24 hours' or
 (o.kind='invitation' and not exists(select 1 from pc360_self_service.invites i where i.id=o.event_id and i.org_id=o.org_id and i.revoked_at is null and i.accepted_by is null and i.expires_at>now())) or
 (o.kind='fault' and not exists(select 1 from public.pc360_business_jobs j where j.id=o.event_id and j.org_id=o.org_id and j.status not in ('Completed','Cancelled'))));
 -- Controlled initial limit: 100 attempts daily globally, 30 per org, 10 invites per org.
 if (select count(*) from pc360_notify.outbox where leased_at>now()-interval '24 hours')>=100 then return;end if;
 return query with candidate as (
 select o.id,case when o.kind='fault' then lower(a.email) else lower(i.email) end as target,s.site_url
 from pc360_notify.outbox o
 cross join pc360_notify.settings s
 join pc360_prod_admin.bootstrap b on b.singleton
 join auth.users a on a.id=b.claimed_user and a.email_confirmed_at is not null and a.email is not null
 join public.pc360_business_operators op on op.user_id=a.id
 left join pc360_self_service.invites i on o.kind='invitation' and i.id=o.event_id and i.org_id=o.org_id
 where o.state='queued' and s.enabled and
 (o.kind='fault' or (i.revoked_at is null and i.accepted_by is null and i.expires_at>now() and i.email is not null))
 and (select count(*) from pc360_notify.outbox q where q.org_id=o.org_id and q.leased_at>now()-interval '24 hours')<30
 and (o.kind<>'invitation' or (select count(*) from pc360_notify.outbox q where q.org_id=o.org_id and q.kind='invitation' and q.leased_at>now()-interval '24 hours')<10)
 order by case when o.kind='fault' then 0 else 1 end,o.created_at,o.id limit 1 for update of o skip locked
 ),claimed as (
 update pc360_notify.outbox o set state='processing',lease=gen_random_uuid(),leased_at=now() from candidate c where o.id=c.id returning o.id,o.lease,o.kind,o.event_id
 )
 select c.id,c.lease,c.kind,c.event_id,a.target,a.site_url from claimed c join candidate a on a.id=c.id;
end $$;
create function public.pc360_prod_notify_finish(p_token text,p_id uuid,p_lease uuid,p_state text,p_ref text) returns boolean
language plpgsql security invoker set search_path='' as $$
begin
 if not exists(select 1 from pc360_notify.settings s where s.token_hash=sha256(convert_to(p_token,'UTF8'))) then return false;end if;
 if p_state is null or p_state not in ('provider_accepted','provider_rejected','provider_unknown','sender_unconfigured') then raise exception 'Invalid outcome';end if;
 update pc360_notify.outbox o set state=p_state,provider_ref=left(p_ref,100),finished_at=now() where o.id=p_id and o.lease=p_lease and o.state='processing';return found;
end $$;
revoke all on function public.pc360_prod_notify_claim(text),public.pc360_prod_notify_finish(text,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.pc360_prod_notify_claim(text),public.pc360_prod_notify_finish(text,uuid,uuid,text,text) to service_role;
create function pc360_notify.admin_health() returns table(kind text,state text,total bigint)
language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.pc360_business_operators where user_id=auth.uid()) then raise exception 'Administrator access required' using errcode='42501';end if;
 return query select q.kind,q.state,count(*) from pc360_notify.outbox q group by q.kind,q.state;
end $$;
revoke all on function pc360_notify.admin_health() from public,anon,authenticated;
grant execute on function pc360_notify.admin_health() to authenticated;
create function public.pc360_prod_notification_health() returns table(kind text,state text,total bigint) language sql security invoker set search_path='' as $$ select * from pc360_notify.admin_health() $$;
revoke all on function public.pc360_prod_notification_health() from public,anon,authenticated;
grant execute on function public.pc360_prod_notification_health() to authenticated;
create function pc360_notify.is_enabled() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((select enabled from pc360_notify.settings where singleton),false)
$$;
revoke all on function pc360_notify.is_enabled() from public,anon,authenticated;
grant execute on function pc360_notify.is_enabled() to authenticated;
create function public.pc360_prod_notification_enabled() returns boolean language sql stable security invoker set search_path='' as $$ select pc360_notify.is_enabled() $$;
revoke all on function public.pc360_prod_notification_enabled() from public,anon,authenticated;
grant execute on function public.pc360_prod_notification_enabled() to authenticated;
