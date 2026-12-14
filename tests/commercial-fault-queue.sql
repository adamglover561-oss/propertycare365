-- Rollback-only regression: isolate the installed SQL in a temporary mock queue.
-- No production jobs, accounts, emails or configuration rows are read or changed.
begin;
create temp table test_outbox (like pc360_notify.outbox including defaults including constraints);
create temp table test_config(enabled boolean, token_hash bytea, site_url text);
create temp table test_bootstrap(singleton boolean, claimed_user uuid);
create temp table test_accounts(id uuid,email text,email_confirmed_at timestamptz);
create temp table test_operators(user_id uuid);
create temp table test_invites(id uuid,invite_group uuid,org_id uuid,revoked_at timestamptz,accepted_by uuid,expires_at timestamptz,email text);
create temp table test_jobs(id uuid,org_id uuid,status text);
insert into test_config values(true,sha256(convert_to(repeat('a',72),'UTF8')),'https://example.invalid');
insert into test_bootstrap values(true,gen_random_uuid());
insert into test_accounts select claimed_user,'operator@example.invalid',now() from test_bootstrap;
insert into test_operators select id from test_accounts;
do $copy$
declare s text;
begin
 for s in select pg_get_functiondef(oid) from pg_proc where pronamespace='public'::regnamespace
   and proname in ('pc360_prod_notify_claim','pc360_prod_notify_finish','pc360_prod_notify_settle') loop
  s:=replace(s,'public.pc360_prod_notify_','pg_temp.pc360_prod_notify_');
  s:=replace(s,'pc360_notify.outbox','pg_temp.test_outbox');
  s:=replace(s,'pc360_notify.settings','pg_temp.test_config');
  s:=replace(s,'pc360_self_service.invites','pg_temp.test_invites');
  s:=replace(s,'public.pc360_business_operators','pg_temp.test_operators');
  s:=replace(s,'public.pc360_business_jobs','pg_temp.test_jobs');
  s:=replace(s,'auth.users','pg_temp.test_accounts');
  s:=replace(s,'pc360_prod_admin.bootstrap','pg_temp.test_bootstrap');
  s:=replace(s,'pc360-prod-notification-worker','test-invitation-queue');
  execute s;
 end loop;
end $copy$;
-- No calls to the provider. Use a dummy sender, tokens, jobs and lease IDs.
do $qa$
declare
 tok text:=repeat('a',72); a uuid:=gen_random_uuid(); event uuid:=gen_random_uuid();
 second_event uuid:=gen_random_uuid(); closed_event uuid; msg record;
 row_id uuid; first_lease uuid; closed_status text;
begin
 insert into test_jobs values(event,a,'New');
 insert into test_outbox(org_id,kind,event_id) values(a,'fault',event);
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 row_id:=msg.id;first_lease:=msg.lease;
 if row_id is null or msg.recipient is distinct from 'operator@example.invalid'
   then raise exception 'expected verified operator';end if;
 if pg_temp.pc360_prod_notify_settle(tok,row_id,gen_random_uuid(),'deferred',null,null,null,'rate',135)
   then raise exception 'stale lease allowed';end if;
 if not pg_temp.pc360_prod_notify_settle(tok,row_id,first_lease,'deferred',null,null,null,'rate',135)
   then raise exception 'throttle did not defer';end if;
 if not exists(select 1 from test_outbox where id=row_id and state='queued'
    and lease is null and leased_at is null and fault_retry_after=now()+interval '135 seconds'
    and invite_retry_after is null and fault_throttles=1) then raise exception 'retry timing'; end if;
 if exists(select 1 from pg_temp.pc360_prod_notify_claim(tok)) then raise exception 'early retry';end if;
 insert into test_jobs values(second_event,a,'New');
 insert into test_outbox(org_id,kind,event_id) values(a,'fault',second_event);
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 if msg.event_id is distinct from second_event then raise exception 'other fault delayed';end if;
 perform pg_temp.pc360_prod_notify_settle(tok,msg.id,msg.lease,'provider_unknown',null,null,null,null,null);
 update test_outbox set fault_retry_after=now()-interval '1 second',created_at=now()-interval '25 hours' where id=row_id;
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 if msg.id is distinct from row_id or msg.lease=first_lease then raise exception 'old open fault not retried with the same reference and fresh lease';end if;
 if pg_temp.pc360_prod_notify_settle(tok,row_id,first_lease,'provider_accepted',null,null,null,null,null)
   then raise exception 'old response overwrote new lease';end if;
 perform pg_temp.pc360_prod_notify_settle(tok,row_id,msg.lease,'deferred',null,null,null,'rate',null);
 if not exists(select 1 from test_outbox where id=row_id and fault_retry_after=now()+interval '2 minutes')
    then raise exception 'repeated throttle backoff';end if;
 update test_outbox set fault_retry_after=now() where id=row_id;
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 perform pg_temp.pc360_prod_notify_settle(tok,row_id,msg.lease,'deferred',null,null,null,'daily',null);
 if not exists(select 1 from test_outbox where id=row_id and fault_retry_after=
     (date_trunc('day',now() at time zone 'UTC')+interval '1 day') at time zone 'UTC')
     then raise exception 'daily pause';end if;
 update test_outbox set fault_retry_after=now() where id=row_id;
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 perform pg_temp.pc360_prod_notify_settle(tok,row_id,msg.lease,'deferred',null,null,null,'monthly',null);
 if not exists(select 1 from test_outbox where id=row_id and fault_retry_after=now()+interval '6 hours')
    then raise exception 'monthly pause';end if;
 update test_outbox set fault_retry_after=now() where id=row_id;
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 if msg.id is distinct from row_id or msg.event_id is distinct from event then raise exception 'changed id';end if;
 perform pg_temp.pc360_prod_notify_settle(tok,row_id,msg.lease,'provider_accepted','qa-only',1,1,null,null);
 if exists(select 1 from pg_temp.pc360_prod_notify_claim(tok)) then raise exception 'replayed accepted or unknown';end if;
 foreach closed_status in array array['Completed','Cancelled'] loop
   closed_event:=gen_random_uuid();
   insert into test_jobs values(closed_event,a,'New');
   insert into test_outbox(org_id,kind,event_id) values(a,'fault',closed_event);
   select * into msg from pg_temp.pc360_prod_notify_claim(tok);
   perform pg_temp.pc360_prod_notify_settle(tok,msg.id,msg.lease,'deferred',null,null,null,'rate',120);
   update test_jobs set status=closed_status where id=closed_event;
   update test_outbox set fault_retry_after=now() where event_id=closed_event;
   if exists(select 1 from pg_temp.pc360_prod_notify_claim(tok)) then raise exception 'delivered closed job';end if;
   if not exists(select 1 from test_outbox where event_id=closed_event and state='cancelled')
      then raise exception 'not suppressed';end if;
 end loop;
end $qa$;
select 'PASS' as result,count(*) filter(where state='provider_accepted') as accepted,
 count(*) filter(where state='provider_unknown') as uncertain,
 count(*) filter(where state='cancelled') as closed_suppressed from test_outbox;
rollback;
