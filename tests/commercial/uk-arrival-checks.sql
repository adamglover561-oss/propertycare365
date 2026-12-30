-- On staging after migration. Synthetic records only, with no delivery route.
begin;
set local plpgsql.check_asserts=on;
do $test$
declare
  org uuid:=gen_random_uuid(); other_org uuid:=gen_random_uuid();
  mgr uuid:=gen_random_uuid(); viewer uuid:=gen_random_uuid();
  prop uuid:=gen_random_uuid(); site_id uuid:=gen_random_uuid();
  first_id uuid:=gen_random_uuid(); second_id uuid:=gen_random_uuid();
  a jsonb; b jsonb; result jsonb; v text;
  future text:=to_char((now() at time zone 'Europe/London')::date+2,'YYYY-MM-DD')||'T15:30';
begin
  assert not has_function_privilege('anon','public.pc360_uk_repairs(uuid,text,jsonb)','execute');
  assert not has_table_privilege('authenticated','pc360_guest.repair_checks','insert');
  insert into auth.users(id,email,email_confirmed_at) values(mgr,mgr::text||'@example.invalid',now()),(viewer,viewer::text||'@example.invalid',now());
  insert into public.pc360_business_orgs(id,name) values(org,'Fictional repair test'),(other_org,'Other repair test');
  insert into public.pc360_business_members(org_id,user_id,role) values(org,mgr,'manager'),(org,viewer,'viewer'),(other_org,mgr,'manager');
  insert into public.pc360_business_properties(id,org_id,name,property_type) values(prop,org,'Lodge 7','holiday_let');
  insert into pc360_launch.software_orgs(org_id,selected_by) values(org,mgr);
  insert into pc360_launch.software_trials(org_id,started_by,terms_version,property_ids,started_at,ends_at)
    values(org,mgr,'uk-trial-2026-12-28-v1',array[prop],now(),now()+interval '336 hours');
  insert into pc360_guest.sites(id,org,manager,label) values(site_id,org,mgr,'Test Park');
  insert into pc360_guest.reports(id,alert_user,request,site,org,property,unit_label,issue,impact,state) values
   (first_id,mgr,gen_random_uuid(),site_id,org,prop,'Lodge 7','TEST issue 1','routine','new'),
   (second_id,mgr,gen_random_uuid(),site_id,org,prop,'Lodge 7','TEST issue 2','heating_hot_water','internal');
  perform set_config('request.jwt.claim.sub',viewer::text,true);
  begin
    perform public.pc360_uk_repairs(org,'summary','{}');
    raise exception 'Viewer granted';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub',mgr::text,true);
  begin
    perform public.pc360_uk_repairs(other_org,'summary','{}');
    raise exception 'Non-software granted';
  exception when insufficient_privilege then null; end;
  insert into pc360_launch.software_orgs(org_id,selected_by) values(other_org,mgr);
  a:=jsonb_build_object('id',first_id,'version',0,'previous','new','at',future);
  b:=jsonb_build_object('id',second_id,'version',0,'previous','internal','verified',true);
  set local role authenticated;
  assert public.pc360_uk_repairs(org,'summary','{}')='{"open":2,"urgent":1}'::jsonb;
  begin
    perform public.pc360_uk_repairs(other_org,'arrival',a);
    raise exception 'Cross-org granted';
  exception when raise_exception then if sqlerrm<>'Already handled' then raise;end if;end;
  begin
    perform public.pc360_uk_repairs(org,'arrival',a||'{"at":"2020-01-01T12:30"}');
    raise exception 'Past date';
  exception when raise_exception then if sqlerrm<>'Check arrival time' then raise;end if;end;
  begin
    perform public.pc360_uk_repairs(org,'arrival',a||'{"at":"2030-03-31T01:30"}');
    raise exception 'Nonexistent UK time';
  exception when raise_exception then if sqlerrm<>'Check arrival time' then raise;end if;end;
  begin
    perform public.pc360_uk_repairs(org,'arrival',a||'{"at":"2030-10-27T01:30"}');
    raise exception 'Ambiguous UK time';
  exception when raise_exception then if sqlerrm<>'Check arrival time' then raise;end if;end;
  perform public.pc360_uk_repairs(org,'arrival',a);
  result:=public.pc360_uk_repairs(org,'inbox','{"open":true}');
  assert jsonb_array_length(result)=2 and result#>>'{0,arrival}'=result#>>'{1,arrival}';
  v:=result#>>'{0,revision}';
  assert v is not null and to_char((result#>>'{0,arrival}')::timestamptz at time zone 'Europe/London','YYYY-MM-DD"T"HH24:MI')=future;
  begin
    perform public.pc360_uk_repairs(org,'confirm_repair',b);
    raise exception 'Stale arrival allowed';
  exception when raise_exception then if sqlerrm<>'Already handled' then raise;end if;end;
  a:=a||jsonb_build_object('revision',v);
  b:=b||jsonb_build_object('revision',v);
  begin
    perform public.pc360_uk_repairs(org,'confirm_repair',a);
    raise exception 'Unverified resolution allowed';
  exception when raise_exception then if sqlerrm<>'Check repair first' then raise;end if;end;
  perform public.pc360_guest_manager(org,'handover',b||'{"action":"assign","duty":"maintenance","minutes":30}');
  begin
    perform public.pc360_uk_repairs(org,'confirm_repair',b);
    raise exception 'Stale handover allowed';
  exception when raise_exception then if sqlerrm<>'Already handled' then raise;end if;end;
  b:=b||'{"version":1}';
  result:=public.pc360_uk_repairs(org,'confirm_repair',b);
  assert result->>'remaining'='1' and result->>'checked' is not null;
  assert public.pc360_uk_repairs(org,'summary','{}')='{"open":1,"urgent":0}'::jsonb;
  begin
    perform public.pc360_uk_repairs(org,'confirm_repair',b);
    raise exception 'Double check allowed';
  exception when raise_exception then if sqlerrm<>'Already handled' then raise;end if;end;
  perform public.pc360_uk_repairs(org,'arrival',a||'{"at":""}');
  result:=public.pc360_uk_repairs(org,'inbox','{"open":true}');
  assert result#>>'{0,arrival}' is null;
  a:=a||jsonb_build_object('revision',result#>>'{0,revision}');
  result:=public.pc360_uk_repairs(org,'inbox','{"open":false}');
  assert result#>>'{0,arrival}' is not null and result#>>'{0,checkedByMe}'='true' and result#>>'{0,checked}' is not null;
  reset role;
  assert exists(select from pc360_guest.reports where id=second_id and actor=mgr and state='resolved');
  update pc360_launch.software_trials set ends_at=now()-interval '1 hour',started_at=now()-interval '337 hours' where org_id=org;
  set local role authenticated;
  begin
    perform public.pc360_uk_repairs(org,'confirm_repair',a||'{"verified":true}');
    raise exception 'Expired trial allowed';
  exception when insufficient_privilege then null;end;
  reset role;
  update pc360_launch.software_trials set ends_at=now()+interval '336 hours',started_at=now() where org_id=org;
  set local role authenticated;
  result:=public.pc360_uk_repairs(org,'confirm_repair',a||'{"verified":true}');
  assert result->>'remaining'='0' and result->>'arrival' is null;
  assert public.pc360_uk_repairs(org,'summary','{}')='{"open":0,"urgent":0}'::jsonb;
  reset role;
end $test$;
select 'UK repair checks passed' as result;
rollback;
