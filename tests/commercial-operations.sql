-- Self-contained rollback test. No committed users, jobs, Stripe events, payments or mail.
begin;
set local lock_timeout='2s';
set local statement_timeout='15s';
do $install$ begin
 if not exists(select 1 from pg_trigger where tgname='pc360_apply_job_visit' and tgrelid='public.pc360_business_jobs'::regclass) then
 create trigger pc360_apply_job_visit after update of status,appointment_at on public.pc360_business_jobs for each row execute function pc360_ops.job_change();
 end if;
end $install$;
do $qa$
declare
 org uuid:=gen_random_uuid();other_org uuid:=gen_random_uuid();who uuid:=gen_random_uuid();op uuid:=gen_random_uuid();eng uuid:=gen_random_uuid();
 site uuid:=gen_random_uuid();site2 uuid:=gen_random_uuid();third uuid:=gen_random_uuid();
 j1 uuid:=gen_random_uuid();j2 uuid:=gen_random_uuid();j3 uuid:=gen_random_uuid();
 a uuid:=gen_random_uuid();ref uuid;evt jsonb;c jsonb;tick timestamptz:=now()+interval '1 day';
 today date:=(now() at time zone 'Europe/London')::date;clock9 timestamptz:=(today+time '09:00') at time zone 'Europe/London';
begin
 foreach ref in array array[who,op,eng] loop
  insert into auth.users(id,email,email_confirmed_at) values(ref,'qa-ops-rollback-'||ref||'@example.invalid',now());
 end loop;
 insert into public.pc360_business_orgs(id,name,created_at) values(org,'INTERNAL OPS ROLLBACK',now()-interval '2 months');
 insert into public.pc360_business_members(user_id,org_id,role) values(who,org,'manager');
 insert into public.pc360_business_operators(user_id) values(op);
 insert into public.pc360_business_engineers(user_id,display_name) values(eng,'QA rollback');
 foreach ref in array array[site,site2,third] loop
  insert into public.pc360_business_properties(id,org_id,name,property_type) values(ref,org,'QA site','holiday_let');
 end loop;
 insert into public.pc360_business_jobs(id,org_id,property_id,requested_by,issue,reported_impact,created_at)
 values(j1,org,site,who,'QA OPS 1','routine',now()),(j2,org,site2,who,'QA OPS 2','active_leak',now()-interval '16 minutes'),(j3,org,third,who,'QA OPS 3','routine',now());
 insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values(j1,eng),(j2,eng);
 begin
  update public.pc360_business_jobs set status='Planned',appointment_at=tick where id=j1;
  raise exception 'unpaid booking permitted';
 exception when check_violation then if sqlerrm not like 'No paid membership%' then raise;end if;end;
 insert into public.pc360_business_checkout_attempts(id,org_id,user_id,account_id,livemode,product_id,monthly_pence,selections,portfolio_snapshot,draft_updated_at,terms_version,terms_url,params,status)
 values(a,org,who,'acct_rollback',true,'prod_rollback',1499,'{"calls":1,"service":true}',jsonb_build_array(jsonb_build_object('property_id',site),jsonb_build_object('property_id',site2)),now(),'qa','https://example.invalid','{}','open');
 insert into public.pc360_business_billing_accounts(org_id,stripe_account_id,livemode,active_attempt_id) values(org,'acct_rollback',true,a);
 evt:=jsonb_build_object('org_id',org,'attempt_id',a,'event_id','qa_rollback_evt','event_type','invoice.paid','expected_version',0,'state',jsonb_build_object(
  'stripe_customer_id','cus_rollback','stripe_subscription_id','sub_rollback','subscription_status','active','membership_active',true,
  'cancel_at_period_end',false,'latest_invoice_id','in_rollback','invoice_status','paid','paid_until',now()+interval '1 month'));
 if public.pc360_billing_apply_event(evt)<>'applied' then raise exception 'activation';end if;
 if public.pc360_billing_apply_event(evt)<>'duplicate' then raise exception 'webhook retry';end if;
 c:=pc360_ops.cover(org,site);
 if c->>'state'<>'Active' or (c->>'available')::integer<>1 then raise exception 'not eligible %',c;end if;
 if pc360_ops.cover(org,third)->>'state'<>'Property outside paid plan' then raise exception 'out of scope property';end if;
 perform pc360_ops.dispatch();perform pc360_ops.dispatch();
 if (select count(*) from pc360_ops.notices where topic='escalation' and job_id=j2)<>1 then raise exception 'escalation timing';end if;
 select id into ref from pc360_ops.notices where topic='escalation' and job_id=j2;
 if pc360_ops.recipient(ref,org,'escalation') is null then raise exception 'repeat destination';end if;
 perform set_config('request.jwt.claims',json_build_object('sub',op,'role','authenticated')::text,true);
 set local role authenticated;
 perform public.pc360_visit_decision(j2,'ack','');
 update public.pc360_business_jobs set status='Planned',appointment_at=tick where id=j1;
 reset role;
 if pc360_ops.recipient(ref,org,'escalation') is not null then raise exception 'ack suppression';end if;
 if (pc360_ops.cover(org,site2)->>'held')::int<>1 then raise exception 'missing reserve'; end if;
 begin
  update public.pc360_business_jobs set status='Planned' where id=j2;raise exception 'double booking last slot';
 exception when check_violation then if sqlerrm not like 'No shared%' then raise;end if;end;
 update public.pc360_business_jobs set status='Cancelled' where id=j1;
 if (pc360_ops.cover(org,site)->>'available')::int<>1 then raise exception 'cancelled reservation';end if;
 update public.pc360_business_jobs set status='Planned',appointment_at=tick where id=j2;
 perform public.pc360_visit_decision(j3,'separate','Authorised QA only');
 insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values(j3,eng);
 begin
  update public.pc360_business_jobs set status='Planned',appointment_at=tick where id=j3;raise exception 'duplicate slot';
 exception when check_violation then if sqlerrm not like 'This engineer%' then raise;end if;end;
 update public.pc360_business_jobs set status='Planned',appointment_at=tick+interval '2 hours' where id=j3;
 update public.pc360_business_billing_accounts set membership_active=false,subscription_status='past_due' where org_id=org;
 begin
  update public.pc360_business_jobs set status='In progress' where id=j2;raise exception 'late invoice missed';
 exception when check_violation then if sqlerrm not like 'Payment not confirmed%' then raise;end if;end;
 update public.pc360_business_billing_accounts set membership_active=true,subscription_status='active' where org_id=org;
 perform set_config('request.jwt.claims',json_build_object('sub',eng,'role','authenticated')::text,true);
 set local role authenticated;
 c:=public.pc360_commercial_operations('engineer');
 if jsonb_array_length(c->'jobs')<>2 or c->'accounts'<>'[]'::jsonb then raise exception 'engineer scope';end if;
 update public.pc360_business_jobs set status='In progress' where id=j2;
 update public.pc360_business_jobs set status='Completed',completion_outcome='resolved',completion_summary='Internal QA only' where id=j2;
 reset role;
 c:=pc360_ops.cover(org,site);if (c->>'used')::int<>1 or (c->>'available')::int<>0 then raise exception 'usage';end if;
 if (pc360_ops.cover(org,site,now()+interval '1 year 1 day')->>'available')::int<>1 then raise exception 'annual reset';end if;
 if (select count(*) from pc360_ops.notices where topic='completion' and job_id=j2)<>1 then raise exception 'completion alert';end if;
 insert into public.pc360_business_inspections(org_id,property_id,kind,confirmed_due_date,evidence_note) values(org,site,'boiler_service',today+30,'QA');
 perform pc360_ops.dispatch(clock9);perform pc360_ops.dispatch(clock9);perform pc360_ops.dispatch(clock9+interval '23 days');perform pc360_ops.dispatch(clock9+interval '30 days');
 if (select count(*) from pc360_ops.notices where topic='reminder' and org_id=org)<>3 then raise exception 'duplicate or missing reminders';end if;
 insert into public.pc360_business_work_logs(job_id,labour_minutes,travel_minutes,admin_minutes,hourly_cost_pence,materials_pence,other_cost_pence,job_revenue_pence)
 values(j2,30,20,10,1000,400,100,600);
 perform set_config('request.jwt.claims',json_build_object('sub',op,'role','authenticated')::text,true);
 select value->'financial' into c from jsonb_array_elements(public.pc360_commercial_operations('admin')->'accounts') where value->>'id'=org::text;
 if (c->>'payments')::int<>1499 or (c->>'cost')::int<>1500 or (c->>'revenue')::int<>600 then raise exception 'wrong financials %',c;end if;
 perform set_config('request.jwt.claims',json_build_object('sub',who,'role','authenticated')::text,true);
 set local role authenticated;
 c:=public.pc360_commercial_operations('manager',org);
 if c#>>'{accounts,0,financial}' is not null or jsonb_array_length(c->'reports')<2 or c#>>'{reports,0,completed}'<>'1' then raise exception 'manager reports';end if;
 begin perform public.pc360_commercial_operations('admin');raise exception 'admin access';exception when insufficient_privilege then null;end;
 begin perform public.pc360_commercial_operations('manager',other_org);raise exception 'other company';exception when insufficient_privilege then null;end;
 reset role;
 update public.pc360_business_billing_accounts set membership_active=false,subscription_status='canceled' where org_id=org;
 if pc360_ops.cover(org,site)->>'state'<>'Cancelled' then raise exception 'cancellation';end if;
end $qa$;
select 'PASS' as result,count(*) as notices from pc360_ops.notices n join public.pc360_business_orgs o on o.id=n.org_id where o.name='INTERNAL OPS ROLLBACK';rollback;