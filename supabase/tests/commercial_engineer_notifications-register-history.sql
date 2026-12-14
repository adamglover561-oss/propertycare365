-- Metadata registration only. Run in the verified Commercial STAGING project
-- after the matching source has been successfully applied and checked.
-- This preserves the full exact source as one text[] entry; it does not replay DDL.
begin;
do $record_history$
begin
 if to_regclass('pc360_notify.routes') is null or not exists(select 1 from pc360_notify.settings where site_url='https://propertycare360-business-testing.onrender.com') then
  raise exception 'Run this history registration only on Commercial staging';
 end if;
 if to_regprocedure('public.pc360_operator_assignment_delivery(uuid[])') is null then
  raise exception 'Required applied migration is absent; history not recorded';
 end if;
 if exists(select 1 from supabase_migrations.schema_migrations
  where version='20261213111052' and
   (name is distinct from 'commercial_engineer_notifications' or
    encode(sha256(convert_to(array_to_string(statements,''),'UTF8')),'hex') is distinct from '7d7e107595a99a978538ba1bc3ee07d53c1439d548e1f785a455409c8728ac13')) then
  raise exception 'Existing migration history differs; manual review required';
 end if;
 insert into supabase_migrations.schema_migrations(version,name,statements)
 values('20261213111052','commercial_engineer_notifications',array[$pc360_verified_source$-- Commercial only. Apply after 20261213110844_commercial_engineer_access_and_evidence.sql.
-- No historical assignment backfill and no email is sent by this migration.
begin;
do $$
begin
 if to_regclass('pc360_notify.outbox') is null
 or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='pc360_business_job_assignments' and column_name='assignment_id')
 or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='pc360_business_engineers' and column_name='active') then
  raise exception 'Commercial notification and engineer migrations are required';
 end if;
 if to_regclass('pc360_notify.routes') is null and to_regclass('pc360_prod_admin.bootstrap') is null then
  raise exception 'Known Commercial notification environment required';
 end if;
end $$;

alter table pc360_notify.outbox drop constraint outbox_kind_check;
alter table pc360_notify.outbox add constraint outbox_kind_check check(kind in ('fault','invitation','assignment'));
-- A revoked assignment can race an external provider request. Preserve uncertainty instead
-- of claiming that an already-started request was definitely never accepted.
alter table pc360_notify.outbox add column send_attempted_at timestamptz;
grant select(banned_until) on auth.users to service_role;

create function pc360_notify.assignment_enqueue() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_org uuid; v_staging boolean:=to_regclass('pc360_notify.routes') is not null;
begin
 if TG_OP in ('UPDATE','DELETE') then
  if TG_OP='UPDATE' and new.assignment_id=old.assignment_id then return new;end if;
  update pc360_notify.outbox q
   set state=case when q.send_attempted_at is null then 'cancelled' else 'provider_unknown' end,finished_at=now()
   where q.kind='assignment' and q.event_id=old.assignment_id and q.state in ('queued','processing');
 end if;
 if TG_OP='DELETE' then return old;end if;
 select j.org_id into v_org from public.pc360_business_jobs j where j.id=new.job_id;
 if v_org is null then return new;end if;
 -- Production queues transactionally even while sending is paused, like the existing fault queue.
 -- Staging retains its existing explicitly-enabled route and test-only gate.
 if v_staging then
  if not exists(select 1 from pc360_notify.settings s where s.enabled)
   or not exists(select 1 from pc360_notify.routes r where r.org_id=v_org and r.enabled and r.test_only) then return new;end if;
 end if;
 insert into pc360_notify.outbox(org_id,kind,event_id)
  values(v_org,'assignment',new.assignment_id) on conflict(kind,event_id) do nothing;
 return new;
end $$;
revoke all on function pc360_notify.assignment_enqueue() from public,anon,authenticated;
create trigger pc360_assignment_notify after insert or update of engineer_user_id or delete
 on public.pc360_business_job_assignments for each row execute function pc360_notify.assignment_enqueue();

create function pc360_notify.event_valid(p_kind text,p_event_id uuid,p_org_id uuid)
returns boolean language sql stable security invoker set search_path='' as $$
 select case p_kind
 when 'fault' then exists(select 1 from public.pc360_business_jobs j
  where j.id=p_event_id and j.org_id=p_org_id and j.status not in ('Completed','Cancelled'))
 when 'invitation' then exists(select 1 from pc360_self_service.invites i
  where i.id=p_event_id and i.org_id=p_org_id and i.revoked_at is null and i.accepted_by is null and i.expires_at>now())
 when 'assignment' then exists(select 1 from public.pc360_business_job_assignments a
  join public.pc360_business_jobs j on j.id=a.job_id and j.org_id=p_org_id
  join public.pc360_business_engineers e on e.user_id=a.engineer_user_id and e.active
  join auth.users u on u.id=e.user_id and u.email_confirmed_at is not null and u.email is not null and (u.banned_until is null or u.banned_until<=now())
  where a.assignment_id=p_event_id and j.status not in ('Completed','Cancelled'))
 else false end
$$;

-- Private service-role-only resolver. There is no caller-controlled recipient address.
create function pc360_notify.delivery_target(p_kind text,p_event_id uuid,p_org_id uuid)
returns table(recipient text,site_url text,test_only boolean)
language plpgsql stable security invoker set search_path='' as $$
declare v_target text; v_admin text; v_site text; v_staging boolean:=to_regclass('pc360_notify.routes') is not null;
begin
 if not pc360_notify.event_valid(p_kind,p_event_id,p_org_id) then return;end if;
 select s.site_url into v_site from pc360_notify.settings s where s.singleton and s.enabled;
 if v_site is null then return;end if;
 if v_staging then
  if v_site<>'https://propertycare360-business-testing.onrender.com' then return;end if;
  select lower(u.email) into v_admin from pc360_notify.routes r
   join auth.users u on u.id=r.admin_user and u.email_confirmed_at is not null and u.email is not null and (u.banned_until is null or u.banned_until<=now())
   join public.pc360_business_operators op on op.user_id=u.id
   where r.org_id=p_org_id and r.enabled and r.test_only;
  if v_admin is null then return;end if;
 else
  if v_site<>'https://propertycare360-commercial.onrender.com' then return;end if;
  if p_kind in ('fault','invitation') then
   select lower(u.email) into v_admin from pc360_prod_admin.bootstrap b
    join auth.users u on u.id=b.claimed_user and u.email_confirmed_at is not null and u.email is not null and (u.banned_until is null or u.banned_until<=now())
    join public.pc360_business_operators op on op.user_id=u.id where b.singleton;
   if v_admin is null then return;end if;
  end if;
 end if;
 if p_kind='fault' then
  v_target:=v_admin;
 elsif p_kind='invitation' then
  select lower(i.email) into v_target from pc360_self_service.invites i
   where i.id=p_event_id and i.org_id=p_org_id and i.revoked_at is null and i.accepted_by is null and i.expires_at>now();
 elsif p_kind='assignment' then
  select lower(u.email) into v_target from public.pc360_business_job_assignments a
   join public.pc360_business_jobs j on j.id=a.job_id and j.org_id=p_org_id and j.status not in ('Completed','Cancelled')
   join public.pc360_business_engineers e on e.user_id=a.engineer_user_id and e.active
   join auth.users u on u.id=e.user_id and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now())
   where a.assignment_id=p_event_id;
 end if;
 if v_target is null or v_target='' then return;end if;
 -- Staging can send only to its verified administrator, never another engineer/customer.
 if v_staging and v_target is distinct from v_admin then return;end if;
 return query select v_target,v_site,v_staging;
end $$;

create function pc360_notify.claim_current(p_token text)
returns table(id uuid,lease uuid,kind text,event_id uuid,recipient text,site_url text,test_only boolean)
language plpgsql security invoker set search_path='' as $$
declare v_staging boolean:=to_regclass('pc360_notify.routes') is not null;
begin
 if p_token is null or length(p_token)<>72 or not exists(select 1 from pc360_notify.settings s
  where s.enabled and s.token_hash=sha256(convert_to(p_token,'UTF8'))) then return;end if;
 perform pg_advisory_xact_lock(hashtextextended(case when v_staging then 'pc360-notification-worker' else 'pc360-prod-notification-worker' end,0));
 update pc360_notify.outbox q set state='provider_unknown',finished_at=now()
  where q.state='processing' and q.leased_at<now()-interval '3 minutes';
 update pc360_notify.outbox q set state='cancelled',finished_at=now()
  where q.state='queued' and (q.created_at<now()-interval '24 hours' or not pc360_notify.event_valid(q.kind,q.event_id,q.org_id));
 if v_staging then
  update pc360_notify.outbox q set state='cancelled',finished_at=now()
   where q.state='queued' and not exists(select 1 from pc360_notify.routes r where r.org_id=q.org_id and r.enabled and r.test_only);
 end if;
 -- Preserve existing rolling-day limits, and never retry expired/unknown queue entries.
 if (select count(*) from pc360_notify.outbox q where q.leased_at>now()-interval '24 hours') >= (case when v_staging then 20 else 100 end) then return;end if;
 return query with candidate as materialized (
  select q.id,d.recipient,d.site_url,d.test_only from pc360_notify.outbox q
  cross join lateral pc360_notify.delivery_target(q.kind,q.event_id,q.org_id) d
  where q.state='queued'
  and (v_staging or (select count(*) from pc360_notify.outbox n where n.org_id=q.org_id and n.leased_at>now()-interval '24 hours')<30)
  and (v_staging or q.kind<>'invitation' or (select count(*) from pc360_notify.outbox n where n.org_id=q.org_id and n.kind='invitation' and n.leased_at>now()-interval '24 hours')<10)
  order by case when not v_staging and q.kind='fault' then 0 else 1 end,q.created_at,q.id
  limit 1 for update of q skip locked
 ),claimed as (
  update pc360_notify.outbox q set state='processing',lease=gen_random_uuid(),leased_at=now(),send_attempted_at=null
  from candidate c where q.id=c.id returning q.id,q.lease,q.kind,q.event_id
 )
 select c.id,c.lease,c.kind,c.event_id,d.recipient,d.site_url,d.test_only from claimed c join candidate d on d.id=c.id;
end $$;

create function pc360_notify.revalidate_current(p_token text,p_id uuid,p_lease uuid,p_recipient text)
returns boolean language plpgsql security invoker set search_path='' as $$
declare v_queue pc360_notify.outbox%rowtype; v_target text;
begin
 if p_token is null or length(p_token)<>72 or not exists(select 1 from pc360_notify.settings s
  where s.enabled and s.token_hash=sha256(convert_to(p_token,'UTF8'))) then return false;end if;
 select * into v_queue from pc360_notify.outbox q where q.id=p_id and q.lease=p_lease and q.state='processing' for update;
 if not found then return false;end if;
 select d.recipient into v_target from pc360_notify.delivery_target(v_queue.kind,v_queue.event_id,v_queue.org_id) d;
 if v_queue.leased_at<now()-interval '3 minutes' or v_queue.created_at<now()-interval '24 hours'
  or v_target is null or p_recipient is distinct from v_target then
  update pc360_notify.outbox q set state=case when q.send_attempted_at is null then 'cancelled' else 'provider_unknown' end,finished_at=now() where q.id=p_id;
  return false;
 end if;
 update pc360_notify.outbox q set send_attempted_at=coalesce(q.send_attempted_at,now()) where q.id=p_id;
 return true;
end $$;

create function pc360_notify.finish_current(p_token text,p_id uuid,p_lease uuid,p_state text,p_ref text)
returns boolean language plpgsql security invoker set search_path='' as $$
begin
 if p_token is null or length(p_token)<>72 or not exists(select 1 from pc360_notify.settings s
  where s.token_hash=sha256(convert_to(p_token,'UTF8'))) then return false;end if;
 if p_state is null or p_state not in ('provider_accepted','provider_rejected','provider_unknown','sender_unconfigured') then raise exception 'Invalid outcome';end if;
 -- An in-flight success may arrive after cancellation. Keep the delivery fact, while its
 -- assignment is already revoked. The same lease cannot start another provider request.
 update pc360_notify.outbox q set state=p_state,provider_ref=left(p_ref,100),finished_at=now()
  where q.id=p_id and q.lease=p_lease and (q.state='processing' or (q.state='provider_unknown' and q.send_attempted_at is not null));
 return found;
end $$;

revoke all on function pc360_notify.event_valid(text,uuid,uuid),pc360_notify.delivery_target(text,uuid,uuid),
 pc360_notify.claim_current(text),pc360_notify.revalidate_current(text,uuid,uuid,text),pc360_notify.finish_current(text,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function pc360_notify.event_valid(text,uuid,uuid),pc360_notify.delivery_target(text,uuid,uuid),
 pc360_notify.claim_current(text),pc360_notify.revalidate_current(text,uuid,uuid,text),pc360_notify.finish_current(text,uuid,uuid,text,text) to service_role;

-- Preserve the already-deployed environment-specific RPC names and result shapes.
do $wrappers$
begin
 if to_regclass('pc360_notify.routes') is not null then
  execute $sql$create or replace function public.pc360_notify_claim(p_token text)
   returns table(id uuid,lease uuid,kind text,event_id uuid,recipient text,site_url text,test_only boolean)
   language sql security invoker set search_path='' as $body$select * from pc360_notify.claim_current(p_token)$body$$sql$;
  execute $sql$create function public.pc360_notify_revalidate(p_token text,p_id uuid,p_lease uuid,p_recipient text)
   returns boolean language sql security invoker set search_path='' as $body$select pc360_notify.revalidate_current(p_token,p_id,p_lease,p_recipient)$body$$sql$;
  execute $sql$create or replace function public.pc360_notify_finish(p_token text,p_id uuid,p_lease uuid,p_state text,p_ref text)
   returns boolean language sql security invoker set search_path='' as $body$select pc360_notify.finish_current(p_token,p_id,p_lease,p_state,p_ref)$body$$sql$;
  execute 'revoke all on function public.pc360_notify_claim(text),public.pc360_notify_revalidate(text,uuid,uuid,text),public.pc360_notify_finish(text,uuid,uuid,text,text) from public,anon,authenticated';
  execute 'grant execute on function public.pc360_notify_claim(text),public.pc360_notify_revalidate(text,uuid,uuid,text),public.pc360_notify_finish(text,uuid,uuid,text,text) to service_role';
 else
  execute $sql$create or replace function public.pc360_prod_notify_claim(p_token text)
   returns table(id uuid,lease uuid,kind text,event_id uuid,recipient text,site_url text)
   language sql security invoker set search_path='' as $body$select q.id,q.lease,q.kind,q.event_id,q.recipient,q.site_url from pc360_notify.claim_current(p_token) q$body$$sql$;
  execute $sql$create function public.pc360_prod_notify_revalidate(p_token text,p_id uuid,p_lease uuid,p_recipient text)
   returns boolean language sql security invoker set search_path='' as $body$select pc360_notify.revalidate_current(p_token,p_id,p_lease,p_recipient)$body$$sql$;
  execute $sql$create or replace function public.pc360_prod_notify_finish(p_token text,p_id uuid,p_lease uuid,p_state text,p_ref text)
   returns boolean language sql security invoker set search_path='' as $body$select pc360_notify.finish_current(p_token,p_id,p_lease,p_state,p_ref)$body$$sql$;
  execute 'revoke all on function public.pc360_prod_notify_claim(text),public.pc360_prod_notify_revalidate(text,uuid,uuid,text),public.pc360_prod_notify_finish(text,uuid,uuid,text,text) from public,anon,authenticated';
  execute 'grant execute on function public.pc360_prod_notify_claim(text),public.pc360_prod_notify_revalidate(text,uuid,uuid,text),public.pc360_prod_notify_finish(text,uuid,uuid,text,text) to service_role';
 end if;
end $wrappers$;

create function pc360_notify.operator_assignment_delivery(p_jobs uuid[])
returns table(job_id uuid,assignment_id uuid,state text,finished_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.pc360_business_operators op where op.user_id=auth.uid()) then
  raise exception 'Operator access required' using errcode='42501';
 end if;
 if p_jobs is null or cardinality(p_jobs)>200 then
  raise exception 'Request at most 200 jobs' using errcode='22023';
 end if;
 return query select a.job_id,a.assignment_id,coalesce(q.state,'not_queued'),q.finished_at
  from public.pc360_business_job_assignments a
  left join pc360_notify.outbox q on q.kind='assignment' and q.event_id=a.assignment_id
  where a.job_id=any(p_jobs);
end $$;
revoke all on function pc360_notify.operator_assignment_delivery(uuid[]) from public,anon,authenticated;
grant execute on function pc360_notify.operator_assignment_delivery(uuid[]) to authenticated;
create function public.pc360_operator_assignment_delivery(p_jobs uuid[])
returns table(job_id uuid,assignment_id uuid,state text,finished_at timestamptz)
language sql stable security invoker set search_path='' as $$
 select * from pc360_notify.operator_assignment_delivery(p_jobs)
$$;
revoke all on function public.pc360_operator_assignment_delivery(uuid[]) from public,anon,authenticated;
grant execute on function public.pc360_operator_assignment_delivery(uuid[]) to authenticated;
commit;
$pc360_verified_source$])
 on conflict(version) do nothing;
end $record_history$;
commit;
select version,name,array_length(statements,1) as exact_source_entries,
 encode(sha256(convert_to(array_to_string(statements,''),'UTF8')),'hex') as exact_source_sha256
 from supabase_migrations.schema_migrations where version='20261213111052';
