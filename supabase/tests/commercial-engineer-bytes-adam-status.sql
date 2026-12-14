-- Read-only. This records metadata; genuine byte transport also requires authenticated UI upload/download.
with fixture as (
 select 'c63ff671-6d99-4822-a98d-f6eda1bb0010'::uuid as org_id,
  'ccc5fdf4-78b8-47dc-b614-4f101c90dc64'::uuid as property_id,
  'fb86a894-246d-4638-9554-7b92a8a13b54'::uuid as job_id,
  '6b3831c8-17d2-8eb0-a65e-0b0077db452e'::uuid as certificate_id
)
select jsonb_build_object(
 'property',(select to_jsonb(p) from public.pc360_business_properties p where p.id=f.property_id),
 'job',(select to_jsonb(j) from public.pc360_business_jobs j where j.id=f.job_id),
 'assignment',(select to_jsonb(a) from public.pc360_business_job_assignments a where a.job_id=f.job_id),
 'certificates',(select coalesce(jsonb_agg(jsonb_build_object('certificate',to_jsonb(c),'inspection',to_jsonb(i))), '[]'::jsonb)
  from public.pc360_business_certificates c join public.pc360_business_inspections i on i.id=c.inspection_id
  where c.job_id=f.job_id or c.id=f.certificate_id or i.property_id=f.property_id),
 'storage_objects',(select coalesce(jsonb_agg(jsonb_build_object('bucket_id',o.bucket_id,'name',o.name,
   'size',o.metadata->>'size','mimetype',o.metadata->>'mimetype','created_at',o.created_at)), '[]'::jsonb)
  from storage.objects o where o.name like f.job_id::text||'/%'
   or o.name=f.org_id::text||'/'||f.certificate_id::text||'.pdf'
   or exists(select 1 from public.pc360_business_certificates c where c.job_id=f.job_id
    and o.name=c.org_id::text||'/'||c.id::text||'.pdf')),
 'notification_rows',(select count(*) from pc360_notify.outbox q where q.event_id=f.job_id
  or exists(select 1 from public.pc360_business_job_assignments a where a.job_id=f.job_id and q.event_id=a.assignment_id)),
 'legacy_notification_rows',(select count(*) from pc360_internal.job_alert_outbox q where q.job_id=f.job_id),
 'expected_pdf_sha256','9ac623d8f3cf5a3f8cc3b5a12f0b23543e536151930a398b9fff4d284404e2de',
 'expected_pdf_size',2020,
 'expected_certificate_id',f.certificate_id,
 'note','Expected two private JPEGs and one finalized PDF; byte download verification is separate.'
) as byte_fixture_status from fixture f;
