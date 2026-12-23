-- Preserve the production notification contract and guest support.
-- Only an explicit provider throttle on an unsent registration can defer it.
DO $pc360_migration$
DECLARE
  expected constant text := $pc360_source$CREATE OR REPLACE FUNCTION public.pc360_prod_notify_settle(p_token text, p_id uuid, p_lease uuid, p_state text, p_ref text, p_used_day integer, p_used_month integer, p_retry_reason text, p_retry_seconds integer)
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
   where o.id=p_id and o.lease=p_lease and o.state='processing' and o.kind in ('guest','guest_urgent','guest_check','fault','booking','change','completion','reminder','monthly','escalation');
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
end $function$
$pc360_source$;
  revised constant text := replace(expected, $old$'fault','booking'$old$, $new$'fault','registration','booking'$new$);
  f constant regprocedure := 'public.pc360_prod_notify_settle(text,uuid,uuid,text,text,integer,integer,text,integer)'::regprocedure;
  prior record;
BEGIN
  SELECT oid, proowner, proacl, prosecdef, proconfig, pg_get_functiondef(oid) AS body
    INTO STRICT prior FROM pg_proc WHERE oid=f;
  IF prior.body = revised THEN RETURN; END IF;
  IF prior.body IS DISTINCT FROM expected OR revised = expected THEN
    RAISE EXCEPTION 'Unexpected notification settlement definition. Compare the deployed function first.';
  END IF;
  EXECUTE revised;
  IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = prior.oid
    AND p.proowner = prior.proowner AND p.proacl IS NOT DISTINCT FROM prior.proacl
    AND p.prosecdef = prior.prosecdef AND p.proconfig IS NOT DISTINCT FROM prior.proconfig
    AND pg_get_functiondef(p.oid) = revised) THEN
    RAISE EXCEPTION 'Notification settlement verification failed';
  END IF;
END
$pc360_migration$;
