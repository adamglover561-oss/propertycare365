-- Rollback-only fixture. No messages, customer accounts or billing calls.
begin;
-- INSTALL
insert into auth.users(id,email,email_confirmed_at)
 values ('8c19f291-7fa5-42d7-ba47-bb05ace7e288','owner-test@example.invalid',now());
insert into public.pc360_business_operators(user_id) values ('8c19f291-7fa5-42d7-ba47-bb05ace7e288');
set local role anon;
do $$
declare k uuid:=gen_random_uuid();
begin
  if has_table_privilege('anon','pc360_portfolios.enquiries','select') or has_table_privilege('authenticated','pc360_portfolios.enquiries','insert') then raise exception 'Table accessible';end if;
  begin perform public.pc360_portfolio_inbox(); raise exception 'Anon read'; exception when insufficient_privilege then null;end;
  if not public.pc360_portfolio_enquiry(k,'Synthetic park','Test','park@example.invalid','uk',1500,2,'youtube') or
     not public.pc360_portfolio_enquiry(k,'Synthetic park','Test','park@example.invalid','uk',1500,2,'youtube') then raise exception 'Retry failed';end if;
  if public.pc360_portfolio_enquiry(k,'Different park','Test','park@example.invalid','uk',1500,2,'youtube') then raise exception 'ID collision';end if;
  perform public.pc360_portfolio_enquiry(gen_random_uuid(),'Local','Test','park@example.invalid','cornwall',100,1,'tiktok');
  perform public.pc360_portfolio_enquiry(gen_random_uuid(),'Other','Test','park@example.invalid','unsure',101,1,'untrusted');
  perform public.pc360_portfolio_enquiry(gen_random_uuid(),'Fourth','Test','park@example.invalid','uk',1001,1,'website');
  if public.pc360_portfolio_enquiry(gen_random_uuid(),'Fifth','Test','park@example.invalid','uk',1001,1,'website') then raise exception 'Rate cap';end if;
  begin perform public.pc360_portfolio_enquiry(gen_random_uuid(),'A','Test','test@example.invalid','uk',99,1,'');raise exception 'Small';exception when invalid_parameter_value then null;end;
  begin perform public.pc360_portfolio_enquiry(gen_random_uuid(),'A','Test','email','uk',105,1,'');raise exception 'Email';exception when invalid_parameter_value then null;end;
end $$;
set local role authenticated;
do $$ begin
 begin perform public.pc360_portfolio_inbox();raise exception 'Customer read'; exception when insufficient_privilege then null;end;
end $$;
set local request.jwt.claim.sub='8c19f291-7fa5-42d7-ba47-bb05ace7e288';
do $$ declare k uuid; v jsonb;begin
 v:=public.pc360_portfolio_inbox();
 if (select count(*) from jsonb_array_elements(v->'rows') r where r->>'email'='park@example.invalid')<>4 then raise exception 'Wrong inbox';end if;
 select (r->>'id')::uuid into strict k from jsonb_array_elements(v->'rows') r where r->>'business'='Synthetic park' and r->>'source'='youtube';
 if (public.pc360_portfolio_inbox(k)->>'pending')::int<>(v->>'pending')::int-1 then raise exception 'Handled';end if;
 if not exists(select from jsonb_array_elements(public.pc360_portfolio_inbox(null,true)->'rows') r where r->>'id'=k::text) then raise exception 'History';end if;
end $$;
select 'enquiry validation, deduplication, throttle, access, owner inbox and history passed' as result;
rollback;
