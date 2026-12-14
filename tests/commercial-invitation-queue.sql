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
do $qa$
declare
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); event uuid; msg record;
 tok text:=repeat('a',72); original uuid; start_today timestamptz:=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC';
begin
 for n in 1..60 loop
  event:=gen_random_uuid();
  insert into test_invites values(event,event,a,null,null,now()+interval '4 days','qa'||n||'@example.invalid');
  insert into test_outbox(org_id,kind,event_id,created_at) values(a,'invitation',event,now()-interval '2 days'+n*interval '1 second');
 end loop;
 if exists(select 1 from pg_temp.pc360_prod_notify_claim('invalid')) then raise exception 'invalid worker';end if;
 for n in 1..50 loop
  select * into msg from pg_temp.pc360_prod_notify_claim(tok);
  if msg.recipient is distinct from 'qa'||n||'@example.invalid' then raise exception 'batch stalled at %',n;end if;
  if not pg_temp.pc360_prod_notify_settle(tok,msg.id,msg.lease,'provider_accepted',null,n,n,null,null) then raise exception 'finish failed';end if;
 end loop;
 if (select count(*) from test_outbox where state='provider_accepted')<>50 then raise exception 'expected 50 accepts';end if;
 event:=gen_random_uuid();
 insert into test_invites values(event,event,b,null,null,now()+interval '3 days','other@example.invalid');
 insert into test_outbox(org_id,kind,event_id) values(b,'invitation',event);
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 if msg.recipient is distinct from 'other@example.invalid' then raise exception 'fair ordering'; end if;
 perform pg_temp.pc360_prod_notify_settle(tok,msg.id,msg.lease,'provider_accepted',null,80,100,null,null);
 if exists(select 1 from pg_temp.pc360_prod_notify_claim(tok)) then raise exception 'missed provider headroom';end if;
 event:=gen_random_uuid();
 insert into test_jobs values(event,a,'New');
 insert into test_outbox(org_id,kind,event_id) values(a,'fault',event),(a,'registration',gen_random_uuid());
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 if msg.kind is distinct from 'fault' then raise exception 'fault alert blocked';end if;
 perform pg_temp.pc360_prod_notify_settle(tok,msg.id,msg.lease,'provider_accepted',null,81,101,null,null);
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 if msg.kind is distinct from 'registration' then raise exception 'registration blocked';end if;
 perform pg_temp.pc360_prod_notify_settle(tok,msg.id,msg.lease,'provider_accepted',null,82,102,null,null);
 update test_outbox set email_day_used=null where leased_at is not null;
 insert into test_outbox(org_id,kind,event_id,state,leased_at)
 select b,'invitation',gen_random_uuid(),'provider_accepted',now() from generate_series(1,27);
 if exists(select 1 from pg_temp.pc360_prod_notify_claim(tok)) then raise exception 'local headroom';end if;
 update test_outbox set leased_at=start_today-interval '1 second' where leased_at is not null;
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 if msg.recipient is distinct from 'qa51@example.invalid' then raise exception 'UTC rollover';end if;
 original:=msg.id;
 if pg_temp.pc360_prod_notify_settle(tok,msg.id,gen_random_uuid(),'deferred',null,null,null,'daily',null) then raise exception 'wrong lease';end if;
 if not pg_temp.pc360_prod_notify_settle(tok,msg.id,msg.lease,'deferred',null,null,null,'daily',null) then raise exception '429 response';end if;
 if exists(select 1 from pg_temp.pc360_prod_notify_claim(tok)) then raise exception 'daily pause';end if;
 if not exists(select 1 from test_outbox where id=original and state='queued' and lease is null and invite_retry_after=start_today+interval '24 hours') then raise exception 'lost pending invite';end if;
 update test_outbox set invite_retry_after=now()-interval '1 second' where id=original;
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 if msg.id is distinct from original then raise exception 'retry changed idempotency key';end if;
 perform pg_temp.pc360_prod_notify_settle(tok,msg.id,msg.lease,'deferred',null,null,null,'rate',170);
 if not exists(select 1 from test_outbox where id=original and invite_retry_after=now()+interval '170 seconds') then raise exception 'retry-after';end if;
 update test_outbox set invite_retry_after=null where id=original;
 update test_invites set revoked_at=now() where email='qa51@example.invalid';
 update test_invites set accepted_by=gen_random_uuid() where email='qa52@example.invalid';
 update test_invites set expires_at=now()-interval '1 second' where email='qa53@example.invalid';
 select * into msg from pg_temp.pc360_prod_notify_claim(tok);
 if msg.recipient is distinct from 'qa54@example.invalid' or (select count(*) from test_outbox where state='cancelled')<>3 then raise exception 'invalid invitation queued';end if;
 perform pg_temp.pc360_prod_notify_settle(tok,msg.id,msg.lease,'provider_accepted',null,10,2980,null,null);
 if exists(select 1 from pg_temp.pc360_prod_notify_claim(tok)) then raise exception 'monthly safety margin'; end if;
end $qa$;
select 'PASS' as result,count(*) filter(where kind='invitation' and state='provider_accepted') as invite_acceptances,count(*) filter(where kind='fault' and state='provider_accepted') as priority_alerts from test_outbox;
rollback;
