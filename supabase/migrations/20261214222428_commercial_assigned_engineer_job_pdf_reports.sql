-- Private job PDFs live in a separate prefix of the existing 10 MiB PDF bucket.
-- Neither filing nor downloading changes the job, inspection or service dates.
do $preflight$
begin
 if not exists (select 1 from storage.buckets where id='pc360-business-certificates'
   and public=false and allowed_mime_types=array['application/pdf']::text[]
   and file_size_limit=10485760) then
   raise exception 'Private PDF bucket with 10 MiB limit required';
 end if;
end $preflight$;

-- A file is immutable. A repeat upload of the same PDF for the same job
-- uses the same name. There is deliberately no update or delete policy.
create policy pc360_job_report_file_insert on storage.objects
 for insert to authenticated with check (
  bucket_id='pc360-business-certificates'
  and name ~ '^job-reports/[0-9a-f-]{36}/[0-9a-f]{64}[.]pdf$'
  and exists (
    select 1 from public.pc360_business_job_assignments a
    join public.pc360_business_jobs j on j.id=a.job_id
    where a.engineer_user_id=(select auth.uid())
      and a.job_id::text=split_part(objects.name,'/',2)
      and j.status='Completed' and j.completed_at is not null
  )
 );

create policy pc360_job_report_file_read on storage.objects
 for select to authenticated using (
  bucket_id='pc360-business-certificates'
  and name ~ '^job-reports/[0-9a-f-]{36}/[0-9a-f]{64}[.]pdf$'
  and exists (
    select 1 from public.pc360_business_jobs j
    where j.id::text=split_part(objects.name,'/',2)
      and j.status='Completed' and j.completed_at is not null
      and (exists (select 1 from public.pc360_business_members m
         where m.org_id=j.org_id and m.user_id=(select auth.uid()) and m.role='manager')
       or exists (select 1 from public.pc360_business_job_assignments a
         where a.job_id=j.id and a.engineer_user_id=(select auth.uid())))
  )
 );

-- The stored file is the record. Incomplete uploads cannot leave a customer
-- with an empty report. Company and property come only from the completed job.
create function public.pc360_commercial_job_reports(
 p_org uuid default null, p_job uuid default null, p_property uuid default null,
 p_offset integer default 0, p_file text default null
) returns table(job_id uuid,property_id uuid,completed_at timestamptz,
 uploaded_at timestamptz,title text,file_path text)
 language sql stable security invoker set search_path='' as $reports$
 select j.id,j.property_id,j.completed_at,o.created_at,
   coalesce(nullif(left(btrim(regexp_replace(o.user_metadata->>'title','[[:cntrl:]]',' ','g')),120),''),'Engineer report'),
   o.name
 from storage.objects o
 join public.pc360_business_jobs j on j.id::text=split_part(o.name,'/',2)
 where o.bucket_id='pc360-business-certificates'
   and o.name ~ '^job-reports/[0-9a-f-]{36}/[0-9a-f]{64}[.]pdf$'
   and j.status='Completed' and j.completed_at is not null
   and (p_property is null or j.property_id=p_property)
   and (p_file is null or o.name=p_file)
   and (
     (p_org is not null and j.org_id=p_org and p_job is null
      and exists(select 1 from public.pc360_business_members m
        where m.org_id=j.org_id and m.user_id=(select auth.uid()) and m.role='manager'))
     or (p_org is null and j.id=p_job and exists(
       select 1 from public.pc360_business_job_assignments a
       where a.job_id=j.id and a.engineer_user_id=(select auth.uid())))
   )
 order by o.created_at desc,o.name
 limit 26 offset greatest(0,coalesce(p_offset,0))
$reports$;
revoke all on function public.pc360_commercial_job_reports(uuid,uuid,uuid,integer,text) from public,anon;
grant execute on function public.pc360_commercial_job_reports(uuid,uuid,uuid,integer,text) to authenticated;
notify pgrst,'reload schema';
