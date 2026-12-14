-- LIVE STAGING ACCEPTANCE ONLY. Unlike the rollback suite, this commits one assignment email.
-- Run only after the two engineer migrations, rollback tests, pilot page and new staging worker are ready.
-- The existing minute scheduler sends the email; no token or provider key is read or changed here.
begin;
do $$ begin
 if to_regclass('pc360_notify.routes') is null
  or to_regprocedure('public.pc360_notify_revalidate(text,uuid,uuid,text)') is null
  or not exists(select 1 from pc360_notify.settings where enabled and site_url='https://propertycare360-business-testing.onrender.com') then
  raise exception 'New Commercial staging notification worker contract is required';
 end if;
 if not exists(select 1 from auth.users u
  join public.pc360_business_operators o on o.user_id=u.id
  join public.pc360_business_engineers e on e.user_id=u.id and e.active
  where u.id='960f86a5-ad6c-4153-b336-650ee00480ec' and lower(u.email)='adamglover561@gmail.com'
   and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now())) then
  raise exception 'The existing verified Adam operator/engineer is required';
 end if;
 if not exists(select 1 from pc360_notify.routes r join public.pc360_business_orgs o on o.id=r.org_id
  where r.org_id='c63ff671-6d99-4822-a98d-f6eda1bb0010' and o.name='Fictional handover park'
   and r.admin_user='960f86a5-ad6c-4153-b336-650ee00480ec' and r.enabled and r.test_only) then
  raise exception 'Existing Adam-only fictional staging route changed';
 end if;
 if exists(select 1 from public.pc360_business_jobs where id='effd6580-64b4-46c5-8a7f-48cf147f8f75')
  or exists(select 1 from public.pc360_business_properties where id='bc130e41-6ba1-49bf-a43e-dc8fb7499ad1') then
  raise exception 'Acceptance fixture already exists; inspect its status instead of queuing another email';
 end if;
 if exists(select 1 from pc360_notify.outbox where state in ('queued','processing')) then
  raise exception 'Review other pending staging notifications before this single-email acceptance test';
 end if;
 if (select count(*) from pc360_notify.outbox where leased_at>now()-interval '24 hours')>=20 then
  raise exception 'Staging rolling-day limit reached; do not bypass the limit';
 end if;
end $$;
set local "request.jwt.claims"='{"sub":"960f86a5-ad6c-4153-b336-650ee00480ec","role":"authenticated"}';
insert into public.pc360_business_properties(id,org_id,name,property_type,fuel) values
 ('bc130e41-6ba1-49bf-a43e-dc8fb7499ad1','c63ff671-6d99-4822-a98d-f6eda1bb0010','[STAGING ONLY] Engineer notification acceptance 2026-12-13','caravan','lpg');
insert into public.pc360_business_jobs(id,org_id,property_id,requested_by,issue,status) values
 ('effd6580-64b4-46c5-8a7f-48cf147f8f75','c63ff671-6d99-4822-a98d-f6eda1bb0010','bc130e41-6ba1-49bf-a43e-dc8fb7499ad1','960f86a5-ad6c-4153-b336-650ee00480ec',
  'STAGING ONLY - engineer assignment notification acceptance. Synthetic job; no attendance or customer contact required.','Planned');

-- Suppress only this synthetic job's ordinary fault alerts before the transaction commits.
-- No concurrent worker can observe these uncommitted fault rows. Existing routes and queues are untouched.
delete from pc360_notify.outbox where kind='fault' and event_id='effd6580-64b4-46c5-8a7f-48cf147f8f75';
delete from pc360_internal.job_alert_outbox where job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75';
insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values
 ('effd6580-64b4-46c5-8a7f-48cf147f8f75','960f86a5-ad6c-4153-b336-650ee00480ec');
do $$ declare v_assignment uuid; v_recipient text; begin
 select assignment_id into v_assignment from public.pc360_business_job_assignments where job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75';
 select recipient into v_recipient from pc360_notify.delivery_target('assignment',v_assignment,'c63ff671-6d99-4822-a98d-f6eda1bb0010');
 if v_recipient is distinct from 'adamglover561@gmail.com'
  or (select count(*) from pc360_notify.outbox where kind='assignment' and event_id=v_assignment and state='queued')<>1
  or exists(select 1 from pc360_notify.outbox where kind='fault' and event_id='effd6580-64b4-46c5-8a7f-48cf147f8f75')
  or exists(select 1 from pc360_internal.job_alert_outbox where job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75') then
  raise exception 'Single Adam-only assignment queue invariant failed';
 end if;
end $$;
commit;
select a.job_id,a.assignment_id,q.id as notification_id,q.state,q.created_at
 from public.pc360_business_job_assignments a join pc360_notify.outbox q on q.kind='assignment' and q.event_id=a.assignment_id
 where a.job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75';
