-- Remove only the notification acceptance fixture after recording the provider receipt.
-- Never remove Adam's account/access, the existing park, route, settings or another job.
begin;
do $$ begin
 if to_regclass('pc360_notify.routes') is null or not exists(select 1 from pc360_notify.settings
  where site_url='https://propertycare360-business-testing.onrender.com') then
  raise exception 'Cleanup is restricted to Commercial staging';
 end if;
 if exists(select 1 from public.pc360_business_properties where id='bc130e41-6ba1-49bf-a43e-dc8fb7499ad1'
  and (org_id<>'c63ff671-6d99-4822-a98d-f6eda1bb0010' or name<>'[STAGING ONLY] Engineer notification acceptance 2026-12-13'))
  or exists(select 1 from public.pc360_business_jobs where id='effd6580-64b4-46c5-8a7f-48cf147f8f75'
   and (property_id<>'bc130e41-6ba1-49bf-a43e-dc8fb7499ad1' or issue<>'STAGING ONLY - engineer assignment notification acceptance. Synthetic job; no attendance or customer contact required.')) then
  raise exception 'Fixture identity changed; inspect before cleanup';
 end if;
 perform 1 from pc360_notify.outbox q join public.pc360_business_job_assignments a on q.kind='assignment' and q.event_id=a.assignment_id
  where a.job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75' for update of q;
 if exists(select 1 from pc360_notify.outbox q join public.pc360_business_job_assignments a on q.kind='assignment' and q.event_id=a.assignment_id
  where a.job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75' and q.state in ('processing','provider_unknown')) then
  raise exception 'Reconcile the in-flight/uncertain provider outcome before removing its evidence';
 end if;
 if exists(select 1 from storage.objects where bucket_id='pc360-commercial-photos' and name like 'effd6580-64b4-46c5-8a7f-48cf147f8f75/%')
  or exists(select 1 from public.pc360_business_certificates where job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75')
  or exists(select 1 from public.pc360_business_quotes where job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75')
  or exists(select 1 from public.pc360_business_work_logs where job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75') then
  raise exception 'Notification fixture was reused; review its new evidence and clean Storage via the Storage API first';
 end if;
end $$;
delete from pc360_notify.outbox q using public.pc360_business_job_assignments a
 where q.kind='assignment' and q.event_id=a.assignment_id and a.job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75';
delete from pc360_notify.outbox where kind='fault' and event_id='effd6580-64b4-46c5-8a7f-48cf147f8f75';
delete from public.pc360_business_job_assignments where job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75';
delete from public.pc360_business_jobs where id='effd6580-64b4-46c5-8a7f-48cf147f8f75' and property_id='bc130e41-6ba1-49bf-a43e-dc8fb7499ad1';
delete from public.pc360_business_properties where id='bc130e41-6ba1-49bf-a43e-dc8fb7499ad1' and org_id='c63ff671-6d99-4822-a98d-f6eda1bb0010';
commit;
select
 (select count(*) from public.pc360_business_jobs where id='effd6580-64b4-46c5-8a7f-48cf147f8f75') as fixture_jobs_remaining,
 (select count(*) from public.pc360_business_properties where id='bc130e41-6ba1-49bf-a43e-dc8fb7499ad1') as fixture_properties_remaining,
 (select count(*) from public.pc360_business_job_assignments where job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75') as fixture_assignments_remaining,
 (select count(*) from pc360_internal.job_alert_outbox where job_id='effd6580-64b4-46c5-8a7f-48cf147f8f75') as fixture_legacy_alerts_remaining;
