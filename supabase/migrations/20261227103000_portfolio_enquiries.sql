-- Commercial only. An enquiry has no subscription, service or messaging side effects.
create schema if not exists pc360_portfolios;
revoke all on schema pc360_portfolios from public, anon, authenticated;
grant usage on schema pc360_portfolios to anon, authenticated;
create table pc360_portfolios.enquiries (
  id uuid primary key,
  received timestamptz not null default now(),
  business text not null,
  contact text not null,
  email text not null,
  product text not null check (product in ('uk','cornwall','unsure')),
  properties integer not null check (properties between 100 and 9999999),
  sites integer not null check (sites between 1 and properties),
  source text not null,
  handled timestamptz
);
alter table pc360_portfolios.enquiries enable row level security;
revoke all on pc360_portfolios.enquiries from public,anon,authenticated,service_role;
create index enquiries_recent on pc360_portfolios.enquiries(received desc,id);
create index enquiries_by_email on pc360_portfolios.enquiries(email,received desc);
create function pc360_portfolios.submit(p_id uuid,p_business text,p_contact text,p_email text,p_product text,p_properties int,p_sites int,p_source text)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  company text:=btrim(p_business);
  person text:=btrim(p_contact);
  reply text:=lower(btrim(p_email));
  origin text:=case when p_source in ('youtube','tiktok','google_ads','qr_print') then p_source else 'website' end;
begin
  if p_id is null or (length(company) between 1 and 120 and company ~ '[^[:space:]]'
       and length(person) between 1 and 80 and person ~ '[^[:space:]]'
       and (company||person) !~ '[[:cntrl:]]'
       and length(reply) between 5 and 254 and reply ~ '^[^[:space:][:cntrl:]@]+@[^[:space:][:cntrl:]@]+\.[^[:space:][:cntrl:]@]+$'
       and p_product in ('uk','cornwall','unsure') and p_properties between 100 and 9999999
       and p_sites between 1 and p_properties) is not true then
    raise exception 'Check enquiry details' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('pc360-portfolio-enquiry',0));
  if exists(select from pc360_portfolios.enquiries where id=p_id) then
    return exists(select from pc360_portfolios.enquiries where id=p_id and business=company and contact=person
        and email=reply and product=p_product and properties=p_properties and sites=p_sites);
  end if;
  if (select count(*) from pc360_portfolios.enquiries where email=reply and received>now()-interval '1 hour')>=4
  or (select count(*) from pc360_portfolios.enquiries where received>now()-interval '10 minutes')>=100 then
    return false;
  end if;
  insert into pc360_portfolios.enquiries(id,business,contact,email,product,properties,sites,source)
    values(p_id,company,person,reply,p_product,p_properties,p_sites,origin);
  return true;
end $$;
create function public.pc360_portfolio_enquiry(p_id uuid,p_business text,p_contact text,p_email text,p_product text,p_properties int,p_sites int,p_source text)
returns boolean language sql security invoker set search_path='' as $$
  select pc360_portfolios.submit(p_id,p_business,p_contact,p_email,p_product,p_properties,p_sites,p_source)
$$;
revoke all on function pc360_portfolios.submit, public.pc360_portfolio_enquiry from public,anon,authenticated;
grant execute on function pc360_portfolios.submit, public.pc360_portfolio_enquiry to anon,authenticated;

create function pc360_portfolios.inbox(p_done uuid,p_history boolean,p_offset int)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
  if not exists(select from public.pc360_business_operators op join auth.users u on u.id=op.user_id
     where op.user_id=auth.uid() and u.email_confirmed_at is not null and u.deleted_at is null
       and (u.banned_until is null or u.banned_until<now())) then
    raise exception 'Operator required' using errcode='42501';
  end if;
  if p_done is not null then
    update pc360_portfolios.enquiries set handled=now() where id=p_done and handled is null;
  end if;
  return jsonb_build_object('pending',(select count(*) from pc360_portfolios.enquiries where handled is null),
     'rows',coalesce((select jsonb_agg(to_jsonb(x)) from (
       select * from pc360_portfolios.enquiries where (handled is not null)=p_history
       order by received desc,id limit 21 offset greatest(0,coalesce(p_offset,0))
     ) x),'[]'::jsonb));
end $$;
create function public.pc360_portfolio_inbox(p_done uuid default null,p_history boolean default false,p_offset int default 0)
returns jsonb language sql security invoker set search_path='' as $$
  select pc360_portfolios.inbox(p_done,p_history,p_offset)
$$;
revoke all on function pc360_portfolios.inbox, public.pc360_portfolio_inbox from public,anon,authenticated;
grant execute on function pc360_portfolios.inbox, public.pc360_portfolio_inbox to authenticated;
notify pgrst,'reload schema';
