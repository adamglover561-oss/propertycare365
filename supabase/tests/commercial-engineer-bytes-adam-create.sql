-- LIVE STAGING ONLY: one synthetic Adam assignment for actual JPEG/PDF byte transport.
-- Execute only after release owner confirms migrations, worker and staged page are ready.
-- This fixture sends no email. Every new fault/assignment/legacy outbox row is removed
-- in this same transaction, before any concurrent worker can observe it.
-- This is fixture setup, not proof of authenticated browser or Storage access.
begin;
do $$ begin
 if to_regclass('pc360_notify.routes') is null
  or to_regprocedure('public.pc360_notify_revalidate(text,uuid,uuid,text)') is null
  or to_regprocedure('public.pc360_engineer_create_certificate(uuid,uuid,text,text,text,date,text)') is null
  or not exists(select 1 from pc360_notify.settings where singleton and enabled
   and site_url='https://propertycare360-business-testing.onrender.com') then
  raise exception 'Both new Commercial staging engineer migrations are required';
 end if;
 if not exists(select 1 from auth.users u
  join public.pc360_business_operators o on o.user_id=u.id
  join public.pc360_business_engineers e on e.user_id=u.id and e.active
  where u.id='960f86a5-ad6c-4153-b336-650ee00480ec'
   and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now())) then
  raise exception 'Existing verified Adam operator and active engineer are required';
 end if;
 if not exists(select 1 from pc360_notify.routes r join public.pc360_business_orgs o on o.id=r.org_id
  where r.org_id='c63ff671-6d99-4822-a98d-f6eda1bb0010' and o.name='Fictional handover park'
   and r.admin_user='960f86a5-ad6c-4153-b336-650ee00480ec' and r.enabled and r.test_only) then
  raise exception 'Existing fictional staging park or Adam-only test route changed';
 end if;
 -- Stop if another trigger could introduce an unreviewed side effect.
 if exists(select 1 from pg_trigger t where not t.tgisinternal and t.tgenabled<>'D'
  and t.tgrelid='public.pc360_business_properties'::regclass)
  or exists(select 1 from pg_trigger t where not t.tgisinternal and t.tgenabled<>'D'
   and t.tgrelid='public.pc360_business_jobs'::regclass and t.tgname not in
    ('pc360_00_guard_assignee_job_update','pc360_auto_fault_enqueue','pc360_enqueue_job_alert',
     'pc360_guard_job_completion','pc360_stamp_job_status'))
  or exists(select 1 from pg_trigger t where not t.tgisinternal and t.tgenabled<>'D'
   and t.tgrelid='public.pc360_business_job_assignments'::regclass
   and t.tgname not in ('pc360_00_guard_assignment','pc360_assignment_notify')) then
  raise exception 'Unreviewed fixture trigger: inspect side effects before creating test data';
 end if;
 if exists(select 1 from public.pc360_business_properties where id='ccc5fdf4-78b8-47dc-b614-4f101c90dc64')
  or exists(select 1 from public.pc360_business_jobs where id='fb86a894-246d-4638-9554-7b92a8a13b54')
  or exists(select 1 from public.pc360_business_certificates where id='6b3831c8-17d2-8eb0-a65e-0b0077db452e')
  or exists(select 1 from pc360_notify.outbox where event_id='fb86a894-246d-4638-9554-7b92a8a13b54')
  or exists(select 1 from storage.objects where name like 'fb86a894-246d-4638-9554-7b92a8a13b54/%'
   or name='c63ff671-6d99-4822-a98d-f6eda1bb0010/6b3831c8-17d2-8eb0-a65e-0b0077db452e.pdf') then
  raise exception 'Byte fixture already exists or has residual evidence; inspect its status first';
 end if;
end $$;
set local "request.jwt.claims"='{"sub":"960f86a5-ad6c-4153-b336-650ee00480ec","role":"authenticated"}';
insert into public.pc360_business_properties(id,org_id,name,property_type,fuel) values
 ('ccc5fdf4-78b8-47dc-b614-4f101c90dc64','c63ff671-6d99-4822-a98d-f6eda1bb0010',
  '[STAGING ONLY] Engineer byte upload acceptance','caravan','lpg');
insert into public.pc360_business_jobs(id,org_id,property_id,requested_by,issue,status,reported_impact) values
 ('fb86a894-246d-4638-9554-7b92a8a13b54','c63ff671-6d99-4822-a98d-f6eda1bb0010',
  'ccc5fdf4-78b8-47dc-b614-4f101c90dc64','960f86a5-ad6c-4153-b336-650ee00480ec',
  'STAGING ONLY - engineer photo and PDF byte upload acceptance. Synthetic job; no attendance or customer contact required.',
  'Planned','routine');
insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values
 ('fb86a894-246d-4638-9554-7b92a8a13b54','960f86a5-ad6c-4153-b336-650ee00480ec');
do $$ declare v_assignment uuid; begin
 select assignment_id into strict v_assignment from public.pc360_business_job_assignments
  where job_id='fb86a894-246d-4638-9554-7b92a8a13b54';
 if (select count(*) from pc360_notify.outbox where kind='assignment' and event_id=v_assignment
   and org_id='c63ff671-6d99-4822-a98d-f6eda1bb0010' and state='queued'
   and lease is null and send_attempted_at is null)<>1 then
  raise exception 'Expected one fresh unleased assignment notification to suppress';
 end if;
 if exists(select 1 from pc360_notify.outbox
  where event_id in (v_assignment,'fb86a894-246d-4638-9554-7b92a8a13b54'::uuid)
   and (org_id<>'c63ff671-6d99-4822-a98d-f6eda1bb0010' or state<>'queued'
    or lease is not null or send_attempted_at is not null
    or not ((kind='assignment' and event_id=v_assignment)
     or (kind='fault' and event_id='fb86a894-246d-4638-9554-7b92a8a13b54'))))
  or exists(select 1 from pc360_internal.job_alert_outbox
   where job_id='fb86a894-246d-4638-9554-7b92a8a13b54'
    and (state<>'pending' or attempts<>0 or provider_ref is not null)) then
  raise exception 'Unexpected notification state: rollback fixture without touching other data';
 end if;
 delete from pc360_notify.outbox where kind='fault' and event_id='fb86a894-246d-4638-9554-7b92a8a13b54';
 delete from pc360_notify.outbox where kind='assignment' and event_id=v_assignment;
 delete from pc360_internal.job_alert_outbox where job_id='fb86a894-246d-4638-9554-7b92a8a13b54';
 if exists(select 1 from pc360_notify.outbox where event_id in (v_assignment,'fb86a894-246d-4638-9554-7b92a8a13b54'::uuid))
  or exists(select 1 from pc360_internal.job_alert_outbox where job_id='fb86a894-246d-4638-9554-7b92a8a13b54') then
  raise exception 'Notification suppression invariant failed';
 end if;
end $$;
commit;
select j.id as job_id,j.property_id,a.assignment_id,a.engineer_user_id,j.status,
 (select count(*) from pc360_notify.outbox q where q.event_id in (j.id,a.assignment_id)) as notification_rows,
 (select count(*) from pc360_internal.job_alert_outbox q where q.job_id=j.id) as legacy_notification_rows
 from public.pc360_business_jobs j join public.pc360_business_job_assignments a on a.job_id=j.id
 where j.id='fb86a894-246d-4638-9554-7b92a8a13b54';
