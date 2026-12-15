-- Rollback-only integration test for a Commercial staging database only.
begin;
set local statement_timeout='12s';
do $qa$
declare
 org_a uuid:=gen_random_uuid();org_b uuid:=gen_random_uuid();
 a uuid:=gen_random_uuid();b uuid:=gen_random_uuid();p uuid:=gen_random_uuid();q uuid:=gen_random_uuid();
 actor uuid; site uuid; site_b uuid; token_a uuid; token_b uuid;
 unit_a jsonb; unit_b jsonb; saved jsonb; again jsonb; request_id uuid:=gen_random_uuid(); report jsonb; new_job uuid;
begin
 if has_function_privilege('anon','public.pc360_guest_manager(uuid,text,jsonb)','execute')
 or has_function_privilege('anon','public.pc360_guest_submit(uuid,uuid,uuid,text,text,text)','execute')
 or has_function_privilege('anon','public.pc360_guest_job_photo(uuid)','execute')
 or has_table_privilege('anon','pc360_guest.reports','select')
 or has_table_privilege('authenticated','pc360_guest.reports','select')
 or not has_function_privilege('anon','public.pc360_guest_directory(uuid)','execute')
 then raise exception 'Unexpected grants'; end if;
 foreach actor in array array[a,b] loop
  insert into auth.users(id,email,email_confirmed_at) values(actor,'qa-guest-'||actor||'@example.invalid',now());
 end loop;
 insert into public.pc360_business_orgs(id,name) values(org_a,'QA guest park A'),(org_b,'QA guest park B');
 insert into public.pc360_business_members(user_id,org_id,role) values(a,org_a,'manager'),(b,org_b,'manager');
 insert into public.pc360_business_properties(id,org_id,name,property_type)
 values(p,org_a,'PRIVATE A','caravan'),(q,org_b,'PRIVATE B','holiday_let');
 perform set_config('request.jwt.claim.sub',a::text,true);
 begin
  perform public.pc360_guest_manager(org_a,'save',jsonb_build_object('name','QA','notifyMe',true,
   'units',jsonb_build_array(jsonb_build_object('property',q,'name','Other park'))));
  raise exception 'Cross-org link allowed';
 exception when raise_exception then if sqlerrm<>'Invalid locations' then raise;end if;end;
 site:=(public.pc360_guest_manager(org_a,'save',jsonb_build_object('name','Test Park','notifyMe',true,'units',
  jsonb_build_array(jsonb_build_object('property',p,'name','Caravan 25'))))#>>'{}')::uuid;
 token_a:=(public.pc360_guest_manager(org_a,'sites','{}')->0->>'token')::uuid;
 perform set_config('request.jwt.claim.sub',b::text,true);
 site_b:=(public.pc360_guest_manager(org_b,'save',jsonb_build_object('name','Cottages','notifyMe',true,'units',
  jsonb_build_array(jsonb_build_object('property',q,'name','Cottage 5'))))#>>'{}')::uuid;
 token_b:=(public.pc360_guest_manager(org_b,'sites','{}')->0->>'token')::uuid;
 perform set_config('request.jwt.claim.sub','',true);
 unit_a:=public.pc360_guest_directory(token_a)->'units'->0;
 unit_b:=public.pc360_guest_directory(token_b)->'units'->0;
 if unit_a->>'name' is distinct from 'Caravan 25' or unit_a-'{id,name}'::text[]<>'{}'::jsonb
   or public.pc360_guest_directory(gen_random_uuid()) is not null then raise exception 'Public data invalid'; end if;
 begin perform public.pc360_guest_submit(token_a,(unit_b->>'id')::uuid,request_id,'Dripping tap','routine',null);
  raise exception 'Mismatched unit';exception when raise_exception then if sqlerrm<>'Unavailable' then raise;end if;end;
 begin perform public.pc360_guest_submit(token_a,(unit_a->>'id')::uuid,request_id,'Dripping tap','routine','YWJj');
  raise exception 'Bad photo';exception when raise_exception then if sqlerrm<>'Invalid photo' then raise;end if;end;
 saved:=public.pc360_guest_submit(token_a,(unit_a->>'id')::uuid,request_id,'Dripping tap','routine',null);
 again:=public.pc360_guest_submit(token_a,(unit_a->>'id')::uuid,request_id,'Dripping tap','routine',null);
 if saved is distinct from again or saved->>'ref' is null or
  (select count(*) from pc360_guest.reports where org=org_a and alert_user=a)<>1 then raise exception 'Retry failed';end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 begin perform public.pc360_guest_manager(org_a,'inbox','{}');
  raise exception 'Other business read';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 report:=public.pc360_guest_manager(org_a,'inbox','{}')->0;
 if report->>'ref' is distinct from saved->>'ref' or report->>'state' is distinct from 'new' then raise exception 'Missing report';end if;
 perform public.pc360_guest_manager(org_a,'internal',report||'{"previous":"new"}');
 if exists(select 1 from public.pc360_business_jobs where org_id=org_a)
  then raise exception 'Unapproved job';end if;
 begin perform public.pc360_guest_manager(org_a,'forwarded',report||'{"previous":"new"}');
  raise exception 'Stale manager action';exception when raise_exception then if sqlerrm<>'Already handled' then raise;end if;end;
 new_job:=(public.pc360_guest_manager(org_a,'forwarded',report||'{"previous":"internal"}')->>'job')::uuid;
 if new_job is null or (public.pc360_guest_manager(org_a,'forwarded',report||'{"previous":"internal"}')->>'job')::uuid<>new_job or
  (select count(*) from public.pc360_business_jobs where org_id=org_a)<>1 or
  not exists(select 1 from public.pc360_business_jobs where id=new_job and requested_by=a and status='New'
   and property_id=p and appointment_at is null) then raise exception 'Forward failed';end if;
 perform public.pc360_guest_submit(token_a,(unit_a->>'id')::uuid,gen_random_uuid(),'Dripping tap','routine',null);
 report:=public.pc360_guest_manager(org_a,'inbox','{}')->0;
 begin perform public.pc360_guest_manager(org_a,'forwarded',report||'{"previous":"new"}');
  raise exception 'Duplicate job';exception when raise_exception then if sqlerrm<>'Matching job open' then raise;end if;end;
 perform public.pc360_guest_manager(org_a,'dismissed',report||'{"previous":"new"}');
 for i in 1..4 loop
  perform public.pc360_guest_submit(token_a,(unit_a->>'id')::uuid,gen_random_uuid(),'Test leak '||i,'active_leak',null);
 end loop;
 begin perform public.pc360_guest_submit(token_a,(unit_a->>'id')::uuid,gen_random_uuid(),'Another report','routine',null);
  raise exception 'No throttling';exception when raise_exception then if sqlerrm<>'Rate limited' then raise;end if;end;
 perform public.pc360_guest_manager(org_a,'rotate',jsonb_build_object('id',site,'version',1));
 if public.pc360_guest_directory(token_a) is not null then raise exception 'Replaced QR active';end if;
 token_a:=(public.pc360_guest_manager(org_a,'sites','{}')->0->>'token')::uuid;
 if public.pc360_guest_directory(token_a) is null then raise exception 'Missing new QR'; end if;
 perform public.pc360_guest_manager(org_a,'pause',jsonb_build_object('id',site,'version',2));
 if public.pc360_guest_directory(token_a) is not null or public.pc360_guest_directory(token_b) is null then raise exception 'Pause failed';end if;
end $qa$;
select 'PASS guest isolation, retries, approval, duplicate jobs, rate limiting and QR rotation' as result;
rollback;
