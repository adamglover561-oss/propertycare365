-- Run on the isolated staging database only. All synthetic data is rolled back.
begin;
do $setup$
declare u uuid:=gen_random_uuid(); o uuid:=gen_random_uuid(); v uuid:=gen_random_uuid();
begin
 insert into auth.users(id,email) values(u,u::text||'@example.invalid'),(v,v::text||'@example.invalid');
 insert into public.pc360_business_orgs(id,name) values(o,'Fictional register test');
 insert into public.pc360_business_members(org_id,user_id,role) values(o,u,'manager'),(o,v,'viewer');
 perform set_config('test.org',o::text,true);
 perform set_config('test.manager',u::text,true);
 perform set_config('test.viewer',v::text,true);
end $setup$;
set local role authenticated;
do $test$
declare o uuid:=current_setting('test.org')::uuid;
 flags jsonb:='{"v":1,"plan":"custom","service":true,"grouped":false,"review":false,"calls":0}';
 draft jsonb; items jsonb; result jsonb; start_time timestamptz;
begin
 select flags||jsonb_build_object('rows',jsonb_agg(case when n<=30 then '[1,0,0,0]'::jsonb when n<=45 then '[0,0,1,0]'::jsonb else '[0,1,0,0]'::jsonb end order by n)),
        jsonb_agg(jsonb_build_object('name','Unit '||n,'postcode','PL25 1AA') order by n)
 into draft,items from generate_series(1,50) n;
 perform set_config('request.jwt.claim.sub',current_setting('test.manager'),true);
 perform public.pc360_save_estimate_draft(o,draft);
 perform set_config('request.jwt.claim.sub',current_setting('test.viewer'),true);
 begin perform public.pc360_register_estimate_locations(o,draft,'rental',items); raise exception 'viewer accepted'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',current_setting('test.manager'),true);
 begin perform public.pc360_register_estimate_locations(gen_random_uuid(),draft,'rental',items); raise exception 'wrong org accepted'; exception when insufficient_privilege then null; end;
 begin perform public.pc360_register_estimate_locations(o,draft||'{"calls":1}','rental',items); raise exception 'changed estimate accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.pc360_register_estimate_locations(o,draft,'rental',items-1); raise exception 'short list accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.pc360_register_estimate_locations(o,draft,'rental',jsonb_set(items,'{49}','{"name":"UNIT  1","postcode":"pl251aa"}')); raise exception 'duplicate accepted'; exception when invalid_parameter_value then null; end;
 if exists(select 1 from public.pc360_business_properties where org_id=o) then raise exception 'partial write'; end if;
 start_time:=clock_timestamp();
 if public.pc360_register_estimate_locations(o,draft,'rental',items)<>50 then raise exception 'wrong count'; end if;
 perform set_config('test.duration',(clock_timestamp()-start_time)::text,true);
 begin perform public.pc360_register_estimate_locations(o,draft,'rental',items); raise exception 'repeat accepted'; exception when unique_violation then null; end;
 result:=public.pc360_check_membership_estimate(o);
 if result->>'monthly_estimate_pence'<>'41984' or result->>'portfolio_counts_match'<>'true' or
    (select count(*) from public.pc360_business_properties where org_id=o)<>50 or
    (select count(*) from public.pc360_business_appliances where org_id=o)<>50 then raise exception 'mismatch %',result; end if;
 perform set_config('test.result',result::text,true);
end $test$;
select current_setting('test.result')::jsonb as checked,current_setting('test.duration') as batch_duration;
rollback;
