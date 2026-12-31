-- Isolated Commercial staging only. Only a job explicitly armed by a database administrator can be claimed.
alter table pc360_internal.job_alert_outbox drop constraint job_alert_outbox_state_check,
 add constraint job_alert_outbox_state_check check(state in ('pending','processing','delivered','failed','simulated'));

create table pc360_internal.job_alert_staging_slot (
 singleton boolean primary key default true check(singleton),
 job_id uuid not null unique references pc360_internal.job_alert_outbox(job_id) on delete cascade,
 recipient text,
 allow_send boolean not null default false,
 lease_token uuid,
 expires_at timestamptz not null default now()+interval '15 minutes',
 check (not allow_send or recipient is not null)
);
alter table pc360_internal.job_alert_staging_slot enable row level security;
revoke all on pc360_internal.job_alert_staging_slot from public, anon, authenticated, service_role;

create function public.pc360_staging_claim_one_alert() returns table(job_id uuid, lease_token uuid, attempt integer, recipient text, allow_send boolean)
language plpgsql security definer set search_path='' as $$
begin
 update pc360_internal.job_alert_outbox q set state='failed',last_error_code='attempt_limit',available_at='infinity'
 from pc360_internal.job_alert_staging_slot s
 where q.job_id=s.job_id and q.state='processing' and q.available_at<=now() and q.attempts>=3;
 return query with candidate as (
   select q.job_id,s.recipient,s.allow_send from pc360_internal.job_alert_outbox q
   join pc360_internal.job_alert_staging_slot s on s.job_id=q.job_id
   where q.state in ('pending','processing','failed') and q.available_at<=now() and q.attempts<3 and s.expires_at>now()
   limit 1 for update of q,s skip locked
 ), queue as (
   update pc360_internal.job_alert_outbox q set state='processing',attempts=q.attempts+1,available_at=now()+interval '2 minutes'
   from candidate c where q.job_id=c.job_id returning q.job_id,q.attempts
 ), claim as (
   update pc360_internal.job_alert_staging_slot s set lease_token=gen_random_uuid()
   from queue q where s.job_id=q.job_id returning s.job_id,s.lease_token,s.recipient,s.allow_send
 )
 select c.job_id,c.lease_token,q.attempts,c.recipient,c.allow_send from claim c join queue q on q.job_id=c.job_id;
end; $$;

create function public.pc360_staging_finish_alert(p_job uuid,p_lease uuid,p_result text,p_provider_ref text default null)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_result is null or p_result not in ('dry_run','provider_accepted','temporary_error','permanent_error','sender_unconfigured') then
  raise exception 'invalid alert result';
 end if;
 if p_result='provider_accepted' and (p_provider_ref is null or p_provider_ref !~ '^[0-9a-fA-F-]{36}$') then
  raise exception 'missing or invalid provider reference';
 end if;
 update pc360_internal.job_alert_outbox q set
  state=case when p_result='dry_run' then 'simulated' when p_result='provider_accepted' then 'delivered' else 'failed' end,
  provider_ref=case when p_result='provider_accepted' then p_provider_ref else null end,
  last_error_code=case when p_result='provider_accepted' then null else p_result end,
  available_at=case when p_result='temporary_error' and q.attempts<3 then now()+make_interval(mins=>q.attempts) else 'infinity' end
 from pc360_internal.job_alert_staging_slot s
 where q.job_id=p_job and s.job_id=q.job_id and s.lease_token=p_lease
 and q.state='processing' and q.available_at>now()
 and (p_result<>'provider_accepted' or s.allow_send);
 return found;
end; $$;
revoke all on function public.pc360_staging_claim_one_alert(),public.pc360_staging_finish_alert(uuid,uuid,text,text) from public, anon, authenticated;
grant execute on function public.pc360_staging_claim_one_alert(),public.pc360_staging_finish_alert(uuid,uuid,text,text) to service_role;
