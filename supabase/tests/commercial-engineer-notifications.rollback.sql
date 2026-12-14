-- Isolated Commercial staging only, after both engineer migrations.
-- All data, settings and fake receipts are rolled back. No provider or auth email call is made.
begin;
do $$ begin
 if to_regclass('pc360_notify.routes') is null or not exists(select 1 from pc360_notify.settings
  where site_url='https://propertycare360-business-testing.onrender.com') then
  raise exception 'Run this rollback test only on Commercial staging';
 end if;
 if has_function_privilege('authenticated','public.pc360_notify_claim(text)','EXECUTE')
  or has_function_privilege('anon','public.pc360_notify_revalidate(text,uuid,uuid,text)','EXECUTE')
  or has_function_privilege('authenticated','pc360_notify.delivery_target(text,uuid,uuid)','EXECUTE')
  or has_table_privilege('authenticated','pc360_notify.outbox','SELECT')
  or has_function_privilege('anon','public.pc360_operator_assignment_delivery(uuid[])','EXECUTE') then
  raise exception 'Notification private permissions regressed';
 end if;
 if not has_function_privilege('service_role','public.pc360_notify_revalidate(text,uuid,uuid,text)','EXECUTE') then
  raise exception 'Worker cannot revalidate';
 end if;
end $$;

-- Keep other staging fixtures out of this transaction's claim selection and daily cap.
-- Concurrent workers cannot see any uncommitted test row or token change.
update pc360_notify.outbox set state='cancelled' where state in ('queued','processing');
update pc360_notify.outbox set leased_at=null where leased_at>now()-interval '24 hours';
update pc360_notify.settings set enabled=true,token_hash=sha256(convert_to(repeat('a',72),'UTF8'));

insert into auth.users(id,email,email_confirmed_at) values
 ('60a51e02-0000-4000-8000-000000000001','notify-owner@example.test',now()),
 ('60a51e02-0000-4000-8000-000000000002','notify-admin@example.test',now()),
 ('60a51e02-0000-4000-8000-000000000003','notify-other@example.test',now());
insert into public.pc360_business_operators(user_id) values ('60a51e02-0000-4000-8000-000000000002');
insert into public.pc360_business_engineers(user_id,display_name,active) values
 ('60a51e02-0000-4000-8000-000000000002','Fictional notification admin',true),
 ('60a51e02-0000-4000-8000-000000000003','Fictional other engineer',true);
insert into public.pc360_business_orgs(id,name) values ('60a51e02-0000-4000-8000-000000000010','Fictional notification rollback park');
insert into public.pc360_business_members(org_id,user_id,role) values
 ('60a51e02-0000-4000-8000-000000000010','60a51e02-0000-4000-8000-000000000001','manager');
insert into public.pc360_business_properties(id,org_id,name,property_type,fuel) values
 ('60a51e02-0000-4000-8000-000000000020','60a51e02-0000-4000-8000-000000000010','Fictional test caravan','caravan','lpg');
insert into pc360_notify.routes(org_id,admin_user,test_only,enabled) values
 ('60a51e02-0000-4000-8000-000000000010','60a51e02-0000-4000-8000-000000000002',true,true);
set local "request.jwt.claims"='{"sub":"60a51e02-0000-4000-8000-000000000001","role":"authenticated"}';
insert into public.pc360_business_jobs(id,org_id,property_id,requested_by,issue,status) values
 ('60a51e02-0000-4000-8000-000000000030','60a51e02-0000-4000-8000-000000000010','60a51e02-0000-4000-8000-000000000020','60a51e02-0000-4000-8000-000000000001','Fictional notification test only','Planned');
set local "request.jwt.claims"='{"sub":"60a51e02-0000-4000-8000-000000000002","role":"authenticated"}';

do $$ declare r record; begin
 select * into r from pc360_notify.delivery_target('fault','60a51e02-0000-4000-8000-000000000030','60a51e02-0000-4000-8000-000000000010');
 if not found or r.recipient<>'notify-admin@example.test' or not r.test_only then raise exception 'Owner fault route changed';end if;
 update pc360_notify.outbox set state='cancelled' where kind='fault' and event_id='60a51e02-0000-4000-8000-000000000030';
end $$;
insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values
 ('60a51e02-0000-4000-8000-000000000030','60a51e02-0000-4000-8000-000000000002');
do $$ declare v_generation uuid; begin
 select assignment_id into v_generation from public.pc360_business_job_assignments where job_id='60a51e02-0000-4000-8000-000000000030';
 update public.pc360_business_job_assignments set engineer_user_id='60a51e02-0000-4000-8000-000000000002' where job_id='60a51e02-0000-4000-8000-000000000030';
 if (select assignment_id from public.pc360_business_job_assignments where job_id='60a51e02-0000-4000-8000-000000000030')<>v_generation
  or (select count(*) from pc360_notify.outbox where org_id='60a51e02-0000-4000-8000-000000000010' and kind='assignment')<>1 then
  raise exception 'Same-engineer save queued duplicate notification';
 end if;
end $$;

-- Exercise the public worker RPC under its real service_role permission boundary.
set local role service_role;
do $$ declare r record; begin
 select * into r from public.pc360_notify_claim(repeat('a',72));
 if not found or r.kind<>'assignment' or r.recipient<>'notify-admin@example.test' or not r.test_only then
  raise exception 'Verified test engineer was not claimed';
 end if;
 if public.pc360_notify_revalidate(repeat('b',72),r.id,r.lease,r.recipient)
  or public.pc360_notify_revalidate(repeat('a',72),r.id,gen_random_uuid(),r.recipient) then
  raise exception 'Wrong worker token or stale lease was accepted';
 end if;
end $$;
reset role;

do $$
declare r record; v_old uuid; v_current uuid; v_job uuid:='60a51e02-0000-4000-8000-000000000030';
 v_admin uuid:='60a51e02-0000-4000-8000-000000000002'; v_other uuid:='60a51e02-0000-4000-8000-000000000003';
 v_token text:=repeat('a',72); v_email text:='notify-admin@example.test';
begin
 select q.* into r from pc360_notify.outbox q join public.pc360_business_job_assignments a on q.event_id=a.assignment_id
  where a.job_id=v_job and q.kind='assignment';
 update public.pc360_business_engineers set active=false where user_id=v_admin;
 if public.pc360_notify_revalidate(v_token,r.id,r.lease,v_email) then raise exception 'Revoked engineer still allowed';end if;
 if (select state from pc360_notify.outbox where id=r.id)<>'cancelled' then raise exception 'Unsent revoked assignment not cancelled';end if;
 update public.pc360_business_engineers set active=true where user_id=v_admin;

 -- A different recipient can never be substituted into a claimed assignment.
 delete from public.pc360_business_job_assignments where job_id=v_job;
 insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values(v_job,v_admin);
 select * into r from public.pc360_notify_claim(v_token);
 if public.pc360_notify_revalidate(v_token,r.id,r.lease,'substitute@example.test') then raise exception 'Recipient substitution accepted';end if;

 -- Email verification and Auth bans are checked at delivery time, not only at assignment time.
 delete from public.pc360_business_job_assignments where job_id=v_job;
 insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values(v_job,v_admin);
 select * into r from public.pc360_notify_claim(v_token);
 update auth.users set email_confirmed_at=null where id=v_admin;
 if public.pc360_notify_revalidate(v_token,r.id,r.lease,v_email) then raise exception 'Unverified account still allowed';end if;
 update auth.users set email_confirmed_at=now() where id=v_admin;
 delete from public.pc360_business_job_assignments where job_id=v_job;
 insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values(v_job,v_admin);
 select * into r from public.pc360_notify_claim(v_token);
 update auth.users set banned_until=now()+interval '1 hour' where id=v_admin;
 if public.pc360_notify_revalidate(v_token,r.id,r.lease,v_email) then raise exception 'Banned account still allowed';end if;
 update auth.users set banned_until=null where id=v_admin;

 -- Reassignment before provider delivery cancels the old generation.
 delete from public.pc360_business_job_assignments where job_id=v_job;
 insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values(v_job,v_admin);
 select * into r from public.pc360_notify_claim(v_token); v_old=r.event_id;
 update public.pc360_business_job_assignments set engineer_user_id=v_other where job_id=v_job;
 select assignment_id into v_current from public.pc360_business_job_assignments where job_id=v_job;
 if v_current=v_old or (select state from pc360_notify.outbox where id=r.id)<>'cancelled'
  or public.pc360_notify_revalidate(v_token,r.id,r.lease,v_email) then raise exception 'Old assignment still deliverable';end if;
 if exists(select 1 from pc360_notify.delivery_target('assignment',v_current,'60a51e02-0000-4000-8000-000000000010'))
  or exists(select 1 from public.pc360_notify_claim(v_token)) then raise exception 'Staging can deliver to non-admin engineer';end if;

 -- A provider request may already be in flight when the assignment changes.
 update public.pc360_business_job_assignments set engineer_user_id=v_admin where job_id=v_job;
 select * into r from public.pc360_notify_claim(v_token);
 if not public.pc360_notify_revalidate(v_token,r.id,r.lease,v_email) then raise exception 'Valid current assignment rejected';end if;
 update public.pc360_business_job_assignments set engineer_user_id=v_other where job_id=v_job;
 if (select state from pc360_notify.outbox where id=r.id)<>'provider_unknown'
  or public.pc360_notify_revalidate(v_token,r.id,r.lease,v_email) then raise exception 'In-flight revocation lost uncertainty or permits retry';end if;
 if not public.pc360_notify_finish(v_token,r.id,r.lease,'provider_accepted','40000000-0000-4000-8000-000000000004') then
  raise exception 'Late acceptance not recorded';
 end if;
 if public.pc360_notify_finish(v_token,r.id,r.lease,'provider_accepted','40000000-0000-4000-8000-000000000004') then
  raise exception 'Duplicate late acceptance recorded';
 end if;

 -- Stale leases and old queue rows are never automatically sent again.
 update public.pc360_business_job_assignments set engineer_user_id=v_admin where job_id=v_job;
 select * into r from public.pc360_notify_claim(v_token);
 update pc360_notify.outbox set leased_at=now()-interval '4 minutes' where id=r.id;
 if exists(select 1 from public.pc360_notify_claim(v_token)) then raise exception 'Stale lease replayed';end if;
 if (select state from pc360_notify.outbox where id=r.id)<>'provider_unknown' then raise exception 'Stale lease uncertainty lost';end if;
 update public.pc360_business_job_assignments set engineer_user_id=v_other where job_id=v_job;
 update public.pc360_business_job_assignments set engineer_user_id=v_admin where job_id=v_job;
 select assignment_id into v_current from public.pc360_business_job_assignments where job_id=v_job;
 update pc360_notify.outbox set created_at=now()-interval '25 hours' where kind='assignment' and event_id=v_current;
 if not exists(select 1 from pc360_notify.outbox where kind='assignment' and event_id=v_current
  and state='queued' and created_at=now()-interval '25 hours') then raise exception 'Expired event fixture is not queued at the required age';end if;
 -- Keep the mutating claim and its resulting state assertion in separate SQL statements.
 if exists(select 1 from public.pc360_notify_claim(v_token)) then raise exception 'Expired event replayed';end if;
 if (select state from pc360_notify.outbox where kind='assignment' and event_id=v_current) is distinct from 'cancelled' then
  raise exception 'Expired event not cancelled';
 end if;
 update public.pc360_business_job_assignments set engineer_user_id=v_other where job_id=v_job;
 update public.pc360_business_job_assignments set engineer_user_id=v_admin where job_id=v_job;
end $$;

set local role authenticated;
do $$ declare r record; begin
 select * into r from public.pc360_operator_assignment_delivery(array['60a51e02-0000-4000-8000-000000000030'::uuid]);
 if not found or r.state<>'queued' or r.assignment_id<>(select assignment_id from public.pc360_business_job_assignments where job_id=r.job_id) then
  raise exception 'Operator status is not tied to current assignment generation';
 end if;
 begin
  perform * from public.pc360_operator_assignment_delivery(array_fill('60a51e02-0000-4000-8000-000000000030'::uuid,array[201]));
  raise exception 'Unbounded notification status request accepted';
 exception when invalid_parameter_value then null;end;
end $$;
set local "request.jwt.claims"='{"sub":"60a51e02-0000-4000-8000-000000000001","role":"authenticated"}';
do $$ begin
 begin
  perform * from public.pc360_operator_assignment_delivery(array['60a51e02-0000-4000-8000-000000000030'::uuid]);
  raise exception 'Customer can read operator notification status';
 exception when insufficient_privilege then null;end;
end $$;
reset role;
rollback;
select 'PASS: assignment dedup, verified recipient, access/reassignment/banned checks, staging recipient restriction, stale lease/expiry, in-flight acknowledgement, operator status scope; rollback complete' as result,
 (select count(*) from auth.users where id in ('60a51e02-0000-4000-8000-000000000001','60a51e02-0000-4000-8000-000000000002','60a51e02-0000-4000-8000-000000000003')) as fixture_users_remaining;
