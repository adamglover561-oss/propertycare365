-- Commercial production only. Apply after deploying the registration-aware worker.
-- No backfill: only new organisations create an alert. Faults retain priority.
begin;
alter table pc360_notify.outbox drop constraint outbox_kind_check;
alter table pc360_notify.outbox add constraint outbox_kind_check check (kind in ('fault','invitation','registration'));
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
 (o.kind='invitation' and not exists(select 1 from pc360_self_service.invites i where i.id=o.event_id and i.org_id=o.org_id and i.revoked_at is null and i.accepted_by is null and i.expires_at>now())) or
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
 left join pc360_self_service.invites i on o.kind='invitation' and i.id=o.event_id and i.org_id=o.org_id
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
create or replace function pc360_notify.enqueue_registration() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then return new; end if;
 insert into pc360_notify.outbox(org_id,kind,event_id) values(new.id,'registration',new.id) on conflict(kind,event_id) do nothing;
 return new;
end; $$;
revoke all on function pc360_notify.enqueue_registration() from public,anon,authenticated;
create trigger pc360_prod_registration_notify after insert on public.pc360_business_orgs for each row execute function pc360_notify.enqueue_registration();
commit;
