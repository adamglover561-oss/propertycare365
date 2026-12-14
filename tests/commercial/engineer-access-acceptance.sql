-- Run only on isolated Commercial staging after the engineer migration.
-- Every fixture, storage metadata row, and queued notification is rolled back.
-- This exercises real RLS/privileges/RPCs; it does not call a worker or send mail.
-- Storage byte transport must additionally be tested with the authenticated API.
begin;

insert into auth.users(id,email,email_confirmed_at,aud,role,raw_user_meta_data) values
 ('e6130000-0000-4000-8000-000000000001','operator-engineer-qa@example.invalid',now(),'authenticated','authenticated','{}'),
 ('e6130000-0000-4000-8000-000000000002','engineer-qa@example.invalid',now(),'authenticated','authenticated','{}'),
 ('e6130000-0000-4000-8000-000000000003','outsider-engineer-qa@example.invalid',now(),'authenticated','authenticated','{"role":"engineer","active":true}'),
 ('e6130000-0000-4000-8000-000000000004','owner-a-engineer-qa@example.invalid',now(),'authenticated','authenticated','{}'),
 ('e6130000-0000-4000-8000-000000000005','owner-b-engineer-qa@example.invalid',now(),'authenticated','authenticated','{}'),
 ('e6130000-0000-4000-8000-000000000006','unverified-engineer-qa@example.invalid',null,'authenticated','authenticated','{}');
insert into public.pc360_business_operators(user_id) values('e6130000-0000-4000-8000-000000000001');
insert into public.pc360_business_orgs(id,name) values
 ('e6130000-0000-4000-8000-000000000010','Fictional engineer QA A'),
 ('e6130000-0000-4000-8000-000000000011','Fictional engineer QA B');
insert into public.pc360_business_members(org_id,user_id,role) values
 ('e6130000-0000-4000-8000-000000000010','e6130000-0000-4000-8000-000000000004','manager'),
 ('e6130000-0000-4000-8000-000000000011','e6130000-0000-4000-8000-000000000005','manager');
insert into public.pc360_business_properties(id,org_id,name,property_type,fuel) values
 ('e6130000-0000-4000-8000-000000000020','e6130000-0000-4000-8000-000000000010','Fictional assigned location','caravan','lpg'),
 ('e6130000-0000-4000-8000-000000000021','e6130000-0000-4000-8000-000000000010','Fictional unassigned location','caravan','lpg'),
 ('e6130000-0000-4000-8000-000000000022','e6130000-0000-4000-8000-000000000011','Fictional other tenant','caravan','lpg');
insert into public.pc360_business_jobs(id,org_id,property_id,requested_by,issue,status) values
 ('e6130000-0000-4000-8000-000000000030','e6130000-0000-4000-8000-000000000010','e6130000-0000-4000-8000-000000000020','e6130000-0000-4000-8000-000000000004','Fictional engineer QA assignment','Planned'),
 ('e6130000-0000-4000-8000-000000000031','e6130000-0000-4000-8000-000000000010','e6130000-0000-4000-8000-000000000021','e6130000-0000-4000-8000-000000000004','Fictional engineer QA unassigned','Planned'),
 ('e6130000-0000-4000-8000-000000000032','e6130000-0000-4000-8000-000000000011','e6130000-0000-4000-8000-000000000022','e6130000-0000-4000-8000-000000000005','Fictional engineer QA other tenant','Planned');

-- Metadata-based self-enrolment and customer calls must never grant access.
set local role authenticated;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000003","role":"authenticated","user_metadata":{"role":"engineer","active":true}}';
do $$ begin
 if exists(select 1 from public.pc360_claim_engineer_access()) then raise exception 'Unapproved user claimed engineer access'; end if;
 begin
  perform public.pc360_operator_set_engineer('outsider-engineer-qa@example.invalid','Unapproved',true);
  raise exception 'Non-operator granted engineer access';
 exception when insufficient_privilege then null; end;
 begin
  perform public.pc360_operator_list_engineers();
  raise exception 'Non-operator listed private engineer email approvals';
 exception when insufficient_privilege then null; end;
end $$;

-- Operator approval binds verified accounts and leaves unverified/new users pending.
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000001","role":"authenticated"}';
do $$ declare r record; begin
 select * into r from public.pc360_operator_set_engineer(' ENGINEER-QA@EXAMPLE.INVALID ','Fictional engineer',true);
 if r.user_id<>'e6130000-0000-4000-8000-000000000002'::uuid or not r.claimed or not r.active then raise exception 'Verified engineer binding failed'; end if;
 select * into r from public.pc360_operator_set_engineer('unverified-engineer-qa@example.invalid','Unverified QA',true);
 if r.user_id is not null or r.claimed then raise exception 'Unverified account was activated'; end if;
 select * into r from public.pc360_operator_set_engineer('pending-engineer-qa@example.invalid','Pending QA',true);
 if r.user_id is not null or r.claimed then raise exception 'Unknown account was activated'; end if;
 perform public.pc360_operator_set_engineer('operator-engineer-qa@example.invalid','Dual-role operator QA',true);
 if not exists(select 1 from public.pc360_business_operators where user_id=auth.uid()) then raise exception 'Engineer grant removed operator access'; end if;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000006","role":"authenticated"}';
do $$ begin
 if exists(select 1 from public.pc360_claim_engineer_access()) then raise exception 'Unverified email claimed pending approval'; end if;
end $$;
-- An operator can revoke and explicitly reapprove before email verification.
-- The later claim honours the fresh pending approval, not a stale revoked grant.
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000001","role":"authenticated"}';
select * from public.pc360_operator_set_engineer('unverified-engineer-qa@example.invalid','Unverified QA',false);
select * from public.pc360_operator_set_engineer('unverified-engineer-qa@example.invalid','Unverified QA',true);
reset role;
update auth.users set email_confirmed_at=now() where id='e6130000-0000-4000-8000-000000000006';
set local role authenticated;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000006","role":"authenticated"}';
do $$ begin
 if (select count(*) from public.pc360_claim_engineer_access())<>1 then raise exception 'New pending approval could not reactivate after verification'; end if;
end $$;
reset role;
insert into auth.users(id,email,email_confirmed_at,aud,role) values
 ('e6130000-0000-4000-8000-000000000007','pending-engineer-qa@example.invalid',null,'authenticated','authenticated');
set local role authenticated;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000007","role":"authenticated"}';
do $$ begin
 if exists(select 1 from public.pc360_claim_engineer_access()) then raise exception 'New unverified email claimed approval'; end if;
end $$;
reset role;
update auth.users set email_confirmed_at=now() where id='e6130000-0000-4000-8000-000000000007';
set local role authenticated;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000007","role":"authenticated"}';
do $$ begin
 if (select count(*) from public.pc360_claim_engineer_access())<>1 then raise exception 'Verified pending engineer could not claim'; end if;
 if (select count(*) from public.pc360_claim_engineer_access())<>1 then raise exception 'Repeated engineer claim was not idempotent'; end if;
end $$;

-- Assignment identity is server-generated, and only operators can assign.
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000001","role":"authenticated"}';
insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values
 ('e6130000-0000-4000-8000-000000000030','e6130000-0000-4000-8000-000000000002'),
 ('e6130000-0000-4000-8000-000000000032','e6130000-0000-4000-8000-000000000007');
do $$ declare before_id uuid;after_id uuid; begin
 select assignment_id into before_id from public.pc360_business_job_assignments where job_id='e6130000-0000-4000-8000-000000000030';
 update public.pc360_business_job_assignments set engineer_user_id='e6130000-0000-4000-8000-000000000002' where job_id='e6130000-0000-4000-8000-000000000030';
 select assignment_id into after_id from public.pc360_business_job_assignments where job_id='e6130000-0000-4000-8000-000000000030';
 if before_id is null or before_id<>after_id then raise exception 'Same-engineer assignment changed generation'; end if;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000002","role":"authenticated"}';
do $$ declare n int; begin
 if (select count(*) from public.pc360_business_jobs where id::text like 'e6130000-%')<>1 then raise exception 'Engineer job isolation failed'; end if;
 if (select count(*) from public.pc360_business_properties where id::text like 'e6130000-%')<>1 then raise exception 'Engineer property isolation failed'; end if;
 begin
  insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values('e6130000-0000-4000-8000-000000000031',auth.uid());
  raise exception 'Engineer self-assigned a job';
 exception when insufficient_privilege then null; end;
 update public.pc360_business_jobs set status='In progress' where id='e6130000-0000-4000-8000-000000000031';
 get diagnostics n=row_count;
 if n<>0 then raise exception 'Engineer changed an unassigned job'; end if;
 begin
  update public.pc360_business_jobs set status='In progress',appointment_at=now() where id='e6130000-0000-4000-8000-000000000030';
  raise exception 'Engineer rescheduled job';
 exception when check_violation then null; end;
 begin
  update public.pc360_business_jobs set property_id='e6130000-0000-4000-8000-000000000022' where id='e6130000-0000-4000-8000-000000000030';
  raise exception 'Engineer relocated a job';
 exception when insufficient_privilege or check_violation then null; end;
 update public.pc360_business_jobs set status='In progress' where id='e6130000-0000-4000-8000-000000000030';
 get diagnostics n=row_count;
 if n<>1 then raise exception 'Assigned engineer could not start planned job'; end if;
end $$;

-- Exact private photo paths, no unassigned upload and no client overwrite.
insert into storage.objects(bucket_id,name,metadata) values
 ('pc360-commercial-photos','e6130000-0000-4000-8000-000000000030/before.jpg','{"mimetype":"image/jpeg","size":100}');
do $$ declare n int; begin
 begin
  insert into storage.objects(bucket_id,name,metadata) values('pc360-commercial-photos','e6130000-0000-4000-8000-000000000032/after.jpg','{"mimetype":"image/jpeg","size":100}');
  raise exception 'Engineer uploaded other tenant photo';
 exception when insufficient_privilege then null; end;
 begin
  insert into storage.objects(bucket_id,name,metadata) values('pc360-commercial-photos','e6130000-0000-4000-8000-000000000030/../after.jpg','{"mimetype":"image/jpeg","size":100}');
  raise exception 'Engineer uploaded arbitrary photo path';
 exception when insufficient_privilege then null; end;
 update storage.objects set metadata='{"mimetype":"image/jpeg","size":999}' where bucket_id='pc360-commercial-photos' and name='e6130000-0000-4000-8000-000000000030/before.jpg';
 get diagnostics n=row_count;
 if n<>0 then raise exception 'Engineer overwrote immutable photo'; end if;
end $$;

-- Completion remains immutable; evidence may still be appended afterwards.
update public.pc360_business_jobs set status='Completed',completion_outcome='resolved',completion_summary='Fictional QA repair complete'
 where id='e6130000-0000-4000-8000-000000000030';
do $$ begin
 if not exists(select 1 from public.pc360_business_jobs where id='e6130000-0000-4000-8000-000000000030' and completed_at is not null) then raise exception 'Completion timestamp not recorded'; end if;
 begin
  update public.pc360_business_jobs set completion_summary='Rewritten' where id='e6130000-0000-4000-8000-000000000030';
  raise exception 'Completed narrative was mutable';
 exception when check_violation then null; end;
end $$;
insert into storage.objects(bucket_id,name,metadata) values
 ('pc360-commercial-photos','e6130000-0000-4000-8000-000000000030/after.jpg','{"mimetype":"image/jpeg","size":100}');

-- Certificate binding and retry identity are derived from the assigned job.
do $$ declare r record; repeat_r record; begin
 select * into r from public.pc360_engineer_create_certificate(
  'e6130000-0000-8000-8000-000000000040','e6130000-0000-4000-8000-000000000030','boiler_service','QA service record',repeat('a',64),current_date+365,'Recorded on the fictional signed service record');
 if r.org_id<>'e6130000-0000-4000-8000-000000000010'::uuid or r.property_id<>'e6130000-0000-4000-8000-000000000020'::uuid
  or r.storage_path<>'e6130000-0000-4000-8000-000000000010/e6130000-0000-8000-8000-000000000040.pdf' or r.uploaded_at is not null then
  raise exception 'Certificate did not use server-derived job binding';
 end if;
 select * into repeat_r from public.pc360_engineer_create_certificate(
  'e6130000-0000-8000-8000-000000000040','e6130000-0000-4000-8000-000000000030','boiler_service','QA service record',repeat('a',64),current_date+365,'Recorded on the fictional signed service record');
 if r.certificate_id<>repeat_r.certificate_id or r.inspection_id<>repeat_r.inspection_id then raise exception 'Certificate retry created a duplicate'; end if;
 begin
  perform public.pc360_engineer_create_certificate('e6130000-0000-8000-8000-000000000040','e6130000-0000-4000-8000-000000000030','boiler_service','Different title',repeat('a',64),current_date+365,'Recorded on the fictional signed service record');
  raise exception 'Certificate request accepted conflicting details';
 exception when unique_violation then null; end;
 begin
  perform public.pc360_engineer_create_certificate('e6130000-0000-8000-8000-000000000040','e6130000-0000-4000-8000-000000000030','boiler_service','QA service record',repeat('b',64),current_date+365,'Recorded on the fictional signed service record');
  raise exception 'Certificate request accepted conflicting file digest';
 exception when unique_violation then null; end;
 begin
  perform public.pc360_engineer_create_certificate('e6130000-0000-8000-8000-000000000041','e6130000-0000-4000-8000-000000000032','other','Wrong job',repeat('a',64));
  raise exception 'Engineer created certificate for another tenant';
 exception when insufficient_privilege then null; end;
 begin
  perform public.pc360_engineer_create_certificate('e6130000-0000-8000-8000-000000000041','e6130000-0000-4000-8000-000000000030','other','Missing basis',repeat('a',64),current_date+365,null);
  raise exception 'Due date accepted without evidence';
 exception when invalid_parameter_value then null; end;
 begin
  perform public.pc360_engineer_finalize_certificate('e6130000-0000-8000-8000-000000000040');
  raise exception 'Certificate finalized without an uploaded file';
 exception when check_violation then null; end;
 if (select count(*) from public.pc360_engineer_list_certificates('e6130000-0000-4000-8000-000000000030'))<>1 then raise exception 'Pending certificate not recoverable'; end if;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000004","role":"authenticated"}';
do $$ begin
 if exists(select 1 from public.pc360_business_certificates where id='e6130000-0000-8000-8000-000000000040') then raise exception 'Customer saw pending certificate'; end if;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000002","role":"authenticated"}';
do $$ begin
 begin
  insert into storage.objects(bucket_id,name,metadata) values('pc360-business-certificates','e6130000-0000-4000-8000-000000000011/e6130000-0000-8000-8000-000000000040.pdf','{"mimetype":"application/pdf","size":100}');
  raise exception 'Engineer uploaded certificate to different tenant path';
 exception when insufficient_privilege then null; end;
end $$;
insert into storage.objects(bucket_id,name,metadata) values
 ('pc360-business-certificates','e6130000-0000-4000-8000-000000000010/e6130000-0000-8000-8000-000000000040.pdf','{"mimetype":"application/pdf","size":100}');
do $$ declare first_time timestamptz;second_time timestamptz; begin
 select uploaded_at into first_time from public.pc360_engineer_finalize_certificate('e6130000-0000-8000-8000-000000000040');
 select uploaded_at into second_time from public.pc360_engineer_finalize_certificate('e6130000-0000-8000-8000-000000000040');
 if first_time is null or first_time<>second_time then raise exception 'Certificate finalize was not idempotent'; end if;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000004","role":"authenticated"}';
do $$ begin
 if not exists(select 1 from public.pc360_business_certificates where id='e6130000-0000-8000-8000-000000000040' and uploaded_at is not null) then raise exception 'Customer cannot see completed certificate'; end if;
 if not exists(select 1 from storage.objects where bucket_id='pc360-business-certificates' and name='e6130000-0000-4000-8000-000000000010/e6130000-0000-8000-8000-000000000040.pdf') then raise exception 'Customer cannot read certificate PDF'; end if;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000005","role":"authenticated"}';
do $$ begin
 if exists(select 1 from public.pc360_business_certificates where id='e6130000-0000-8000-8000-000000000040')
  or exists(select 1 from storage.objects where name like '%e6130000-0000-8000-8000-000000000040.pdf') then raise exception 'Different tenant saw engineer certificate'; end if;
end $$;

-- Revocation is checked without refreshing the engineer's JWT.
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000001","role":"authenticated"}';
select * from public.pc360_operator_set_engineer('engineer-qa@example.invalid','Fictional engineer',false);
do $$ begin
 begin
  insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values('e6130000-0000-4000-8000-000000000031','e6130000-0000-4000-8000-000000000002');
  raise exception 'Operator assigned an inactive engineer';
 exception when check_violation then null; end;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000002","role":"authenticated"}';
do $$ begin
 if exists(select 1 from public.pc360_claim_engineer_access()) then raise exception 'Revoked engineer reclaimed access'; end if;
 if exists(select 1 from public.pc360_business_jobs where id='e6130000-0000-4000-8000-000000000030')
  or exists(select 1 from public.pc360_business_properties where id='e6130000-0000-4000-8000-000000000020')
  or exists(select 1 from storage.objects where name like 'e6130000-0000-4000-8000-000000000030/%')
  or exists(select 1 from public.pc360_business_certificates where id='e6130000-0000-8000-8000-000000000040') then raise exception 'Revocation did not immediately remove access'; end if;
 begin
  perform public.pc360_engineer_list_certificates('e6130000-0000-4000-8000-000000000030');
  raise exception 'Revoked engineer retained certificate RPC access';
 exception when insufficient_privilege then null; end;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000001","role":"authenticated"}';
select * from public.pc360_operator_set_engineer('engineer-qa@example.invalid','Fictional engineer',true);
do $$ declare before_id uuid;after_id uuid; begin
 select assignment_id into before_id from public.pc360_business_job_assignments where job_id='e6130000-0000-4000-8000-000000000030';
 update public.pc360_business_job_assignments set engineer_user_id='e6130000-0000-4000-8000-000000000007' where job_id='e6130000-0000-4000-8000-000000000030';
 select assignment_id into after_id from public.pc360_business_job_assignments where job_id='e6130000-0000-4000-8000-000000000030';
 if before_id=after_id then raise exception 'Reassignment did not rotate event generation'; end if;
 perform public.pc360_operator_set_engineer('operator-engineer-qa@example.invalid','Dual-role operator QA',false);
 if not exists(select 1 from public.pc360_business_operators where user_id=auth.uid())
  or (select count(*) from public.pc360_business_jobs where id::text like 'e6130000-%')<>3 then raise exception 'Revoking engineer role removed administrator access'; end if;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000002","role":"authenticated"}';
do $$ begin
 if exists(select 1 from public.pc360_business_jobs where id='e6130000-0000-4000-8000-000000000030') then raise exception 'Previous assignee retained reassigned job'; end if;
 if exists(select 1 from storage.objects where name like 'e6130000-0000-4000-8000-000000000030/%') then raise exception 'Previous assignee retained photo access'; end if;
end $$;
set local "request.jwt.claims"='{"sub":"e6130000-0000-4000-8000-000000000007","role":"authenticated"}';
do $$ begin
 if not exists(select 1 from public.pc360_engineer_list_certificates('e6130000-0000-4000-8000-000000000030') where uploaded_at is not null) then raise exception 'Current assignee cannot see prior completed evidence'; end if;
end $$;
reset role;
do $$ begin
 if has_table_privilege('authenticated','pc360_engineering.approvals','SELECT')
  or has_table_privilege('authenticated','pc360_engineering.approvals','INSERT')
  or has_function_privilege('anon','public.pc360_operator_set_engineer(text,text,boolean)','EXECUTE')
  or has_function_privilege('anon','pc360_engineering.operator_set_engineer(text,text,boolean)','EXECUTE') then raise exception 'Engineer provisioning privilege leak'; end if;
 if (select count(*) from public.pc360_business_certificates where id='e6130000-0000-8000-8000-000000000040')<>1 then raise exception 'Duplicate certificate persisted'; end if;
end $$;
rollback;
select 'PASS: verified approval, claim, scope, immutable completion, after-completion private evidence, idempotency, revocation, reassignment, dual-role admin; rollback' as result,
 (select count(*) from auth.users where id::text like 'e6130000-%') as fixture_users_remaining,
 (select count(*) from storage.objects where name like 'e6130000-%') as fixture_storage_metadata_remaining;
