alter table pc360_notify.outbox
 add column email_day_used integer,
 add column email_month_used integer,
 add column invite_retry_after timestamptz;
create index pc360_notify_recent_leases on pc360_notify.outbox(leased_at,org_id) where leased_at is not null;


CREATE OR REPLACE FUNCTION public.pc360_prod_notify_claim(p_token text)
 RETURNS TABLE(id uuid, lease uuid, kind text, event_id uuid, recipient text, site_url text)
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 day_start timestamptz := date_trunc('day',now() at time zone 'UTC') at time zone 'UTC';
 attempts integer; inflight integer; provider_day integer; provider_month integer; hold_until timestamptz;
 allow_invites boolean;
begin
 if p_token is null or length(p_token)<>72 or not exists(select 1 from pc360_notify.settings s where s.enabled and s.token_hash=sha256(convert_to(p_token,'UTF8'))) then return;end if;
 perform pg_advisory_xact_lock(hashtextextended('pc360-prod-notification-worker',0));
 update pc360_notify.outbox o set state='provider_unknown',finished_at=now() where o.state='processing' and o.leased_at<now()-interval '3 minutes';
 update pc360_notify.outbox o set state='cancelled',finished_at=now()
 where o.state='queued' and ((o.kind<>'invitation' and o.created_at<now()-interval '24 hours') or
 (o.kind='invitation' and not exists(select 1 from pc360_self_service.invites i where coalesce(i.invite_group,i.id)=o.event_id and i.org_id=o.org_id and i.revoked_at is null and i.accepted_by is null and i.expires_at>now())) or
 (o.kind='fault' and not exists(select 1 from public.pc360_business_jobs j where j.id=o.event_id and j.org_id=o.org_id and j.status not in ('Completed','Cancelled'))));
 -- Keep operational alerts first. Share the plan budget across companies, with
 -- headroom for registration, account verification and maintenance requests.
 select count(*) filter(where q.leased_at>=day_start),
        count(*) filter(where q.state='processing'),
        coalesce(max(q.email_day_used) filter(where q.leased_at>=day_start),0),
        coalesce(max(q.email_month_used) filter(where q.leased_at>=day_start),0),
        max(q.invite_retry_after)
 into attempts,inflight,provider_day,provider_month,hold_until
 from pc360_notify.outbox q
 where q.leased_at>=day_start or q.invite_retry_after>now() or q.state='processing';
 if attempts>=100 then return; end if;
 allow_invites:=greatest(attempts,provider_day+inflight)<80
   and provider_month+inflight<2980 and (hold_until is null or hold_until<=now());
 return query with usage_by_org as (
  select q.org_id,count(*) filter(where q.kind='invitation' and q.leased_at>=day_start) as sent,
   count(*) filter(where q.kind<>'invitation') as operational
  from pc360_notify.outbox q where q.leased_at>now()-interval '24 hours' group by q.org_id
 ),candidate as (
 select o.id,case when o.kind in ('fault','registration') then lower(a.email) else lower(i.email) end as target,s.site_url
 from pc360_notify.outbox o
 cross join pc360_notify.settings s
 join pc360_prod_admin.bootstrap b on b.singleton
 join auth.users a on a.id=b.claimed_user and a.email_confirmed_at is not null and a.email is not null
 join public.pc360_business_operators op on op.user_id=a.id
 left join usage_by_org u on u.org_id=o.org_id
 left join lateral (
   select x.email from pc360_self_service.invites x
   where o.kind='invitation' and coalesce(x.invite_group,x.id)=o.event_id and x.org_id=o.org_id
    and x.revoked_at is null and x.accepted_by is null and x.expires_at>now()
   limit 1
 ) i on true
 where o.state='queued' and s.enabled and (
   (o.kind in ('fault','registration') and coalesce(u.operational,0)<30)
   or (o.kind='invitation' and allow_invites and i.email is not null)
 )
 order by case when o.kind='fault' then 0 when o.kind='registration' then 1 else 2 end,
   case when o.kind='invitation' then coalesce(u.sent,0) else 0 end,
   o.created_at,o.id limit 1 for update of o skip locked
 ),claimed as (
 update pc360_notify.outbox o set state='processing',lease=gen_random_uuid(),leased_at=now() from candidate c where o.id=c.id returning o.id,o.lease,o.kind,o.event_id
 )
 select c.id,c.lease,c.kind,c.event_id,a.target,a.site_url from claimed c join candidate a on a.id=c.id;
end $function$
;

create function public.pc360_prod_notify_settle(
 p_token text,p_id uuid,p_lease uuid,p_state text,p_ref text,
 p_used_day integer,p_used_month integer,p_retry_reason text,p_retry_seconds integer)
returns boolean language plpgsql security invoker set search_path='' as $function$
declare ok boolean; pause_until timestamptz;
begin
 if p_state='deferred' then
  -- Only explicit, unsent invitation throttles are retried. Ambiguous outcomes
  -- still need reconciliation. Keep the same outbox ID and provider idempotency key.
  if p_token is null or length(p_token)<>72 or not exists(
    select 1 from pc360_notify.settings s where s.token_hash=sha256(convert_to(p_token,'UTF8')))
   or p_retry_reason is null or p_retry_reason not in ('daily','monthly','rate') then return false; end if;
  pause_until:=case p_retry_reason
   when 'daily' then (date_trunc('day',now() at time zone 'UTC')+interval '1 day') at time zone 'UTC'
   when 'monthly' then now()+interval '6 hours'
   else now()+interval '1 minute' end;
  pause_until:=greatest(pause_until,now()+make_interval(secs=>least(86400,greatest(0,coalesce(p_retry_seconds,0)))));
  update pc360_notify.outbox o set state='queued',invite_retry_after=pause_until,
    lease=null,leased_at=null,finished_at=null,provider_ref=null,email_day_used=null,email_month_used=null
   where o.id=p_id and o.lease=p_lease and o.state='processing' and o.kind='invitation';
  return found;
 end if;
 ok:=public.pc360_prod_notify_finish(p_token,p_id,p_lease,p_state,p_ref);
 if ok then
  update pc360_notify.outbox set email_day_used=p_used_day,email_month_used=p_used_month,invite_retry_after=null
  where id=p_id and lease=p_lease;
 end if;
 return ok;
end $function$;
revoke all on function public.pc360_prod_notify_settle(text,uuid,uuid,text,text,integer,integer,text,integer) from public,anon,authenticated;
grant execute on function public.pc360_prod_notify_settle(text,uuid,uuid,text,text,integer,integer,text,integer) to service_role;

CREATE OR REPLACE FUNCTION pc360_self_service.team_directory(p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 perform pc360_self_service.verified_email();
 if not exists(select 1 from public.pc360_business_members where org_id=p_org and user_id=auth.uid() and role='manager') then
  raise exception 'Manager required' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(jsonb_build_object(
  'id',i.id,'email',i.email,'property',i.property_id,'name',p.name,'expires',i.expires_at,
   'bundle',case when i.revoked_at is null and i.accepted_by is null and i.expires_at>now() then coalesce(i.invite_group,i.id) end,
  'mail',case when i.revoked_at is null and i.accepted_by is null and i.expires_at>now() then q.state end,
  'status',case when i.revoked_at is not null then 'Revoked' when i.accepted_by is not null then 'Active' when i.expires_at<=now() then 'Expired' else 'Pending' end
  ) order by i.email,p.name,i.created_at desc),'[]'::jsonb)
  from pc360_self_service.invites i join public.pc360_business_properties p on p.org_id=i.org_id and p.id=i.property_id left join pc360_notify.outbox q on q.kind='invitation' and q.org_id=i.org_id and q.event_id=coalesce(i.invite_group,i.id)
  where i.org_id=p_org);
end $function$
;