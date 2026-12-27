-- Run on Commercial staging only. The test creates fresh synthetic orgs with no notification routes.
begin;
set local statement_timeout='45s';
-- INSTALL
create temporary table size_check(n int,site_size int,register_ms int,save_ms int,directory_ms int,report_ms int,verified text) on commit drop;
do $test$
declare
 n int;
 who uuid:=gen_random_uuid(); other_user uuid:=gen_random_uuid(); other_org uuid:=gen_random_uuid();
 o uuid; a uuid; tok uuid; uid uuid; last_property uuid; ticket uuid; request_id uuid; q jsonb; view_state jsonb; data jsonb; vals jsonb;
 actual int; start_time timestamptz; ms1 int;ms2 int;ms3 int;ms4 int; ref text; payload jsonb; site2 uuid;
begin
 if to_regprocedure('pc360_guest.queue_software_test()') is null then raise exception 'Staging only';end if;
 if has_function_privilege('anon','public.pc360_large_software_register(uuid,text,jsonb)','execute')
    or has_function_privilege('authenticated','pc360_portfolios.provision(uuid,int,text,timestamptz,timestamptz,timestamptz)','execute')
    or has_table_privilege('authenticated','pc360_portfolios.agreements','insert')
    or has_table_privilege('anon','pc360_portfolios.allocations','select') then raise exception 'Privilege regression';end if;
 insert into auth.users(id,email,email_confirmed_at) values(who,'manager-'||who||'@example.invalid',now()),(other_user,'other-'||other_user||'@example.invalid',now());
 insert into public.pc360_business_orgs(id,name) values(other_org,'Other synthetic business');
 insert into public.pc360_business_members(org_id,user_id,role) values(other_org,other_user,'manager');
 perform set_config('request.jwt.claim.sub',other_user::text,true);
 begin perform pc360_portfolios.provision(other_org,1500,'test-only',now(),now(),now()+interval '1 day'); raise exception 'Cornwall enrolled';exception when raise_exception then if sqlerrm not like 'A new UK%' then raise; end if;end;
 if (public.pc360_software_status(other_org)->>'software_only')::bool then raise exception 'Cornwall changed';end if;

 foreach n in array array[1000,1001,1500,2000] loop
  o:=gen_random_uuid();request_id:=gen_random_uuid();
  insert into public.pc360_business_orgs(id,name) values(o,'Synthetic '||n);
  insert into public.pc360_business_members(org_id,user_id,role) values(o,who,'manager');
  insert into pc360_launch.software_orgs(org_id,selected_by) values(o,who);
  perform set_config('request.jwt.claim.sub',who::text,true);
  select jsonb_agg(jsonb_build_object('name','Lodge '||i,'postcode','') order by i) into vals from generate_series(1,n) i;
  begin perform public.pc360_software_register_units(o,'caravan',vals);raise exception 'Ordinary checkout exceeded 100';exception when invalid_parameter_value then null;end;
  begin perform public.pc360_large_software_register(o,'caravan',vals);raise exception 'No agreement';exception when insufficient_privilege then null;end;
  begin perform pc360_portfolios.provision(o,2001,'TEST-'||o,now(),now(),now()+interval '1 day');raise exception 'Exceeded limit';exception when check_violation then null;end;
  perform pc360_portfolios.provision(o,n,'TEST-'||o,now(),now(),now()+interval '1 day');
  begin perform public.pc360_large_software_register(o,'caravan',vals-0);raise exception 'Partial import';exception when invalid_parameter_value then null;end;
  begin perform public.pc360_large_software_register(o,'caravan',jsonb_set(vals,'{0,name}','" lodge   2 "'));raise exception 'Duplicate';exception when invalid_parameter_value then null;end;
  if exists(select from public.pc360_business_properties where org_id=o) then raise exception 'Partial writes';end if;
  perform set_config('request.jwt.claim.sub',other_user::text,true);
  begin perform public.pc360_large_software_register(o,'caravan',vals);raise exception 'Unauthorised import';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',who::text,true);
  start_time:=clock_timestamp();
  if public.pc360_large_software_register(o,'caravan',vals)<>n then raise exception 'First import';end if;
  ms1:=round(1000*extract(epoch from clock_timestamp()-start_time));
  if public.pc360_large_software_register(o,'caravan',vals)<>n or (select count(*) from public.pc360_business_properties where org_id=o)<>n then raise exception 'Retry';end if;
  begin perform public.pc360_large_software_register(o,'caravan',jsonb_set(vals,'{0,name}','"Replacement"'));raise exception 'Unexpected overwrite';exception when unique_violation then null;end;
  view_state:=public.pc360_software_status(o);
  if not (view_state->>'agreement_active')::bool or jsonb_array_length(view_state->'covered_properties')<>n then raise exception 'Short status';end if;
  select id into strict last_property from public.pc360_business_properties where org_id=o and name='Lodge '||n;
  select jsonb_agg(jsonb_build_object('property',p.id,'name',p.name) order by p.name) into data from public.pc360_business_properties p where org_id=o;
  payload:=jsonb_build_object('name','Test Park','units',data,'notifyMe',true);
  start_time:=clock_timestamp();
  a:=(public.pc360_guest_manager(o,'save',payload)#>>'{}')::uuid;
  ms2:=round(1000*extract(epoch from clock_timestamp()-start_time));
  select token into strict tok from pc360_guest.sites where org=o and id=a;
  start_time:=clock_timestamp();
  q:=public.pc360_guest_directory(tok);
  ms3:=round(1000*extract(epoch from clock_timestamp()-start_time));
  actual:=jsonb_array_length(q->'units');
  if actual is distinct from n or q::text like '%'||last_property::text||'%' then raise exception 'Missing or private fields';end if;
  select (r->>'id')::uuid into strict uid from jsonb_array_elements(q->'units') r where r->>'name'='Lodge '||n;
  if public.pc360_guest_check_access(tok,gen_random_uuid(),repeat('a',64)) then raise exception 'Unknown unit';end if;
  if not public.pc360_guest_check_access(tok,uid,repeat('a',64)) then raise exception 'Blocked';end if;
  start_time:=clock_timestamp();
  ref:=public.pc360_guest_submit(tok,uid,request_id,'Synthetic drip','routine',null)->>'ref';
  ms4:=round(1000*extract(epoch from clock_timestamp()-start_time));
  if ref is null or ref is distinct from (public.pc360_guest_submit(tok,uid,request_id,'Synthetic drip','routine',null)->>'ref') then raise exception 'Retry';end if;
  if (select count(*) from pc360_guest.reports where org=o and property=last_property and alert_user=who)<>1 then raise exception 'Wrong destination';end if;
  q:=public.pc360_guest_manager(o,'inbox','{"open":true}');
  if jsonb_array_length(q)<>1 or q->0->>'ref'<>ref or q->0->>'unit'<>'Lodge '||n then raise exception 'Inbox';end if;
  ticket:=(q->0->>'id')::uuid;
  perform set_config('request.jwt.claim.sub',other_user::text,true);
  begin perform public.pc360_guest_manager(o,'inbox','{}');raise exception 'Other manager';exception when insufficient_privilege then null;end;
  begin perform public.pc360_software_status(o);raise exception 'Other status';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',who::text,true);
  begin perform public.pc360_guest_manager(o,'forwarded',jsonb_build_object('id',ticket,'previous','new'));raise exception 'Cornwall dispatch';exception when insufficient_privilege then null;end;
  perform public.pc360_guest_manager(o,'internal',jsonb_build_object('id',ticket,'previous','new'));
  perform public.pc360_guest_manager(o,'resolved',jsonb_build_object('id',ticket,'previous','internal'));
  if public.pc360_guest_manager(o,'inbox','{"open":false}')->0->>'state' is distinct from 'resolved'
     or exists(select from public.pc360_business_jobs where org_id=o)
     or exists(select from public.pc360_business_checkout_attempts where org_id=o) then raise exception 'Workflow';end if;
  site2:=(public.pc360_guest_manager(o,'save',jsonb_build_object('name','Second site','units',jsonb_build_array(data->0),'notifyMe',true))#>>'{}')::uuid;
  if public.pc360_guest_check_access((select token from pc360_guest.sites where id=site2),uid,repeat('a',64)) then raise exception 'Cross-site mixup';end if;
  update pc360_portfolios.agreements set revoked_at=now() where org_id=o;
  if public.pc360_guest_directory(tok) is not null or (public.pc360_software_status(o)->>'paid')::bool then raise exception 'Revoked directory';end if;
  begin perform public.pc360_guest_submit(tok,uid,gen_random_uuid(),'Revoked','routine',null);raise exception 'Revoked report';exception when insufficient_privilege then null;end;
  update pc360_portfolios.agreements set revoked_at=null,accepted_at=now()-interval '2 days',payment_checked_at=now()-interval '2 days',paid_until=now()-interval '1 day' where org_id=o;
  if public.pc360_guest_directory(tok) is not null then raise exception 'Expired directory';end if;
  insert into size_check values(n,actual,ms1,ms2,ms3,ms4,'last unit, retry, access, resolution, expiry');
 end loop;
end $test$;
select * from size_check order by n;
rollback;
