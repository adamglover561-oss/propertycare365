-- Keep open faults visible and retry only explicitly refused (HTTP 429) alerts.
-- No changes to existing delivery outcomes, company access or billing.
alter table pc360_notify.outbox
 add column fault_retry_after timestamptz,
 add column fault_throttles integer not null default 0;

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
 where o.state='queued' and ((o.kind='registration' and o.created_at<now()-interval '24 hours') or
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
 where o.state='queued' and s.enabled
   and (o.fault_retry_after is null or o.fault_retry_after<=now()) and (
   (o.kind in ('fault','registration') and coalesce(u.operational,0)<30)
   or (o.kind='invitation' and allow_invites and i.email is not null)
 )
 order by case when o.kind='fault' then 0 when o.kind='registration' then 1 else 2 end,
   case when o.kind='invitation' then coalesce(u.sent,0) else 0 end,
   o.created_at,o.id limit 1 for update of o skip locked
 ),claimed as (
 update pc360_notify.outbox o set state='processing',lease=gen_random_uuid(),leased_at=now(),fault_retry_after=null from candidate c where o.id=c.id returning o.id,o.lease,o.kind,o.event_id
 )
 select c.id,c.lease,c.kind,c.event_id,a.target,a.site_url from claimed c join candidate a on a.id=c.id;
end $function$;

CREATE OR REPLACE FUNCTION public.pc360_prod_notify_settle(p_token text, p_id uuid, p_lease uuid, p_state text, p_ref text, p_used_day integer, p_used_month integer, p_retry_reason text, p_retry_seconds integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare ok boolean; pause_until timestamptz;
begin
 if p_state='deferred' then
  -- Only explicit, unsent invitation or fault throttles are retried. Ambiguous outcomes
  -- still need reconciliation. Keep the same outbox ID and provider idempotency key.
  if p_token is null or length(p_token)<>72 or not exists(
    select 1 from pc360_notify.settings s where s.token_hash=sha256(convert_to(p_token,'UTF8')))
   or p_retry_reason is null or p_retry_reason not in ('daily','monthly','rate') then return false; end if;
  pause_until:=case p_retry_reason
   when 'daily' then (date_trunc('day',now() at time zone 'UTC')+interval '1 day') at time zone 'UTC'
   when 'monthly' then now()+interval '6 hours'
   else now()+interval '1 minute' end;
  pause_until:=greatest(pause_until,now()+make_interval(secs=>least(86400,greatest(0,coalesce(p_retry_seconds,0)))));
  -- Fault retries apply only to the affected row. A paused invitation must
  -- never hold up a new fault, and a deferred alert must not block others.
  -- For repeated short throttles, back off from one minute up to one hour.
  update pc360_notify.outbox o set state='queued',
    fault_retry_after=case when p_retry_reason='rate' then
      greatest(pause_until,now()+make_interval(mins=>least(60,1 << least(6,o.fault_throttles))))
      else pause_until end,
    fault_throttles=least(7,o.fault_throttles+1),
    lease=null,leased_at=null,finished_at=null,provider_ref=null,email_day_used=null,email_month_used=null
   where o.id=p_id and o.lease=p_lease and o.state='processing' and o.kind='fault';
  if found then return true; end if;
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

CREATE OR REPLACE FUNCTION pc360_self_service.my_faults()
 RETURNS TABLE(id uuid, property_id uuid, issue text, status text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 perform pc360_self_service.verified_email();
 -- Only the closed history is bounded. Keep the existing response shape
 -- and verify the staff member still has access on every page.
 return query
 with authorised as (
   select j.id,j.property_id,j.issue,j.status,j.created_at
   from public.pc360_business_jobs j
   where j.requested_by=auth.uid() and exists (
     select 1 from pc360_self_service.invites i
     where i.org_id=j.org_id and i.property_id=j.property_id
       and i.accepted_by=auth.uid() and i.revoked_at is null
   )
 ), visible as (
   select a.* from authorised a where a.status not in ('Completed','Cancelled')
   union all
   (select a.* from authorised a where a.status in ('Completed','Cancelled')
    order by a.created_at desc,a.id limit 100)
 )
 select v.* from visible v
 order by (v.status in ('Completed','Cancelled')),v.created_at desc,v.id;
end $function$;

CREATE OR REPLACE FUNCTION public.pc360_commercial_park_readiness(p_org uuid)
 RETURNS TABLE(location_id uuid, location_name text, location_type text, open_jobs integer, urgent_jobs integer, booked_jobs integer, quote_pending_jobs integer, last_resolved_job_at timestamp with time zone, service_due date, service_due_conflict boolean)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select p.id,p.name,p.property_type,j.open_jobs,j.urgent_jobs,j.booked_jobs,j.quote_pending_jobs,h.last_resolved_job_at,
  case when d.distinct_dates=1 then d.latest_date else null end,d.distinct_dates>1
 from public.pc360_business_properties p
 cross join lateral (
  select count(*)::int open_jobs,
   count(*) filter(where j.reported_impact in ('active_leak','safety_concern','heating_hot_water'))::int urgent_jobs,
   count(*) filter(where j.status='Planned' and j.appointment_at is not null)::int booked_jobs,
   count(*) filter(where exists (
    select 1 from public.pc360_business_quotes q where q.job_id=j.id and not exists (
     select 1 from public.pc360_business_quote_decisions d where d.quote_id=q.id
    )
   ))::int quote_pending_jobs
  from public.pc360_business_jobs j where j.org_id=p.org_id and j.property_id=p.id
   and j.status not in ('Completed','Cancelled')
 ) j
 cross join lateral (
  select max(j.completed_at) last_resolved_job_at from public.pc360_business_jobs j
  where j.org_id=p.org_id and j.property_id=p.id and j.status='Completed' and j.completion_outcome='resolved'
 ) h
 cross join lateral (
  select count(distinct i.confirmed_due_date)::int distinct_dates,max(i.confirmed_due_date) latest_date
  from public.pc360_business_inspections i where i.org_id=p.org_id and i.property_id=p.id
   and i.kind='boiler_service' and i.confirmed_due_date is not null and nullif(trim(i.evidence_note),'') is not null
 ) d
 where p.org_id=p_org
 and exists(select 1 from public.pc360_business_members m where m.org_id=p_org and m.user_id=(select auth.uid()))
 order by j.urgent_jobs desc,j.open_jobs desc,p.property_type,p.name,p.id;
$function$;
