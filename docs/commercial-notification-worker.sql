-- Commercial notification worker candidate. Staging deployment only.
-- No backfill; existing test queues and historical customer data are never copied.
create schema pc360_notify;
revoke all on schema pc360_notify from public,anon,authenticated;
grant usage on schema pc360_notify to service_role;
create table pc360_notify.settings(
 singleton boolean primary key default true check(singleton),
 token_hash bytea not null,
 site_url text not null check(site_url like 'https://%'),
 enabled boolean not null default false
);
create table pc360_notify.routes(
 org_id uuid primary key references public.pc360_business_orgs(id) on delete cascade,
 admin_user uuid not null references auth.users(id) on delete cascade,
 test_only boolean not null default true,
 enabled boolean not null default false,
 created_at timestamptz not null default now()
);
create table pc360_notify.outbox(
 id uuid primary key default gen_random_uuid(),
 kind text not null check(kind in ('fault','invitation')),
 event_id uuid not null,
 org_id uuid not null references public.pc360_business_orgs(id) on delete cascade,
 state text not null default 'queued' check(state in ('queued','processing','provider_accepted','provider_rejected','provider_unknown','sender_unconfigured','cancelled')),
 created_at timestamptz not null default now(),
 lease uuid,
 leased_at timestamptz,
 finished_at timestamptz,
 provider_ref text,
 unique(kind,event_id)
);
create index on pc360_notify.outbox(state,created_at);
alter table pc360_notify.settings enable row level security;
alter table pc360_notify.routes enable row level security;
alter table pc360_notify.outbox enable row level security;
revoke all on all tables in schema pc360_notify from public,anon,authenticated;
grant select on pc360_notify.settings,pc360_notify.routes to service_role;
grant select,update on pc360_notify.outbox to service_role;
grant select on pc360_self_service.invites to service_role;
grant select(id,email,email_confirmed_at) on auth.users to service_role;
create function pc360_notify.enqueue() returns trigger language plpgsql security definer set search_path='' as $$
declare k text; begin
 k:=case when TG_TABLE_NAME='pc360_business_jobs' then 'fault' when TG_TABLE_NAME='invites' then 'invitation' end;
 if k is not null and exists(select 1 from pc360_notify.routes r where r.org_id=new.org_id and r.enabled)
 and exists(select 1 from pc360_notify.settings s where s.enabled) then
  insert into pc360_notify.outbox(kind,event_id,org_id) values(k,new.id,new.org_id) on conflict(kind,event_id) do nothing;
 end if;
 return new;
end $$;
revoke all on function pc360_notify.enqueue() from public,anon,authenticated;
create trigger pc360_auto_fault_enqueue after insert on public.pc360_business_jobs for each row execute function pc360_notify.enqueue();
create trigger pc360_auto_invite_enqueue after insert on pc360_self_service.invites for each row execute function pc360_notify.enqueue();

create function public.pc360_notify_claim(p_token text)
returns table(id uuid,lease uuid,kind text,event_id uuid,recipient text,site_url text,test_only boolean)
language plpgsql security invoker set search_path='' as $$
begin
 if p_token is null or length(p_token)<>72 or not exists(select 1 from pc360_notify.settings s where s.enabled and s.token_hash=sha256(convert_to(p_token,'UTF8'))) then return;end if;
 perform pg_advisory_xact_lock(hashtextextended('pc360-notification-worker',0));
 update pc360_notify.outbox o set state='provider_unknown',finished_at=now() where o.state='processing' and o.leased_at<now()-interval '3 minutes';
 update pc360_notify.outbox o set state='cancelled',finished_at=now()
 where o.state='queued' and (o.created_at<now()-interval '24 hours' or not exists(select 1 from pc360_notify.routes r where r.org_id=o.org_id and r.enabled)
 or (o.kind='invitation' and not exists(select 1 from pc360_self_service.invites i where i.id=o.event_id and i.org_id=o.org_id and i.revoked_at is null and i.accepted_by is null and i.expires_at>now()))
 or (o.kind='fault' and not exists(select 1 from public.pc360_business_jobs j where j.id=o.event_id and j.org_id=o.org_id)));
 -- Staging hard limit: twenty attempted notifications per rolling day; retain queued records for manual review.
 if (select count(*) from pc360_notify.outbox o where o.leased_at>now()-interval '24 hours')>=20 then return;end if;
 return query with candidate as (
 select o.id,case when o.kind='fault' then lower(u.email) else lower(i.email) end as target,s.site_url,r.test_only
 from pc360_notify.outbox o join pc360_notify.routes r on r.org_id=o.org_id and r.enabled
 join auth.users u on u.id=r.admin_user and u.email_confirmed_at is not null and u.email is not null
 join public.pc360_business_operators op on op.user_id=u.id
 cross join pc360_notify.settings s
 left join pc360_self_service.invites i on o.kind='invitation' and i.id=o.event_id and i.org_id=o.org_id
 where o.state='queued' and s.enabled
 and (o.kind='fault' or (i.revoked_at is null and i.accepted_by is null and i.expires_at>now() and i.email is not null))
 -- Staging never sends to any address other than the verified administrator.
 and (not r.test_only or o.kind='fault' or lower(i.email)=lower(u.email))
 order by o.created_at,o.id limit 1 for update of o skip locked
 ),claimed as (
 update pc360_notify.outbox o set state='processing',lease=gen_random_uuid(),leased_at=now()
 from candidate c where o.id=c.id returning o.id,o.lease,o.kind,o.event_id
 )
 select c.id,c.lease,c.kind,c.event_id,a.target,a.site_url,a.test_only from claimed c join candidate a on a.id=c.id;
end $$;
create function public.pc360_notify_finish(p_token text,p_id uuid,p_lease uuid,p_state text,p_ref text)
returns boolean language plpgsql security invoker set search_path='' as $$
begin
 if not exists(select 1 from pc360_notify.settings s where s.token_hash=sha256(convert_to(p_token,'UTF8'))) then return false;end if;
 if p_state is null or p_state not in ('provider_accepted','provider_rejected','provider_unknown','sender_unconfigured') then raise exception 'Invalid outcome';end if;
 update pc360_notify.outbox o set state=p_state,provider_ref=left(p_ref,100),finished_at=now()
 where o.id=p_id and o.lease=p_lease and o.state='processing';return found;
end $$;
revoke all on function public.pc360_notify_claim(text),public.pc360_notify_finish(text,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.pc360_notify_claim(text),public.pc360_notify_finish(text,uuid,uuid,text,text) to service_role;
-- New admin status endpoint, with no message bodies, email addresses or tokens exposed.
create function pc360_notify.admin_health() returns table(kind text,state text,total bigint)
language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.pc360_business_operators o where o.user_id=auth.uid()) then raise exception 'Administrator access required' using errcode='42501';end if;
 return query select q.kind,q.state,count(*) from pc360_notify.outbox q group by q.kind,q.state;
end $$;
revoke all on function pc360_notify.admin_health() from public,anon,authenticated;
grant usage on schema pc360_notify to authenticated;
grant execute on function pc360_notify.admin_health() to authenticated;
create function public.pc360_notify_admin_health() returns table(kind text,state text,total bigint)
language sql security invoker set search_path='' as $$ select * from pc360_notify.admin_health() $$;
revoke all on function public.pc360_notify_admin_health() from public,anon,authenticated;
grant execute on function public.pc360_notify_admin_health() to authenticated;
