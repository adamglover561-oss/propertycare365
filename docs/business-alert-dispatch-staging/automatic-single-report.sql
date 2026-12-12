-- Isolated staging only. No configuration, recipient, or campaign is created by this migration.
create extension if not exists pg_net;

create table pc360_internal.commercial_alert_test_campaign (
 id uuid primary key default gen_random_uuid(),
 mode text not null unique check(mode in ('send_once','simulate_failure')),
 org_id uuid not null references public.pc360_business_orgs(id) on delete cascade,
 manager_id uuid not null references auth.users(id) on delete cascade,
 property_id uuid not null,
 token_id uuid not null references vault.secrets(id),
 recipient text,
 expires_at timestamptz not null,
 armed_at timestamptz not null default clock_timestamp(),
 job_id uuid unique references pc360_internal.job_alert_outbox(job_id) on delete set null,
 request_id bigint,
 request_at timestamptz,
 lease_token uuid,
 check(expires_at > armed_at and expires_at <= armed_at+interval '30 minutes'),
 check((mode='send_once' and recipient is not null) or (mode='simulate_failure' and recipient is null)),
 foreign key(org_id,property_id) references public.pc360_business_properties(org_id,id) on delete cascade
);
alter table pc360_internal.commercial_alert_test_campaign enable row level security;
revoke all on pc360_internal.commercial_alert_test_campaign from public,anon,authenticated,service_role;
create index commercial_alert_campaign_match_idx on pc360_internal.commercial_alert_test_campaign(org_id,property_id,manager_id);

create function pc360_internal.dispatch_commercial_test_after_report() returns trigger
language plpgsql security definer set search_path='' as $$
declare c record; req bigint;
begin
 update pc360_internal.commercial_alert_test_campaign p set job_id=new.job_id,request_at=clock_timestamp()
 from public.pc360_business_jobs j, auth.users u, public.pc360_business_orgs o
 where j.id=new.job_id and u.id=j.requested_by and o.id=j.org_id and j.org_id=p.org_id
 and j.property_id=p.property_id and j.requested_by=p.manager_id
 and p.job_id is null and clock_timestamp() between p.armed_at and p.expires_at
 and o.name like 'Fictional Commercial Alert QA %' and u.email like '%@example.invalid'
 and ((p.mode='send_once' and j.issue='Fictional QA: no hot water at Caravan TEST-01')
   or (p.mode='simulate_failure' and j.issue='Fictional QA: simulate alert failure at Caravan TEST-01'))
 returning p.id,p.token_id into c;
 if not found then return new; end if;
 begin
  select net.http_post(
   url:='https://enswcgozxupywqxpvits.supabase.co/functions/v1/pc360-commercial-fault-test',
   headers:=jsonb_build_object('Content-Type','application/json','x-pc360-campaign-token',v.decrypted_secret),
   body:=jsonb_build_object('campaign',c.id),
   timeout_milliseconds:=25000
  ) into req from vault.decrypted_secrets v where v.id=c.token_id;
  if req is null then raise exception 'campaign not configured'; end if;
  update pc360_internal.commercial_alert_test_campaign set request_id=req where id=c.id;
 exception when others then
  update pc360_internal.job_alert_outbox set state='failed',last_error_code='dispatch_unavailable',available_at='infinity' where job_id=new.job_id;
 end;
 return new;
end; $$;
revoke all on function pc360_internal.dispatch_commercial_test_after_report() from public,anon,authenticated,service_role;
create trigger pc360_dispatch_commercial_test_after_report after insert on pc360_internal.job_alert_outbox
 for each row execute function pc360_internal.dispatch_commercial_test_after_report();

create function public.pc360_claim_commercial_fault_test(p_campaign uuid,p_token text)
returns table(job_id uuid,lease_token uuid,mode text,recipient text)
language plpgsql security definer set search_path='' as $$
begin
 return query with candidate as (
  select c.id,c.job_id from pc360_internal.commercial_alert_test_campaign c
  join pc360_internal.job_alert_outbox q on q.job_id=c.job_id
  join vault.decrypted_secrets v on v.id=c.token_id
  where c.id=p_campaign and length(p_token)=64 and v.decrypted_secret=p_token
  and c.request_id is not null and c.expires_at>clock_timestamp()
  and q.state='pending' and q.attempts=0
  for update of c,q skip locked
 ), leased as (
  update pc360_internal.commercial_alert_test_campaign c set lease_token=gen_random_uuid()
  from candidate v where c.id=v.id returning c.job_id,c.lease_token,c.mode,c.recipient
 ), processing as (
  update pc360_internal.job_alert_outbox q set state='processing', attempts=1,available_at=clock_timestamp()+interval '35 seconds'
  from leased l where q.job_id=l.job_id returning q.job_id
 )
 select l.job_id,l.lease_token,l.mode,l.recipient from leased l join processing p on l.job_id=p.job_id;
end; $$;
revoke all on function public.pc360_claim_commercial_fault_test(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.pc360_claim_commercial_fault_test(uuid,text) to service_role;

create function public.pc360_finish_commercial_fault_test(p_job uuid,p_lease uuid,p_result text,p_provider_ref text default null)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_result is null or p_result not in ('provider_accepted','simulated_failure','sender_unconfigured','provider_rejected','provider_unknown') then raise exception 'invalid outcome'; end if;
 if p_result='provider_accepted' and (p_provider_ref is null or p_provider_ref !~ '^[0-9a-fA-F-]{36}$') then raise exception 'invalid provider reference'; end if;
 update pc360_internal.job_alert_outbox q set
  state=case when p_result='provider_accepted' then 'delivered' else 'failed' end,
  last_error_code=case when p_result='provider_accepted' then null else p_result end,
  provider_ref=case when p_result='provider_accepted' then p_provider_ref else null end,
  available_at='infinity'
 from pc360_internal.commercial_alert_test_campaign c
 where q.job_id=p_job and c.job_id=q.job_id and c.lease_token=p_lease and q.state='processing'
 and (p_result<>'provider_accepted' or c.mode='send_once')
 and (p_result<>'simulated_failure' or c.mode='simulate_failure');
 return found;
end; $$;
revoke all on function public.pc360_finish_commercial_fault_test(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.pc360_finish_commercial_fault_test(uuid,uuid,text,text) to service_role;

create function public.pc360_my_commercial_fault_test_state(p_job uuid)
returns text language sql stable security definer set search_path='' as $$
 select case when q.state='delivered' then 'provider_accepted'
  when q.state='failed' then 'failed'
  when c.request_at < now()-interval '35 seconds' then 'unconfirmed'
  else 'pending' end
 from pc360_internal.commercial_alert_test_campaign c
 join pc360_internal.job_alert_outbox q on q.job_id=c.job_id
 where q.job_id=p_job and c.manager_id=(select auth.uid()) and exists (
  select 1 from public.pc360_business_members m
  where m.org_id=c.org_id and m.user_id=(select auth.uid()) and m.role='manager'
 );
$$;
revoke all on function public.pc360_my_commercial_fault_test_state(uuid) from public,anon,authenticated,service_role;
grant execute on function public.pc360_my_commercial_fault_test_state(uuid) to authenticated;
