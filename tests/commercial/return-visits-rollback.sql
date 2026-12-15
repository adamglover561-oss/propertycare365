-- Isolated synthetic visits. No external calls. Always roll back the transaction.
begin;
set local lock_timeout='2s';
set local statement_timeout='12s';
do $qa$
<<review_qa>>
declare
 org uuid:=gen_random_uuid();site uuid:=gen_random_uuid();other uuid:=gen_random_uuid();
 manager uuid:=gen_random_uuid();office uuid:=gen_random_uuid();engineer uuid:=gen_random_uuid();outsider uuid:=gen_random_uuid();
 original uuid:=gen_random_uuid();repair uuid:=gen_random_uuid();wrong uuid:=gen_random_uuid();
 uid uuid;receipt uuid;before_row jsonb;
begin
 foreach uid in array array[manager,office,engineer,outsider] loop
  insert into auth.users(id,email,email_confirmed_at) values(uid,uid::text||'@example.invalid',now());
 end loop;
 insert into public.pc360_business_orgs(id,name) values(org,'PC360 RETURN QA ROLLBACK');
 insert into public.pc360_business_operators(user_id) values(office);
 insert into public.pc360_business_members(user_id,org_id,role) values(manager,org,'manager');
 insert into public.pc360_business_engineers(user_id,display_name) values(engineer,'QA engineer');
 insert into public.pc360_business_properties(id,org_id,name,property_type)
 values(site,org,'QA Cottage','holiday_let'),(other,org,'Other cottage','holiday_let');
 insert into public.pc360_business_jobs(id,org_id,property_id,requested_by,issue,created_at,status,completion_outcome,completion_summary,completion_follow_up,completed_at)
 values(original,org,site,manager,'Original test visit',now()-interval '6 day','Completed','follow_up_required','Original findings','Return required',now()-interval '4 day'),
 (repair,org,site,manager,'Return test visit',now()-interval '3 day','Completed','resolved','Fictional repair',null,now()-interval '1 day'),
 (wrong,org,other,manager,'Wrong site visit',now()-interval '2 day','Completed','resolved','Other site',null,now());
 insert into public.pc360_business_job_assignments(job_id,engineer_user_id) values(original,engineer);
 select to_jsonb(j) into before_row from public.pc360_business_jobs j where id=original;
 if has_function_privilege('anon','public.pc360_follow_up_links(uuid[])','execute')
 or has_function_privilege('anon','public.pc360_record_follow_up(uuid,uuid,uuid)','execute') then raise exception 'Guest permission'; end if;
 set local role authenticated;
 foreach uid in array array[manager,engineer,outsider] loop
  perform set_config('request.jwt.claim.sub',uid::text,true);
  begin perform public.pc360_record_follow_up(original,repair);raise exception 'Non-office write';exception when insufficient_privilege then null;end;
 end loop;
 perform set_config('request.jwt.claim.sub',office::text,true);
 begin perform public.pc360_record_follow_up(original,wrong);raise exception 'Wrong property';exception when check_violation then null;end;
 receipt:=public.pc360_record_follow_up(original,repair);
 if receipt is null or public.pc360_record_follow_up(original,repair) is distinct from receipt then raise exception 'Retry';end if;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 if exists(select 1 from public.pc360_follow_up_links(array[original])) then raise exception 'Outsider read';end if;
 perform set_config('request.jwt.claim.sub',engineer::text,true);
 if not exists(select 1 from public.pc360_follow_up_links(array[original]) l where l.link_id is null and l.repair is null and l.linked_at is not null)
 then raise exception 'Assignee status';end if;
 perform set_config('request.jwt.claim.sub',manager::text,true);
 if not exists(select 1 from public.pc360_follow_up_links(array[original]) l where l.link_id is null and l.repair=review_qa.repair)
 then raise exception 'Manager read';end if;
 perform set_config('request.jwt.claim.sub',office::text,true);
 perform public.pc360_record_follow_up(original,repair,receipt);
 if exists(select 1 from public.pc360_follow_up_links(array[original])) then raise exception 'Reverse failed';end if;
 reset role;
 if (select to_jsonb(j) from public.pc360_business_jobs j where id=original) is distinct from before_row then raise exception 'Record changed';end if;
 if not exists(select 1 from pc360_followup.links where id=receipt and reversed_by=office and linked_by=office) then raise exception 'Missing audit';end if;
end $qa$;
select 'PASS - access, evidence, property, link, retry, reversal, history' as outcome;
rollback;
