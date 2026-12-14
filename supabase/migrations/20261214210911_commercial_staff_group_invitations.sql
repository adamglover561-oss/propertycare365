-- A group is a single invite link and email. Every site retains a separate grant.
alter table pc360_self_service.invites add column invite_group uuid;
create index pc360_team_group_idx on pc360_self_service.invites ((coalesce(invite_group,id)));
create index pc360_team_pending_idx on pc360_self_service.invites(email,expires_at) where accepted_by is null and revoked_at is null;
create or replace trigger pc360_prod_invite_notify after insert on pc360_self_service.invites
 for each row when (new.invite_group is null or new.invite_group=new.id)
 execute function pc360_notify.enqueue();

create function pc360_self_service.team_invite(p_org uuid,p_email text,p_properties uuid[])
returns jsonb language plpgsql security definer set search_path='' as $body$
declare
  addr text:=lower(btrim(p_email)); sites uuid[]; property uuid;
  fresh uuid[]:='{}'; batch uuid:=gen_random_uuid(); existing uuid[]; pending uuid;
begin
 perform pc360_self_service.verified_email();
 if addr is null or length(addr)>254 or addr !~ '^[^[:space:]@,;<>]+@[^[:space:]@,;<>]+\.[^[:space:]@,;<>]+$' then
   raise exception 'Invalid staff email' using errcode='22023';
 end if;
 if p_properties is null or cardinality(p_properties) not between 1 and 100 or array_ndims(p_properties)<>1 or array_position(p_properties,null) is not null then
   raise exception 'Select 1 to 100 properties' using errcode='22023';
 end if;
 perform 1 from public.pc360_business_members m where m.org_id=p_org and m.user_id=auth.uid() and m.role='manager' for share;
 if not found then raise exception 'Manager required' using errcode='42501'; end if;
 select array_agg(distinct x order by x) into sites from unnest(p_properties) as u(x);
 perform 1 from public.pc360_business_properties p where p.org_id=p_org and p.id=any(sites) order by p.id for key share;
 if (select count(*) from public.pc360_business_properties p where p.org_id=p_org and p.id=any(sites))<>cardinality(sites) then
   raise exception 'Check the selected properties' using errcode='42501';
 end if;
 -- Share the single-invite lock in deterministic order, including old clients.
 foreach property in array sites loop
   perform pg_advisory_xact_lock(hashtextextended(property::text||':'||addr,0));
   select case when i.accepted_by is null then coalesce(i.invite_group,i.id) end into pending
   from pc360_self_service.invites i where i.property_id=property and i.org_id=p_org and i.email=addr
     and i.revoked_at is null and (i.accepted_by is not null or i.expires_at>now()) limit 1 for update;
   if not found then fresh:=array_append(fresh,property);
   elsif pending is not null then existing:=array_append(existing,pending);
   end if;
 end loop;
 if cardinality(fresh)>0 then
   insert into pc360_self_service.invites(id,org_id,property_id,email,invite_group)
     select case when pos=1 then batch else gen_random_uuid() end,p_org,site,addr,batch
     from unnest(fresh) with ordinality as u(site,pos);
 else
   batch:=null;
   -- Only return a previous link when its pending scope exactly matches.
   if cardinality(existing)=cardinality(sites) and (select count(distinct g) from unnest(existing) g)=1
    and (select count(*) from pc360_self_service.invites i where coalesce(i.invite_group,i.id)=existing[1] and i.org_id=p_org and i.email=addr and i.revoked_at is null and i.accepted_by is null and i.expires_at>now())=cardinality(sites) then batch:=existing[1]; end if;
 end if;
 return jsonb_build_object('batch',batch,'added',cardinality(fresh),'skipped',cardinality(sites)-cardinality(fresh));
end $body$;

create function pc360_self_service.team_directory(p_org uuid)
returns jsonb language plpgsql security definer set search_path='' as $body$
begin
 perform pc360_self_service.verified_email();
 if not exists(select 1 from public.pc360_business_members where org_id=p_org and user_id=auth.uid() and role='manager') then
  raise exception 'Manager required' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(jsonb_build_object(
  'id',i.id,'email',i.email,'property',i.property_id,'name',p.name,'expires',i.expires_at,
  'status',case when i.revoked_at is not null then 'Revoked' when i.accepted_by is not null then 'Active' when i.expires_at<=now() then 'Expired' else 'Pending' end
  ) order by i.email,p.name,i.created_at desc),'[]'::jsonb)
  from pc360_self_service.invites i join public.pc360_business_properties p on p.org_id=i.org_id and p.id=i.property_id where i.org_id=p_org);
end $body$;

create function pc360_self_service.team_pending()
returns jsonb language sql stable security definer set search_path='' as $body$
 select coalesce(jsonb_agg(jsonb_build_object('batch',d.batch,'company',d.company,'properties',d.sites,'expires',d.expires) order by d.expires),'[]'::jsonb)
 from (select coalesce(i.invite_group,i.id) batch, o.name company, min(i.expires_at) expires,
              jsonb_agg(p.name order by p.name,p.id) sites
       from pc360_self_service.invites i join public.pc360_business_orgs o on o.id=i.org_id
       join public.pc360_business_properties p on p.id=i.property_id and p.org_id=i.org_id
       where i.email=(select pc360_self_service.verified_email()) and i.revoked_at is null and i.accepted_by is null and i.expires_at>now()
       group by i.org_id,o.name,coalesce(i.invite_group,i.id)) d
$body$;

create function pc360_self_service.team_accept(p_batch uuid)
returns integer language plpgsql security definer set search_path='' as $body$
declare addr text:=pc360_self_service.verified_email(); total integer;
begin
 update pc360_self_service.invites i set accepted_by=auth.uid()
 where coalesce(i.invite_group,i.id)=p_batch and i.email=addr and i.revoked_at is null and i.accepted_by is null and i.expires_at>now();
 get diagnostics total=row_count;
 if total=0 then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 return total;
end $body$;

create function pc360_self_service.team_revoke(p_org uuid,p_email text,p_ids uuid[])
returns integer language plpgsql security definer set search_path='' as $body$
declare total integer;
begin
 perform pc360_self_service.verified_email();
 perform 1 from public.pc360_business_members where org_id=p_org and user_id=auth.uid() and role='manager' for share;
 if not found then raise exception 'Manager required' using errcode='42501'; end if;
 if coalesce(cardinality(p_ids),0)=0 then raise exception 'No grants selected' using errcode='22023'; end if;
 update pc360_self_service.invites set revoked_at=now() where org_id=p_org and email=p_email and id=any(p_ids) and revoked_at is null;
 get diagnostics total=row_count;
 if total<>cardinality(p_ids) then raise exception 'Access changed. Refresh before removing.' using errcode='42501'; end if;
 return total;
end $body$;

create function public.pc360_ss_team_invite(p_org uuid,p_email text,p_properties uuid[]) returns jsonb
language sql security invoker set search_path='' as $$ select pc360_self_service.team_invite(p_org,p_email,p_properties) $$;
revoke all on function public.pc360_ss_team_invite(uuid,text,uuid[]),pc360_self_service.team_invite(uuid,text,uuid[]) from public,anon,authenticated,service_role;
grant execute on function public.pc360_ss_team_invite(uuid,text,uuid[]),pc360_self_service.team_invite(uuid,text,uuid[]) to authenticated;

create function public.pc360_ss_team_directory(p_org uuid) returns jsonb
language sql security invoker set search_path='' as $$ select pc360_self_service.team_directory(p_org) $$;
revoke all on function public.pc360_ss_team_directory(uuid),pc360_self_service.team_directory(uuid) from public,anon,authenticated,service_role;
grant execute on function public.pc360_ss_team_directory(uuid),pc360_self_service.team_directory(uuid) to authenticated;

create function public.pc360_ss_team_pending() returns jsonb
language sql security invoker set search_path='' as $$ select pc360_self_service.team_pending() $$;
revoke all on function public.pc360_ss_team_pending(),pc360_self_service.team_pending() from public,anon,authenticated,service_role;
grant execute on function public.pc360_ss_team_pending(),pc360_self_service.team_pending() to authenticated;

create function public.pc360_ss_team_accept(p_batch uuid) returns integer
language sql security invoker set search_path='' as $$ select pc360_self_service.team_accept(p_batch) $$;
revoke all on function public.pc360_ss_team_accept(uuid),pc360_self_service.team_accept(uuid) from public,anon,authenticated,service_role;
grant execute on function public.pc360_ss_team_accept(uuid),pc360_self_service.team_accept(uuid) to authenticated;

create function public.pc360_ss_team_revoke(p_org uuid,p_email text,p_ids uuid[]) returns integer
language sql security invoker set search_path='' as $$ select pc360_self_service.team_revoke(p_org,p_email,p_ids) $$;
revoke all on function public.pc360_ss_team_revoke(uuid,text,uuid[]),pc360_self_service.team_revoke(uuid,text,uuid[]) from public,anon,authenticated,service_role;
grant execute on function public.pc360_ss_team_revoke(uuid,text,uuid[]),pc360_self_service.team_revoke(uuid,text,uuid[]) to authenticated;

-- Retain queue leases, worker authentication, throttles and service-only grants.
-- Any still-pending member of a bundle can keep its single queued email eligible.
CREATE OR REPLACE FUNCTION public.pc360_prod_notify_claim(p_token text)
 RETURNS TABLE(id uuid, lease uuid, kind text, event_id uuid, recipient text, site_url text)
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if p_token is null or length(p_token)<>72 or not exists(select 1 from pc360_notify.settings s where s.enabled and s.token_hash=sha256(convert_to(p_token,'UTF8'))) then return;end if;
 perform pg_advisory_xact_lock(hashtextextended('pc360-prod-notification-worker',0));
 update pc360_notify.outbox o set state='provider_unknown',finished_at=now() where o.state='processing' and o.leased_at<now()-interval '3 minutes';
 update pc360_notify.outbox o set state='cancelled',finished_at=now()
 where o.state='queued' and (o.created_at<now()-interval '24 hours' or
 (o.kind='invitation' and not exists(select 1 from pc360_self_service.invites i where coalesce(i.invite_group,i.id)=o.event_id and i.org_id=o.org_id and i.revoked_at is null and i.accepted_by is null and i.expires_at>now())) or
 (o.kind='fault' and not exists(select 1 from public.pc360_business_jobs j where j.id=o.event_id and j.org_id=o.org_id and j.status not in ('Completed','Cancelled'))));
 -- Controlled initial limit: 100 attempts daily globally, 30 per org, 10 invites per org.
 if (select count(*) from pc360_notify.outbox where leased_at>now()-interval '24 hours')>=100 then return;end if;
 return query with candidate as (
 select o.id,case when o.kind in ('fault','registration') then lower(a.email) else lower(i.email) end as target,s.site_url
 from pc360_notify.outbox o
 cross join pc360_notify.settings s
 join pc360_prod_admin.bootstrap b on b.singleton
 join auth.users a on a.id=b.claimed_user and a.email_confirmed_at is not null and a.email is not null
 join public.pc360_business_operators op on op.user_id=a.id
 left join pc360_self_service.invites i on o.kind='invitation' and coalesce(i.invite_group,i.id)=o.event_id and i.org_id=o.org_id
 where o.state='queued' and s.enabled and
 (o.kind in ('fault','registration') or (i.revoked_at is null and i.accepted_by is null and i.expires_at>now() and i.email is not null))
 and (select count(*) from pc360_notify.outbox q where q.org_id=o.org_id and q.leased_at>now()-interval '24 hours')<30
 and (o.kind<>'invitation' or (select count(*) from pc360_notify.outbox q where q.org_id=o.org_id and q.kind='invitation' and q.leased_at>now()-interval '24 hours')<10)
 order by case when o.kind='fault' then 0 when o.kind='registration' then 1 else 2 end,o.created_at,o.id limit 1 for update of o skip locked
 ),claimed as (
 update pc360_notify.outbox o set state='processing',lease=gen_random_uuid(),leased_at=now() from candidate c where o.id=c.id returning o.id,o.lease,o.kind,o.event_id
 )
 select c.id,c.lease,c.kind,c.event_id,a.target,a.site_url from claimed c join candidate a on a.id=c.id;
end $function$
;

create function public.pc360_prod_invite_labels(p_id uuid, p_lease uuid)
returns jsonb language sql stable security invoker set search_path='' as $body$
 select jsonb_build_object('company',o.name,'sites',jsonb_agg(p.name order by p.name,p.id))
 from pc360_notify.outbox q
 join pc360_self_service.invites i on coalesce(i.invite_group,i.id)=q.event_id and i.org_id=q.org_id
 join public.pc360_business_orgs o on o.id=i.org_id
 join public.pc360_business_properties p on p.org_id=i.org_id and p.id=i.property_id
 where q.id=p_id and q.lease=p_lease and q.kind='invitation' and q.state='processing'
   and i.accepted_by is null and i.revoked_at is null and i.expires_at>now()
 group by o.id,o.name
$body$;
revoke all on function public.pc360_prod_invite_labels(uuid,uuid) from public,anon,authenticated;
grant execute on function public.pc360_prod_invite_labels(uuid,uuid) to service_role;
