-- LIVE STAGING ONLY. Close the fixture diary and remove its actual stored bytes via
-- Supabase Storage API/UI FIRST. Never delete storage.objects directly.
-- This cleanup deliberately refuses any unexpected reuse or incomplete byte deletion.
begin;
do $$
declare
 v_org constant uuid := 'c63ff671-6d99-4822-a98d-f6eda1bb0010';
 v_property constant uuid := 'ccc5fdf4-78b8-47dc-b614-4f101c90dc64';
 v_job constant uuid := 'fb86a894-246d-4638-9554-7b92a8a13b54';
 v_user constant uuid := '960f86a5-ad6c-4153-b336-650ee00480ec';
 v_certificate constant uuid := '6b3831c8-17d2-8eb0-a65e-0b0077db452e';
 v_inspection uuid;
 v_assignment uuid;
begin
 if to_regclass('pc360_notify.routes') is null or not exists(select 1 from pc360_notify.settings
  where singleton and site_url='https://propertycare360-business-testing.onrender.com') then
  raise exception 'Cleanup is restricted to Commercial staging';
 end if;
 -- Locks also block new child rows from referencing the fixture during cleanup.
 perform 1 from public.pc360_business_properties where id=v_property for update;
 perform 1 from public.pc360_business_jobs where id=v_job for update;
 perform 1 from public.pc360_business_job_assignments where job_id=v_job for update;
 perform 1 from public.pc360_business_inspections where property_id=v_property for update;
 perform 1 from public.pc360_business_certificates where job_id=v_job or id=v_certificate for update;
 if not exists(select 1 from public.pc360_business_properties p where p.id=v_property
  and p.org_id=v_org and p.name='[STAGING ONLY] Engineer byte upload acceptance'
  and p.property_type='caravan' and p.fuel='lpg' and p.postcode is null)
  or not exists(select 1 from public.pc360_business_jobs j where j.id=v_job and j.org_id=v_org
   and j.property_id=v_property and j.requested_by=v_user
   and j.issue='STAGING ONLY - engineer photo and PDF byte upload acceptance. Synthetic job; no attendance or customer contact required.'
   and j.status in ('Planned','In progress','Completed') and j.reported_impact='routine'
   and j.appointment_at is null and j.guest_arrival is null and j.appliance_model is null
   and j.fault_code is null and j.fault_context is null and j.completion_follow_up is null
   and ((j.status='Completed' and j.completion_outcome='resolved' and j.completed_at is not null
     and j.completion_summary='STAGING ONLY - upload transport acceptance completed; no real work was carried out.')
    or (j.status<>'Completed' and j.completion_outcome is null and j.completion_summary is null and j.completed_at is null))) then
  raise exception 'Fixture identity or expected progress changed; inspect rather than delete';
 end if;
 select a.assignment_id into v_assignment from public.pc360_business_job_assignments a
  where a.job_id=v_job and a.engineer_user_id=v_user and a.assigned_by=v_user;
 if v_assignment is null then raise exception 'Expected Adam assignment changed';end if;
 if exists(select 1 from public.pc360_business_jobs where property_id=v_property and id<>v_job)
  or exists(select 1 from public.pc360_business_appliances where property_id=v_property)
  or exists(select 1 from pc360_internal.mock_fault_routes where location_id=v_property)
  or exists(select 1 from pc360_internal.commercial_alert_test_campaign where property_id=v_property)
  or exists(select 1 from pc360_self_service.invites where property_id=v_property)
  or exists(select 1 from public.pc360_business_quotes where job_id=v_job)
  or exists(select 1 from public.pc360_business_work_logs where job_id=v_job)
  or exists(select 1 from pc360_notify.outbox where event_id in (v_job,v_assignment))
  or exists(select 1 from pc360_internal.job_alert_outbox where job_id=v_job) then
  raise exception 'Fixture gained unexpected dependencies or notifications; inspect before cleanup';
 end if;
 -- Refuse newly introduced cascade paths that were not present in the schema review.
 if exists(select 1 from pg_constraint where contype='f'
  and confrelid in ('public.pc360_business_properties'::regclass,'public.pc360_business_jobs'::regclass,
   'public.pc360_business_inspections'::regclass,'public.pc360_business_certificates'::regclass)
  and conrelid not in ('public.pc360_business_appliances'::regclass,'public.pc360_business_inspections'::regclass,
   'public.pc360_business_certificates'::regclass,'public.pc360_business_reminder_outbox'::regclass,
   'public.pc360_business_jobs'::regclass,'public.pc360_business_work_logs'::regclass,
   'public.pc360_business_quotes'::regclass,'pc360_internal.mock_fault_routes'::regclass,
   'public.pc360_business_job_assignments'::regclass,'pc360_internal.job_alert_outbox'::regclass,
   'pc360_internal.commercial_alert_test_campaign'::regclass,'pc360_self_service.invites'::regclass)) then
  raise exception 'New foreign-key dependency requires review before fixture cleanup';
 end if;
 if exists(select 1 from public.pc360_business_certificates c
  where (c.job_id=v_job or c.id=v_certificate or c.inspection_id in
   (select id from public.pc360_business_inspections where property_id=v_property))
   and (c.id<>v_certificate or c.org_id<>v_org or c.job_id is distinct from v_job
    or c.uploaded_by is distinct from v_user or c.title<>'STAGING ONLY - byte upload service record'
    or c.file_sha256 is distinct from '9ac623d8f3cf5a3f8cc3b5a12f0b23543e536151930a398b9fff4d284404e2de')) then
  raise exception 'Unexpected certificate data; no metadata was deleted';
 end if;
 select c.inspection_id into v_inspection from public.pc360_business_certificates c where c.id=v_certificate;
 if (select count(*) from public.pc360_business_inspections where property_id=v_property)
   <>(case when v_inspection is null then 0 else 1 end)
  or exists(select 1 from public.pc360_business_inspections i where i.property_id=v_property
   and (i.id is distinct from v_inspection or i.org_id<>v_org or i.kind<>'other'
    or i.confirmed_due_date is not null or i.evidence_note is not null))
  or (v_inspection is not null and not exists(select 1 from public.pc360_business_inspections
   where id=v_inspection and property_id=v_property and org_id=v_org))
  or exists(select 1 from public.pc360_business_reminder_outbox where inspection_id=v_inspection) then
  raise exception 'Unexpected inspection or reminder data; inspect before cleanup';
 end if;
 if exists(select 1 from storage.objects o where o.name like v_job::text||'/%'
  or o.name=v_org::text||'/'||v_certificate::text||'.pdf'
  or exists(select 1 from public.pc360_business_certificates c where c.job_id=v_job
   and o.name=c.org_id::text||'/'||c.id::text||'.pdf')) then
  raise exception 'Stored bytes remain: delete exact fixture objects through Storage API/UI before metadata cleanup';
 end if;
 delete from public.pc360_business_certificates where id=v_certificate and job_id=v_job;
 delete from public.pc360_business_inspections where id=v_inspection and property_id=v_property;
 delete from public.pc360_business_job_assignments where job_id=v_job and assignment_id=v_assignment;
 delete from public.pc360_business_jobs where id=v_job and property_id=v_property;
 delete from public.pc360_business_properties where id=v_property and org_id=v_org;
 if exists(select 1 from pc360_notify.outbox where event_id in (v_job,v_assignment)) then
  raise exception 'Cleanup unexpectedly created a notification; transaction rolled back';
 end if;
end $$;
commit;
select jsonb_build_object(
 'properties',(select count(*) from public.pc360_business_properties where id='ccc5fdf4-78b8-47dc-b614-4f101c90dc64'),
 'jobs',(select count(*) from public.pc360_business_jobs where id='fb86a894-246d-4638-9554-7b92a8a13b54'),
 'assignments',(select count(*) from public.pc360_business_job_assignments where job_id='fb86a894-246d-4638-9554-7b92a8a13b54'),
 'inspections',(select count(*) from public.pc360_business_inspections where property_id='ccc5fdf4-78b8-47dc-b614-4f101c90dc64'),
 'certificates',(select count(*) from public.pc360_business_certificates where job_id='fb86a894-246d-4638-9554-7b92a8a13b54'
  or id='6b3831c8-17d2-8eb0-a65e-0b0077db452e'),
 'storage_objects',(select count(*) from storage.objects where name like 'fb86a894-246d-4638-9554-7b92a8a13b54/%'
  or name='c63ff671-6d99-4822-a98d-f6eda1bb0010/6b3831c8-17d2-8eb0-a65e-0b0077db452e.pdf'),
 'legacy_alerts',(select count(*) from pc360_internal.job_alert_outbox where job_id='fb86a894-246d-4638-9554-7b92a8a13b54')
) as remaining_fixture_rows;
