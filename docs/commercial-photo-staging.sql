-- Commercial staging only: private job photographs.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('pc360-commercial-photos','pc360-commercial-photos',false,5242880,array['image/jpeg','image/png','image/webp']);
-- One photo per kind per job, immutable from the client. A member must be able to read the job under its existing RLS.
create policy commercial_photo_read on storage.objects for select to authenticated using (
 bucket_id='pc360-commercial-photos' and exists (
 select 1 from public.pc360_business_jobs j
 where name in (j.id::text||'/fault.jpg',j.id::text||'/before.jpg',j.id::text||'/after.jpg')
 )
);
create policy commercial_photo_insert on storage.objects for insert to authenticated with check (
 bucket_id='pc360-commercial-photos' and exists (
 select 1 from public.pc360_business_jobs j
 where j.status not in ('Completed','Cancelled') and (
 (name=j.id::text||'/fault.jpg' and exists (
 select 1 from public.pc360_business_members m where m.org_id=j.org_id and m.user_id=(select auth.uid()) and m.role='manager'
 ))
 or (name in (j.id::text||'/before.jpg',j.id::text||'/after.jpg') and exists (
 select 1 from public.pc360_business_operators o where o.user_id=(select auth.uid())
 ))
 )
 )
);
