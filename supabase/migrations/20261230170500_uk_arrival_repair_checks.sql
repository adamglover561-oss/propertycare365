-- Separate UK software route. Keep shared guest manager and Cornwall RPCs intact.
-- No guest, reservation or contact details. One editable deadline per property.
create table pc360_guest.next_arrivals (
  org uuid not null,
  property uuid primary key,
  arrival_at timestamptz,
  revision uuid not null default gen_random_uuid(),
  foreign key (org,property) references public.pc360_business_properties(org_id,id) on delete cascade
);
-- Only an explicit check creates this record. Older resolutions stay unlabelled.
-- The original report retains the manager (actor) and server decision time.
create table pc360_guest.repair_checks (
  report_id uuid primary key references pc360_guest.reports(id) on delete cascade,
  arrival_at timestamptz
);
alter table pc360_guest.next_arrivals enable row level security;
alter table pc360_guest.repair_checks enable row level security;
revoke all on pc360_guest.next_arrivals,pc360_guest.repair_checks from public, anon, authenticated;

create function pc360_guest.uk_repairs(o uuid, op text, b jsonb)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare
  who uuid := auth.uid();
  r pc360_guest.reports%rowtype;
  plan pc360_guest.next_arrivals%rowtype;
  step_version integer;
  deadline timestamptz;
  wall_time timestamp;
  changed_at timestamptz;
  remaining integer;
  items jsonb;
begin
  perform pc360_self_service.verified_email();
  perform 1 from public.pc360_business_members where org_id=o and user_id=who and role='manager' for share;
  if not found or who is null or pc360_guest.valid_manager(o,who) is not true
     or pc360_launch.software_mode(o) is not true then
    raise exception 'Manager required' using errcode='42501';
  end if;
  if op='summary' then
    return (select jsonb_build_object('open',count(*),'urgent',count(*) filter(where impact<>'routine'))
      from pc360_guest.reports where org=o and state in ('new','internal'));
  elsif op='inbox' then
    -- Same pagination, visibility and report fields as the shared inbox.
    items := pc360_guest.manage(o,'inbox',b);
    return coalesce((select jsonb_agg(t.item || jsonb_build_object(
      'arrival',case when q.state='resolved' then c.arrival_at
                     when q.state in ('new','internal') and d.arrival_at>=q.created then d.arrival_at end,
      'revision',case when q.state in ('new','internal') then d.revision end,
      'checked',case when c.report_id is not null and q.state='resolved' then q.decided end,
      'checkedByMe',case when c.report_id is not null then q.actor=who end
    ) order by t.ord)
      from jsonb_array_elements(items) with ordinality as t(item,ord)
      join pc360_guest.reports q on q.id=(t.item->>'id')::uuid and q.org=o
      left join pc360_guest.next_arrivals d on d.property=q.property and d.org=o
      left join pc360_guest.repair_checks c on c.report_id=q.id),'[]'::jsonb);
  end if;
  if op is null or op not in ('arrival','confirm_repair') then raise exception 'Invalid action'; end if;

  select * into r from pc360_guest.reports where id=(b->>'id')::uuid and org=o for update;
  if not found or r.state not in ('new','internal') or r.state is distinct from b->>'previous' then
    raise exception 'Already handled';
  end if;
  if (r.property=any(pc360_launch.entitled_qr_properties(o))) is not true and
     not (coalesce(pc360_portfolios.capacity(o),0)>0 and exists(
       select from pc360_portfolios.allocations z where z.org_id=o and z.property_id=r.property)) then
    raise exception 'Active software required' using errcode='42501';
  end if;
  -- Serialise two managers changing different reports for the same unit, even on first save.
  perform 1 from public.pc360_business_properties where org_id=o and id=r.property for no key update;
  if not found then raise exception 'Already handled'; end if;
  select * into plan from pc360_guest.next_arrivals where property=r.property and org=o for update;
  select version into step_version from pc360_guest.handover where report_id=r.id for share;
  if (b->>'revision') is distinct from plan.revision::text or
     (b->>'version') is distinct from coalesce(step_version,0)::text then
    raise exception 'Already handled';
  end if;
  if op='arrival' then
    if b->>'at' is null then raise exception 'Check arrival time'; end if;
    if b->>'at' <> '' then
      if b->>'at' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$' then raise exception 'Check arrival time'; end if;
      wall_time := (b->>'at')::timestamp;
      deadline := wall_time at time zone 'Europe/London';
      if to_char(deadline at time zone 'Europe/London','YYYY-MM-DD"T"HH24:MI') <> b->>'at'
        or (deadline-interval '1 hour') at time zone 'Europe/London'=wall_time
        or deadline<=clock_timestamp() then raise exception 'Check arrival time'; end if;
    end if;
    insert into pc360_guest.next_arrivals(org,property,arrival_at) values(o,r.property,deadline)
      on conflict(property) do update set arrival_at=excluded.arrival_at,revision=excluded.revision;
    return jsonb_build_object('saved',true);
  end if;

  if (b->'verified') is distinct from 'true'::jsonb then raise exception 'Check repair first'; end if;
  changed_at:=clock_timestamp();
  update pc360_guest.reports set state='resolved',actor=who,decided=changed_at where id=r.id and org=o;
  if plan.arrival_at>=r.created then deadline:=plan.arrival_at; end if;
  insert into pc360_guest.repair_checks(report_id,arrival_at) values(r.id,deadline);
  select count(*) into remaining from pc360_guest.reports
    where org=o and property=r.property and state in ('new','internal');
  return jsonb_build_object('state','resolved','checked',changed_at,'remaining',remaining,'arrival',deadline);
end
$fn$;
revoke all on function pc360_guest.uk_repairs(uuid,text,jsonb) from public,anon;
grant execute on function pc360_guest.uk_repairs(uuid,text,jsonb) to authenticated;

create function public.pc360_uk_repairs(o uuid, op text, b jsonb)
returns jsonb language sql security invoker set search_path=''
as $fn$select pc360_guest.uk_repairs(o,op,b)$fn$;
revoke all on function public.pc360_uk_repairs(uuid,text,jsonb) from public,anon;
grant execute on function public.pc360_uk_repairs(uuid,text,jsonb) to authenticated;
