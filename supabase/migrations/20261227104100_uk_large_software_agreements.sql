-- Larger UK portfolios have a manually verified, time-limited agreement.
-- No web role can create, extend or revoke an agreement, or grant itself units.
-- Existing UK and Cornwall Stripe eligibility remains authoritative elsewhere.
create table pc360_portfolios.agreements (
 org_id uuid primary key references pc360_launch.software_orgs(org_id) on delete cascade,
 units int not null check(units between 101 and 2000),
 agreement_ref text not null unique check(length(btrim(agreement_ref)) between 4 and 100),
 accepted_at timestamptz not null,
 payment_checked_at timestamptz not null,
 paid_until timestamptz not null,
 revoked_at timestamptz,
 check (paid_until>payment_checked_at and paid_until>accepted_at)
);
create table pc360_portfolios.allocations (
 org_id uuid not null references pc360_portfolios.agreements(org_id) on delete cascade,
 property_id uuid not null,
 primary key(org_id,property_id),
 foreign key(org_id,property_id) references public.pc360_business_properties(org_id,id) on delete cascade
);
alter table pc360_portfolios.agreements enable row level security;
alter table pc360_portfolios.allocations enable row level security;
revoke all on pc360_portfolios.agreements,pc360_portfolios.allocations from public,anon,authenticated,service_role;
create policy private_only on pc360_portfolios.enquiries as restrictive for all to public using(false) with check(false);
create policy private_only on pc360_portfolios.agreements as restrictive for all to public using(false) with check(false);
create policy private_only on pc360_portfolios.allocations as restrictive for all to public using(false) with check(false);

-- Provision from the DB console only after individually agreeing scope and verifying payment.
-- Do not convert an active plan or reuse an existing portfolio.
create function pc360_portfolios.provision(o uuid,n int,reference text,accepted timestamptz,checked timestamptz,until_date timestamptz)
returns void language plpgsql security invoker set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended('pc360-first-register:'||o::text,0));
 perform 1 from public.pc360_business_orgs where id=o for update;
 if not found or not pc360_launch.software_mode(o)
    or accepted>now() or checked>now() or until_date<=now()
    or not exists(select 1 from pc360_launch.software_orgs s where s.org_id=o and pc360_guest.valid_manager(o,s.selected_by))
    or exists(select from public.pc360_business_properties where org_id=o)
    or exists(select from public.pc360_business_checkout_attempts where org_id=o)
    or exists(select from public.pc360_business_billing_accounts where org_id=o)
    or exists(select from pc360_guest.sites where org=o) then
    raise exception 'A new UK software business with a verified manager and current agreement is required';
 end if;
 insert into pc360_portfolios.agreements(org_id,units,agreement_ref,accepted_at,payment_checked_at,paid_until)
 values (o,n,btrim(reference),accepted,checked,until_date);
end $$;
create function pc360_portfolios.capacity(o uuid) returns int
language sql stable security invoker set search_path='' as $$
 select case when revoked_at is null and paid_until>now() and accepted_at<=now() and payment_checked_at<=now()
        then units else 0 end from pc360_portfolios.agreements where org_id=o
$$;
revoke all on function pc360_portfolios.provision,pc360_portfolios.capacity from public,anon,authenticated,service_role;

-- Import a single complete spreadsheet column in one transaction, with a stable ordinal.
-- Identical retries reuse the existing locations. Changed retries never overwrite data.
create function pc360_portfolios.register_units(p_org uuid,p_type text,p_locations jsonb)
returns int language plpgsql security definer set search_path='' as $$
declare n int; saved int;
begin
 if auth.uid() is null or not pc360_guest.valid_manager(p_org,auth.uid()) then
    raise exception 'Manager required' using errcode='42501';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('pc360-first-register:'||p_org::text,0));
 perform 1 from pc360_portfolios.agreements where org_id=p_org for update;
 n:=pc360_portfolios.capacity(p_org);
 if coalesce(n,0)<101 then raise exception 'Active agreement required' using errcode='42501';end if;
 if p_type is null or p_type not in ('holiday_let','rental','caravan','commercial','shared_facility')
    or jsonb_typeof(p_locations) is distinct from 'array' then
    raise exception 'Check the unit list' using errcode='22023';
 end if;
 if jsonb_array_length(p_locations)<>n or exists (
    select 1 from jsonb_array_elements(p_locations) r
    where jsonb_typeof(r->'name') is distinct from 'string' or length(btrim(r->>'name')) not between 1 and 55
     or r->>'name' ~ '[[:cntrl:]]' or r->>'name' !~ '[^[:space:]]' or r->>'postcode' is distinct from ''
    ) or (select count(distinct lower(regexp_replace(btrim(r->>'name'),'[[:space:]]+',' ','g')))
          from jsonb_array_elements(p_locations) r)<>n then
    raise exception 'Check the agreed count and use unique public names of up to 55 characters' using errcode='22023';
 end if;
 if exists(select from public.pc360_business_properties where org_id=p_org) then
   if (select count(*) from pc360_portfolios.allocations where org_id=p_org)=n and
      (select count(*) from public.pc360_business_properties where org_id=p_org)=n and
      not exists(select btrim(r->>'name') from jsonb_array_elements(p_locations) r except
        select p.name from public.pc360_business_properties p join pc360_portfolios.allocations a
          on a.org_id=p.org_id and a.property_id=p.id where p.org_id=p_org and p.property_type=p_type) then
     return n;
   end if;
   raise exception 'Refresh to check the existing units' using errcode='23505';
 end if;
 with created as (
  insert into public.pc360_business_properties(org_id,name,property_type,fuel,postcode)
   select p_org,btrim(r->>'name'),p_type,'unknown','' from jsonb_array_elements(p_locations) r returning org_id,id
 )
 insert into pc360_portfolios.allocations(org_id,property_id) select org_id,id from created;
 get diagnostics saved=row_count;
 if saved<>n then raise exception 'Incomplete registration';end if;
 return saved;
end $$;
create function public.pc360_large_software_register(p_org uuid,p_type text,p_locations jsonb)
returns int language sql security invoker set search_path='' as $$
 select pc360_portfolios.register_units(p_org,p_type,p_locations)
$$;
revoke all on function pc360_portfolios.register_units,public.pc360_large_software_register from public,anon,authenticated;
grant execute on function pc360_portfolios.register_units,public.pc360_large_software_register to authenticated;


CREATE OR REPLACE FUNCTION pc360_launch.software_status(p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare flagged boolean; props uuid[]:=array[]::uuid[];
begin
 if auth.uid() is null or not pc360_guest.valid_manager(p_org,auth.uid()) then
  raise exception 'Manager access required' using errcode='42501';
 end if;
 flagged:=pc360_launch.software_mode(p_org);
 if flagged and exists(select from pc360_portfolios.agreements where org_id=p_org) then
   if pc360_portfolios.capacity(p_org)>0 then
     select coalesce(array_agg(property_id order by property_id),array[]::uuid[]) into props
       from pc360_portfolios.allocations where org_id=p_org;
   end if;
   return jsonb_build_object('software_only',true,'agreement_units',
     (select units from pc360_portfolios.agreements where org_id=p_org),
     'agreement_active',pc360_portfolios.capacity(p_org)>0,
     'paid',cardinality(props)>0,'covered_properties',props,'qr_access',cardinality(props)>0);
 end if;
 props:=pc360_launch.paid_qr_properties(p_org);
 return jsonb_build_object('software_only',flagged,'paid',flagged and cardinality(props)>0,
   'covered_properties',case when flagged then props else array[]::uuid[] end,
   'qr_access',not pc360_launch.qr_requires_payment(p_org) or cardinality(props)>0);
end $function$
;

CREATE OR REPLACE FUNCTION pc360_guest.manage(o uuid, op text, b jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s pc360_guest.sites%rowtype; rec pc360_guest.reports%rowtype; who uuid:=auth.uid(); j uuid; units jsonb; v text;
begin
 perform pc360_self_service.verified_email();
 perform 1 from public.pc360_business_members where org_id=o and user_id=who and role='manager' for share;
 if not found or who is null or not pc360_guest.valid_manager(o,who) then raise exception 'Manager required' using errcode='42501';end if;
 if op='sites' then
   return coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'name',a.label,'token',a.token,'mine',a.manager=who,'ready',pc360_guest.valid_manager(a.org,a.manager),'active',a.enabled,'version',a.revision,
    'units',coalesce((select jsonb_agg(jsonb_build_object('property',u.property,'name',u.label) order by u.label) from pc360_guest.units u where u.site=a.id),'[]'::jsonb)) order by a.label) from pc360_guest.sites a where a.org=o),'[]'::jsonb);
 elsif op='save' then
   units:=b->'units'; v:=btrim(b->>'name');
   if units is null or jsonb_typeof(units)<>'array' or jsonb_array_length(units) not between 1 and coalesce(pc360_portfolios.capacity(o),500)
      or v is null or length(v) not between 2 and 65 or v ~ '[[:cntrl:]]' then raise exception 'Check label or locations';end if;
   if b->>'notifyMe' is distinct from 'true' then raise exception 'Accept alerts'; end if;
   if b->>'id' is null then
     insert into pc360_guest.sites(org,label,manager) values(o,v,who) returning * into s;
   else
     update pc360_guest.sites set label=v,manager=who,revision=revision+1 where org=o and id=(b->>'id')::uuid and revision=(b->>'version')::int returning * into s;
     if not found then raise exception 'Refresh settings';end if;
   end if;
   -- Preserve stable selection IDs for unchanged public labels only.
   delete from pc360_guest.units a where a.site=s.id and not exists(
    select 1 from jsonb_to_recordset(units) x(property uuid,name text) where x.property=a.property and btrim(x.name)=a.label);
   insert into pc360_guest.units(site,org,property,label)
    select s.id,o,p.id,btrim(x.name) from jsonb_to_recordset(units) x(property uuid,name text)
    join public.pc360_business_properties p on p.id=x.property and p.org_id=o
    where x.name !~ '[[:cntrl:]]' on conflict(site,property) do nothing;
   if (select count(*) from pc360_guest.units where site=s.id)<>jsonb_array_length(units) then raise exception 'Invalid locations';end if;
   return to_jsonb(s.id);
 elsif op in ('pause','resume','rotate') then
   update pc360_guest.sites set revision=revision+1, enabled=case when op='rotate' then enabled else op='resume' end,
    token=case when op='rotate' then gen_random_uuid() else token end
    where org=o and id=(b->>'id')::uuid and revision=(b->>'version')::int returning * into s;
   if not found then raise exception 'Refresh settings';end if;
   return to_jsonb(s.id);
 elsif op='count' then
   return (select count(*)::text::jsonb from pc360_guest.reports where org=o and state='new');
 elsif op='inbox' then
   return coalesce((select jsonb_agg(to_jsonb(x)) from (
     select a.id,upper(left(a.id::text,8)) ref,z.label as site,a.property,a.unit_label as unit,a.issue,a.impact,a.state,a.created,
      a.job,a.photo is not null as picture from pc360_guest.reports a join pc360_guest.sites z on z.id=a.site
      where a.org=o and (a.state in ('new','internal'))=coalesce((b->>'open')::boolean,true)
      order by (a.state='new') desc,(a.impact<>'routine') desc,a.created desc,a.id
      limit 50 offset least(100000,greatest(0,coalesce((b->>'offset')::int,0)))
     ) x),'[]'::jsonb);
 elsif op='photo' then
   return (select to_jsonb(replace(encode(photo,'base64'),chr(10),'')) from pc360_guest.reports where org=o and id=(b->>'id')::uuid);
 elsif op in ('internal','dismissed','resolved','forwarded') then
   select * into rec from pc360_guest.reports where org=o and id=(b->>'id')::uuid for update;
   if not found then raise exception 'Report not found';end if;
   if rec.state=op then return jsonb_build_object('state',rec.state,'job',rec.job);end if;
   if rec.state not in ('new','internal') or rec.state is distinct from b->>'previous' then raise exception 'Already handled';end if;
   if op='forwarded' then
     -- Keep the guest-supplied key separate from the private job ID.
     perform pg_advisory_xact_lock(hashtextextended(rec.property::text,0));
     if exists(select 1 from public.pc360_business_jobs a where a.org_id=o and a.property_id=rec.property
       and a.status not in ('Completed','Cancelled') and lower(regexp_replace(btrim(a.issue),'[[:space:]]+',' ','g'))=lower(regexp_replace(rec.issue,'[[:space:]]+',' ','g')) and a.reported_impact=rec.impact)
       then raise exception 'Matching job open';end if;
     j:=public.pc360_ss_report_fault_once(gen_random_uuid(),rec.property,rec.issue,rec.impact,o,null,null,null,
       'Guest report '||upper(left(rec.id::text,8))||' approved by manager');
     if j is null then raise exception 'Unconfirmed';end if;
   end if;
   update pc360_guest.reports set state=op,job=j,decided=now(),actor=who where id=rec.id;
   return jsonb_build_object('state',op,'job',j);
 end if;
 raise exception 'Invalid action';
end $function$
;

CREATE OR REPLACE FUNCTION pc360_guest.directory(t uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select jsonb_build_object('name',s.label,'units',coalesce((
  select jsonb_agg(jsonb_build_object('id',u.id,'name',u.label) order by u.label)
  from pc360_guest.units u join public.pc360_business_properties p on p.id=u.property and p.org_id=u.org
  where u.site=s.id),'[]'::jsonb))
 from pc360_guest.sites s where s.token=t and s.enabled and pc360_guest.valid_manager(s.org,s.manager)
 and case when pc360_portfolios.capacity(s.org) is not null then
   pc360_portfolios.capacity(s.org)>0 and not exists (
    select 1 from pc360_guest.units u where u.site=s.id and not exists(
      select from pc360_portfolios.allocations a where a.org_id=s.org and a.property_id=u.property))
   else (not pc360_launch.qr_requires_payment(s.org) or
     (cardinality(pc360_launch.paid_qr_properties(s.org))>0 and not exists(
      select 1 from pc360_guest.units u where u.site=s.id and not(u.property=any(pc360_launch.paid_qr_properties(s.org)))
     ))) end
$function$
;

do $patch$
declare src text:=pg_get_functiondef('pc360_launch.software_guard()'::regprocedure);
 needle text:='perform 1 from public.pc360_business_orgs where id=o for key share;';
begin
 if strpos(src,needle)=0 or strpos(src,'pc360_portfolios.capacity')>0 then raise exception 'Review the current software guard';end if;
 execute replace(src,needle,needle||$guard$
 if pc360_portfolios.capacity(o) is not null then
   if tg_table_schema<>'pc360_guest' then
      raise exception 'Managed software agreement. Contact support for changes.' using errcode='42501';
   end if;
   if tg_table_name='sites' then
     if not new.enabled then return new; end if;
     if pc360_portfolios.capacity(o)>0 and exists(select from pc360_portfolios.allocations where org_id=o)
       and not exists(select from pc360_guest.units u where u.site=new.id and not exists(
         select from pc360_portfolios.allocations a where a.org_id=o and a.property_id=u.property))
       then return new;end if;
   elsif pc360_portfolios.capacity(o)>0 and exists(
     select from pc360_portfolios.allocations a where a.org_id=o and a.property_id=new.property)
       then return new;
   end if;
   raise exception 'Active coverage required for this location' using errcode='42501';
 end if;
$guard$);
end $patch$;

notify pgrst,'reload schema';
