-- Commercial staging only: preserve historical alerts and expose an admin-only health summary.
update pc360_internal.job_alert_outbox a set state='simulated',last_error_code='archived_fictional_pending',available_at='infinity'
from public.pc360_business_jobs j join public.pc360_business_orgs o on o.id=j.org_id
where j.id=a.job_id and a.state='pending'
and o.name in ('Example Commercial Test Portfolio','Fictional handover park','Fictional mock park QA','Fictional unrelated park QA')
and not exists(select 1 from pc360_internal.job_alert_staging_slot s where s.job_id=a.job_id and s.expires_at>now())
and not exists(select 1 from pc360_internal.commercial_alert_test_campaign c where c.job_id=a.job_id and c.expires_at>now());
create function pc360_internal.commercial_admin_notification_health()
returns table(kind text,state text,total bigint)
language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.pc360_business_operators o where o.user_id=auth.uid()) then raise exception 'Administrator access required' using errcode='42501'; end if;
 return query select 'Fault alert'::text,a.state,count(*) from pc360_internal.job_alert_outbox a group by a.state
 union all select 'Staff invitation'::text,b.state,count(*) from pc360_self_service.invite_email_outbox b group by b.state;
end $$;
revoke all on function pc360_internal.commercial_admin_notification_health() from public,anon,authenticated;
grant usage on schema pc360_internal to authenticated;
grant execute on function pc360_internal.commercial_admin_notification_health() to authenticated;
create function public.pc360_commercial_admin_notification_health() returns table(kind text,state text,total bigint)
language sql security invoker set search_path='' as $$ select * from pc360_internal.commercial_admin_notification_health() $$;
revoke all on function public.pc360_commercial_admin_notification_health() from public,anon,authenticated;
grant execute on function public.pc360_commercial_admin_notification_health() to authenticated;
