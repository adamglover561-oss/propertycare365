-- First portfolio only. No account changes, charges, invitations or allowance changes.
-- Existing row policies and the per-property function still apply to every write.
create function public.pc360_register_estimate_locations(p_org uuid, p_expected jsonb, p_type text, p_locations jsonb)
returns integer language plpgsql security invoker set search_path = ''
as $body$
declare
 d jsonb; loc jsonb; qty jsonb; i integer := 0; n text; pc text; k text;
 seen text[] := array[]::text[]; fuel text; check_result jsonb;
begin
 if auth.uid() is null or not exists(select 1 from public.pc360_business_members m
   where m.org_id=p_org and m.user_id=auth.uid() and m.role='manager') then
    raise exception 'Manager access required' using errcode='42501';
 end if;
 if jsonb_typeof(p_locations) is distinct from 'array' or p_type is null or
    p_type not in ('rental','holiday_let','commercial','caravan','shared_facility') then
    raise exception 'Check the list and location type' using errcode='22023';
 end if;
 -- Serialise two simultaneous submissions, including a retry after a lost response.
 perform pg_advisory_xact_lock(hashtextextended('pc360-first-register:'||p_org::text,0));
 select selections into d from public.pc360_business_estimate_drafts where org_id=p_org;
 if d is null or d is distinct from p_expected or jsonb_array_length(d->'rows') is distinct from jsonb_array_length(p_locations)
    or jsonb_array_length(p_locations) not between 2 and 100 then
    raise exception 'Refresh your estimate and check every row' using errcode='22023';
 end if;
 if exists(select 1 from public.pc360_business_properties where org_id=p_org) then
    raise exception 'Check existing locations before adding more' using errcode='23505';
 end if;
 for loc in select value from jsonb_array_elements(p_locations) loop
  if jsonb_typeof(loc) is distinct from 'object' or jsonb_typeof(loc->'name') is distinct from 'string'
    or jsonb_typeof(loc->'postcode') is distinct from 'string' or (loc-'name'-'postcode')<>'{}'::jsonb then
    raise exception 'Check the location fields' using errcode='22023';
  end if;
  n:=btrim(regexp_replace(loc->>'name','[[:space:]]+',' ','g'));
  pc:=upper(btrim(loc->>'postcode'));
  if char_length(n) not between 1 and 150 or char_length(pc)>10 or pc ~ '[[:cntrl:]]' then
    raise exception 'Check row %',i+1 using errcode='22023';
  end if;
  k:=lower(n)||'|'||regexp_replace(pc,'[[:space:]]+','','g');
  if k=any(seen) then raise exception 'Duplicate row %',i+1 using errcode='22023'; end if;
  seen:=array_append(seen,k);
  qty:=d->'rows'->i;
  fuel:=case when (qty->>0)::int>0 and (qty->>1)::int+(qty->>2)::int=0 then 'gas'
             when (qty->>1)::int>0 and (qty->>0)::int+(qty->>2)::int=0 then 'lpg'
             when (qty->>2)::int>0 and (qty->>0)::int+(qty->>1)::int=0 then 'oil'
             else 'unknown' end;
  perform public.pc360_add_property_with_appliances(p_org,n,p_type,fuel,pc,
    (qty->>0)::int,(qty->>1)::int,(qty->>2)::int,(qty->>3)::int);
  i:=i+1;
 end loop;
 check_result:=public.pc360_check_membership_estimate(p_org);
 if (check_result->>'portfolio_counts_match') is distinct from 'true' or
   (d->>'service'='true' and (check_result->>'appliances')::int=0) or
   d is distinct from (select selections from public.pc360_business_estimate_drafts where org_id=p_org)
 then raise exception 'Estimate changed or incomplete' using errcode='22023'; end if;
 return i;
end;
$body$;
revoke all on function public.pc360_register_estimate_locations(uuid,jsonb,text,jsonb) from public,anon;
grant execute on function public.pc360_register_estimate_locations(uuid,jsonb,text,jsonb) to authenticated;
