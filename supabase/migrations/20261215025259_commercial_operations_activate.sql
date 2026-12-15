grant select(id,job_id,topic) on pc360_ops.notices to service_role;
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
 where o.state='queued' and ((o.kind not in ('fault','invitation','registration') and
   (pc360_ops.recipient(o.event_id,o.org_id,o.kind) is null or o.created_at<now()-interval '3 days')) or (o.kind='registration' and o.created_at<now()-interval '24 hours') or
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
   count(*) filter(where q.kind in ('fault','registration')) as operational
  from pc360_notify.outbox q where q.leased_at>now()-interval '24 hours' group by q.org_id
 ),candidate as (
 select o.id,case when o.kind in ('fault','registration') then lower(a.email) when o.kind='invitation' then lower(i.email) else pc360_ops.recipient(o.event_id,o.org_id,o.kind) end as target,s.site_url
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
   or (o.kind='escalation' and pc360_ops.recipient(o.event_id,o.org_id,o.kind) is not null)
   or (o.kind in ('booking','change','completion','reminder','monthly') and allow_invites and pc360_ops.recipient(o.event_id,o.org_id,o.kind) is not null)
   or (o.kind='invitation' and allow_invites and i.email is not null)
 )
 order by case when o.kind='escalation' then 0 when o.kind='fault' then 1 when o.kind='registration' then 2 when o.kind in ('booking','change','completion') then 3 when o.kind='invitation' then 4 else 5 end,
   case when o.kind='invitation' then coalesce(u.sent,0) else 0 end,
   o.created_at,o.id limit 1 for update of o skip locked
 ),claimed as (
 update pc360_notify.outbox o set state='processing',lease=gen_random_uuid(),leased_at=now(),fault_retry_after=null from candidate c where o.id=c.id returning o.id,o.lease,o.kind,o.event_id
 )
 select c.id,c.lease,c.kind,coalesce((select n.job_id from pc360_ops.notices n where n.id=c.event_id and n.topic=c.kind),c.event_id),a.target,a.site_url from claimed c join candidate a on a.id=c.id;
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
   where o.id=p_id and o.lease=p_lease and o.state='processing' and o.kind in ('fault','booking','change','completion','reminder','monthly','escalation');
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
create trigger pc360_apply_job_visit after update of status,appointment_at on public.pc360_business_jobs
 for each row execute function pc360_ops.job_change();
select cron.schedule('pc360-commercial-operations','* * * * *','select pc360_ops.dispatch();');
notify pgrst,'reload schema';
