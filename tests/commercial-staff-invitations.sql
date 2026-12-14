-- psql -v org_id=... -v manager_id=... -v staff_id=... -v other_id=... -v staff_email=...
-- Use dedicated verified test identities, a QA company and an invitee with no active sites.
-- All fixtures and outbox changes are rolled back.
\set ON_ERROR_STOP on
begin;
select set_config('qa.staff', :'staff_id',true),set_config('qa.other', :'other_id',true),set_config('qa.manager', :'manager_id',true);

select set_config('qa.org',:'org_id',true);
select set_config('qa.mail',:'staff_email',true);
insert into public.pc360_business_properties (org_id,name,property_type,fuel) select :'org_id','QA BATCH ROLLBACK '||lpad(n::text,2,'0'),'rental','gas' from generate_series(1,50) as t(n);
select set_config('qa.ids',(select array_agg(id order by id)::text from public.pc360_business_properties where org_id=:'org_id' and name like 'QA BATCH ROLLBACK %'),true);
set local role authenticated;select set_config('request.jwt.claims',json_build_object('sub',current_setting('qa.manager'),'role','authenticated')::text,true);
do $t$
declare org uuid:=current_setting('qa.org')::uuid; mail text:=current_setting('qa.mail'); properties uuid[]:=current_setting('qa.ids')::uuid[]; r jsonb; d jsonb;
begin
  r:=public.pc360_ss_team_invite(org,mail,properties);
  if r->>'added'<>'50' or r->>'skipped'<>'0' then raise exception 'count';end if;
  perform set_config('qa.batch',r->>'batch',true);
  r:=public.pc360_ss_team_invite(org,upper(mail),properties);
  if r->>'added'<>'0' or r->>'batch' is distinct from current_setting('qa.batch') then raise exception 'duplicates';end if;
  begin perform public.pc360_ss_team_invite(org,mail,array[properties[1],gen_random_uuid()]);raise exception 'unknown site';exception when insufficient_privilege then null;end;
  begin perform public.pc360_ss_team_invite(org,mail,array_fill(properties[1],array[101]));raise exception 'oversize';exception when invalid_parameter_value then null;end;
  d:=public.pc360_ss_team_directory(org);
  if (select count(*) from jsonb_array_elements(d) v where v->>'status'='Pending' and v->>'email'=mail)<>50 then raise exception 'directory';end if;
  perform public.pc360_ss_team_revoke(org,mail,array[current_setting('qa.batch')::uuid]);
end $t$;
reset role;
do $t$ begin
  if (select count(*) from pc360_notify.outbox q join pc360_self_service.invites i on i.id=q.event_id where i.invite_group=current_setting('qa.batch')::uuid)<>1 then raise exception 'queue duplicate';end if;
end $t$;
with fake as (update pc360_notify.outbox set lease=gen_random_uuid(),state='processing' where event_id=current_setting('qa.batch')::uuid and org_id=current_setting('qa.org')::uuid and kind='invitation' returning id,lease)
 select set_config('qa.event',id::text,true),set_config('qa.lease',lease::text,true) from fake;
set local role service_role;
do $t$ declare d jsonb;begin
 d:=public.pc360_prod_invite_labels(current_setting('qa.event')::uuid,current_setting('qa.lease')::uuid);
 if jsonb_array_length(d->'sites') is distinct from 49 or nullif(d->>'company','') is null then raise exception 'wrong message';end if;
end $t$;
reset role;
set local role authenticated;select set_config('request.jwt.claims',json_build_object('sub',current_setting('qa.other'),'role','authenticated')::text,true);
do $t$ begin
 begin perform public.pc360_ss_team_accept(current_setting('qa.batch')::uuid);raise exception 'wrong email';exception when insufficient_privilege then null;end;
 begin perform public.pc360_ss_team_directory(current_setting('qa.org')::uuid);raise exception 'staff directory exposed';exception when insufficient_privilege then null;end;
 begin perform public.pc360_prod_invite_labels(current_setting('qa.event')::uuid,current_setting('qa.lease')::uuid);raise exception 'mail access';exception when insufficient_privilege then null;end;
end $t$;
set local role authenticated;select set_config('request.jwt.claims',json_build_object('sub',current_setting('qa.staff'),'role','authenticated')::text,true);
do $t$ declare d jsonb; n int;begin
 d:=public.pc360_ss_team_pending();
 if jsonb_array_length(d)<>1 or jsonb_array_length(d->0->'properties')<>49 then raise exception 'inbox';end if;
 n:=public.pc360_ss_team_accept(current_setting('qa.batch')::uuid);
 if n<>49 or (select count(*) from public.pc360_ss_my_locations())<>49 then raise exception 'grant';end if;
 begin perform public.pc360_ss_team_accept(current_setting('qa.batch')::uuid);raise exception 'double acceptance';exception when insufficient_privilege then null;end;
 begin perform public.pc360_ss_team_invite(current_setting('qa.org')::uuid,current_setting('qa.mail'),current_setting('qa.ids')::uuid[]);raise exception 'unauthorised manager';exception when insufficient_privilege then null;end;
end $t$;
set local role authenticated;select set_config('request.jwt.claims',json_build_object('sub',current_setting('qa.manager'),'role','authenticated')::text,true);
do $t$
declare org uuid:=current_setting('qa.org')::uuid; mail text:=current_setting('qa.mail'); d jsonb; ids uuid[]; old uuid;
begin
 d:=public.pc360_ss_team_directory(org);
 select array_agg((v->>'id')::uuid) into ids from jsonb_array_elements(d) v where v->>'status'='Active' and v->>'email'=mail;
 if cardinality(ids)<>49 or public.pc360_ss_team_revoke(org,mail,ids)<>49 then raise exception 'bulk revoke';end if;
 old:=public.pc360_ss_make_invite((current_setting('qa.ids')::uuid[])[1],mail);
 perform set_config('qa.legacy',old::text,true);
end $t$;
set local role authenticated;select set_config('request.jwt.claims',json_build_object('sub',current_setting('qa.staff'),'role','authenticated')::text,true);
do $t$ begin
 if exists(select 1 from public.pc360_ss_my_locations()) then raise exception 'revocation';end if;
 if public.pc360_ss_team_accept(current_setting('qa.legacy')::uuid)<>1 then raise exception 'legacy';end if;
end $t$;
select 'PASS 50 sites, 1 message, 49 accepted, remove all, legacy, permissions' as result;
rollback;
