-- Staging only. Build two complete, isolated member journeys under actual API roles.
begin;
set local statement_timeout='40s';
do $$ begin
 if to_regprocedure('pc360_guest.queue_software_test()') is null then raise exception 'Staging only';end if;
end $$;
select set_config('fixture.user1',gen_random_uuid()::text,true),set_config('fixture.user2',gen_random_uuid()::text,true);
insert into auth.users(id,email,email_confirmed_at)
 select id,id||'@example.invalid',now() from (values(current_setting('fixture.user1')::uuid),(current_setting('fixture.user2')::uuid)) x(id);
set local role authenticated;
do $$declare a uuid; b uuid; q jsonb;begin
 perform set_config('request.jwt.claim.sub',current_setting('fixture.user1'),true);
 a:=public.pc360_software_create_owner('Synthetic large account');
 perform set_config('fixture.large',a::text,true);
 perform set_config('request.jwt.claim.sub',current_setting('fixture.user2'),true);
 b:=public.pc360_software_create_owner('Synthetic standard account');
 perform set_config('fixture.standard',b::text,true);
 select jsonb_agg(jsonb_build_object('name','Flat '||i,'postcode','')) into q from generate_series(1,100) i;
 if public.pc360_software_register_units(b,'rental',q) is distinct from 100 then raise exception 'Standard 100';end if;
 if (public.pc360_software_status(b)->>'paid')::boolean then raise exception 'Unpaid standard access';end if;
end $$;
reset role;
select pc360_portfolios.provision(current_setting('fixture.large')::uuid,2000,'SYNTH-'||gen_random_uuid(),now(),now(),now()+interval '1 day');
set local role authenticated;
do $$ declare o uuid:=current_setting('fixture.large')::uuid; vals jsonb; amount int:=0; seen int; p jsonb; s uuid; k int;
begin
 perform set_config('request.jwt.claim.sub',current_setting('fixture.user1'),true);
 select jsonb_agg(jsonb_build_object('name','Lodge '||i,'postcode','') order by i) into vals from generate_series(1,2000) i;
 if public.pc360_large_software_register(o,'caravan',vals) is distinct from 2000 then raise exception 'Register';end if;
 for k in 0..7 loop
  select count(*) into seen from (select id,name,postcode from public.pc360_business_properties where org_id=o order by name,id limit 250 offset 250*k) c;
  if seen<>250 then raise exception 'Missing page %',k;end if;amount:=amount+seen;
 end loop;
 if amount<>2000 then raise exception 'Missing units';end if;
 select jsonb_agg(jsonb_build_object('name',name,'property',id)) into p from public.pc360_business_properties where org_id=o;
 s:=(public.pc360_guest_manager(o,'save',jsonb_build_object('name','All units','units',p,'notifyMe',true))#>>'{}')::uuid;
 perform set_config('fixture.token',(public.pc360_guest_manager(o,'sites','{}')->0->>'token'),true);
 perform set_config('request.jwt.claim.sub',current_setting('fixture.user2'),true);
 if exists(select from public.pc360_business_properties where org_id=o) then raise exception 'Customer sees another portfolio';end if;
 begin perform public.pc360_guest_manager(o,'sites','{}');raise exception 'Customer sees another QR list';exception when insufficient_privilege then null;end;
 begin perform public.pc360_portfolio_inbox();raise exception 'Customer sees enquiries';exception when insufficient_privilege then null;end;
end $$;
reset role;
set local role anon;
do $$declare v jsonb;begin
 v:=public.pc360_guest_directory(current_setting('fixture.token')::uuid);
 if jsonb_array_length(v->'units') is distinct from 2000 then raise exception 'Missing directory';end if;
 if v->'units'->0 ?| array['postcode','property','org','manager'] then raise exception 'Guest privacy';end if;
end $$;
reset role;
select (select count(*) from public.pc360_business_properties where org_id=current_setting('fixture.large')::uuid) as paged,
 (select count(*) from public.pc360_business_properties where org_id=current_setting('fixture.standard')::uuid) as standard,
 (select count(*) from public.pc360_business_checkout_attempts where org_id in (current_setting('fixture.large')::uuid,current_setting('fixture.standard')::uuid)) as checkouts,
 'manager RLS, isolated inbox and anonymous directory passed' as result;
rollback;
