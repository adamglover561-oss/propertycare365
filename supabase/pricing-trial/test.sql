-- Synthetic rows only, no Stripe or notification calls. Every fixture rolls back.
begin;
do $test$
declare
 u uuid:=gen_random_uuid(); o uuid; n integer; j integer; fee integer; expected integer;
 a jsonb; items jsonb; draft jsonb; attempt jsonb; result jsonb; data jsonb;
 ts timestamptz; cases integer:=0; assertions integer:=0; lines jsonb:='[]'; band record;
begin
 if not exists(select 1 from pg_proc where proname='pc360_staging_my_fault_alert_states') then raise exception 'Staging only'; end if;
 insert into auth.users(id,email,email_confirmed_at) values(u,u::text||'@example.invalid',now());
 perform set_config('request.jwt.claim.sub',u::text,true);
 o:=gen_random_uuid();
 insert into public.pc360_business_orgs(id,name) values(o,'Fictional tariff boundary check');
 insert into public.pc360_business_members(org_id,user_id,role) values(o,u,'manager');
 for n in 1..100 loop
  fee:=case when n<6 then 1499 when n<16 then 2499 when n<26 then 2900 when n<51 then 2900+80*(n-25) else 4900+60*(n-50) end;
  select jsonb_agg('[0,0,0,0]'::jsonb) into items from generate_series(1,n);
  draft:=jsonb_build_object('v',1,'plan','essential','service',false,'grouped',false,'review',false,'calls',0,'rows',items);
  perform public.pc360_save_estimate_draft(o,draft);
  result:=public.pc360_check_membership_estimate(o);
  if (result->>'monthly_standard_pence')::int is distinct from fee or (result->>'monthly_estimate_pence')::int is distinct from fee
    then raise exception 'Mismatch for % properties',n; end if;
  assertions:=assertions+1;
 end loop;
 for band in select * from (values
    (1,6,5,7999),(1,6,0,5499),(1,1,5,4666),(5,1,5,7333),(6,1,5,8999),(15,1,5,14999),(16,1,5,16067),
    (25,1,0,19567),(26,1,0,20314),(45,1,20,44500),(50,1,0,41984),(51,1,0,38960),(100,1,0,74567)
 ) examples(props,qty,visits,price) loop
  n:=band.props;o:=gen_random_uuid();
  insert into public.pc360_business_orgs(id,name) values(o,'Fictional subscription amount check');
  insert into public.pc360_business_members(org_id,user_id,role) values(o,u,'manager');
  items:='[]';
  for j in 1..n loop
   a:=case when n=45 or (n=50 and j>45) then '[0,1,0,0]'::jsonb when n=50 and j>30 then '[0,0,1,0]'::jsonb else jsonb_build_array(band.qty,0,0,0) end;
   items:=items||jsonb_build_array(a);
   perform public.pc360_add_property_with_appliances(o,'Example '||j,'rental','unknown','',(a->>0)::int,(a->>1)::int,(a->>2)::int,0);
  end loop;
  draft:=jsonb_build_object('v',1,'plan','custom','service',true,'grouped',false,'review',false,'calls',band.visits,'rows',items);
  perform public.pc360_save_estimate_draft(o,draft);
  select updated_at into ts from public.pc360_business_estimate_drafts where org_id=o;
  result:=public.pc360_check_membership_estimate(o);
  if (result->>'monthly_standard_pence')::int is distinct from band.price or result->>'portfolio_counts_match' is distinct from 'true'
   then raise exception 'Pricing or portfolio mismatch, % properties, expected %, actual %',n,band.price,result; end if;
  attempt:=jsonb_build_object('id',gen_random_uuid(),'org_id',o,'user_id',u,'account_id','acct_testfixture','product_id','prod_testfixture','livemode',false,'monthly_pence',band.price,'draft_updated_at',ts,'selections',draft,'terms_url','https://propertycare360-business-testing.onrender.com/business-preview/billing/terms.html','terms_version','trial-test-only','params','{}'::jsonb);
  begin
   perform public.pc360_billing_claim_checkout(attempt||jsonb_build_object('monthly_pence',band.price+1));
   raise exception 'Mismatched amount accepted';
  exception when raise_exception then if sqlerrm<>'Amount changed' then raise; end if;
  end;
  data:=public.pc360_billing_claim_checkout(attempt);
  if (data->>'monthly_pence')::int is distinct from band.price or data->>'livemode' is distinct from 'false' then raise exception 'Checkout record mismatch'; end if;
  if public.pc360_billing_claim_checkout(attempt)->>'id' is distinct from data->>'id' then raise exception 'Lost checkout identity'; end if;
  cases:=cases+1;
  lines:=lines||jsonb_build_array(jsonb_build_array(n,band.price));
 end loop;
 perform set_config('trial.result',jsonb_build_object('software_counts',assertions,'matched_amounts',cases,'prices',lines)::text,true);
end $test$;
select current_setting('trial.result')::jsonb as checks;
rollback;
