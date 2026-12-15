alter table pc360_notify.outbox drop constraint outbox_kind_check,
  add constraint pc360_outbox_message_types check(kind in
 ('fault','invitation','registration','escalation','booking','change','completion','reminder','monthly'));
create function pc360_ops.notice(p_org uuid,topic_name text,k text,p_job uuid default null,p_site uuid default null,p_due date default null,p_booked timestamptz default null)
 returns void language plpgsql security definer set search_path='' as $$
begin
 with audience as (
  select m.user_id from public.pc360_business_members m join auth.users u on u.id=m.user_id
   where m.org_id=p_org and m.role='manager' and u.email_confirmed_at is not null and topic_name<>'escalation'
  union all
  select b.claimed_user from pc360_prod_admin.bootstrap b where b.singleton and topic_name='escalation'
 ), made as (
  insert into pc360_ops.notices(org_id,recipient,topic,unique_key,job_id,property_id,due,booked_at)
  select p_org,a.user_id,topic_name,k,p_job,p_site,p_due,p_booked from audience a
  on conflict do nothing returning id
 )
 insert into pc360_notify.outbox(org_id,kind,event_id) select p_org,topic_name,id from made;
end $$;
create function pc360_ops.job_change() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status is not distinct from old.status and new.appointment_at is not distinct from old.appointment_at then return new; end if;
 perform pc360_ops.reconcile(new.id);
 perform pc360_ops.sync_slot(new.id);
 if new.status='Completed' and old.status<>'Completed' then
  perform pc360_ops.notice(new.org_id,'completion',new.id::text,new.id,new.property_id);
 elsif new.status='Cancelled' and old.appointment_at is not null then
  perform pc360_ops.notice(new.org_id,'change',gen_random_uuid()::text,new.id,new.property_id);
 elsif new.appointment_at is distinct from old.appointment_at and new.status not in ('Completed','Cancelled') then
  perform pc360_ops.notice(new.org_id,case when new.appointment_at is null then 'change' else 'booking' end,gen_random_uuid()::text,new.id,new.property_id,null,new.appointment_at);
 end if;
 return new;
end $$;


create function pc360_ops.decision(p_job uuid,p_mode text,p_reason text) returns boolean language plpgsql security definer set search_path='' as $$
declare j public.pc360_business_jobs%rowtype;
begin
 if not exists(select 1 from public.pc360_business_operators where user_id=auth.uid()) then raise exception 'Office only' using errcode='42501';end if;
 select * into strict j from public.pc360_business_jobs where id=p_job for update;
 if p_mode='ack' then
  insert into pc360_ops.ack(job_id,operator) values(p_job,auth.uid()) on conflict do nothing;
  return true;
 end if;
 if j.status not in ('New','Planned') or exists(select 1 from pc360_ops.visits where job_id=p_job and used_at is not null)
    then raise exception 'The visit is already closed or underway.' using errcode='23514';end if;
 if p_mode='callout' then
  update pc360_ops.decisions set mode='callout',reason='',authorised_by=auth.uid(),changed_at=now() where job_id=p_job;
 elsif p_mode in ('service','separate') and char_length(trim(p_reason)) between 4 and 300 then
  insert into pc360_ops.decisions values(p_job,p_mode,trim(p_reason),auth.uid(),now())
   on conflict(job_id) do update set mode=excluded.mode,reason=excluded.reason,authorised_by=excluded.authorised_by,changed_at=now();
 else raise exception 'Enter the service details or approval reference.' using errcode='23514';end if;
 perform pc360_ops.reconcile(p_job);return true;
end $$;
create function public.pc360_visit_decision(p_job uuid,p_mode text,p_reason text)
 returns boolean language sql security invoker set search_path='' as $$select pc360_ops.decision(p_job,p_mode,p_reason)$$;

create policy pc360_assigned_photos on storage.objects for insert to authenticated with check(
 bucket_id='pc360-commercial-photos' and exists(select 1 from public.pc360_business_job_assignments a
 join public.pc360_business_jobs j on j.id=a.job_id
 where a.engineer_user_id=(select auth.uid()) and j.status in ('Planned','In progress')
 and objects.name in (j.id::text||'/before.jpg',j.id::text||'/after.jpg'))
);

create function pc360_ops.dates_due(p_org uuid) returns table(site uuid,ref text,label text,due date)
 language sql stable set search_path='' as $$
 with inspections as (
  select i.property_id,i.kind,max(i.confirmed_due_date) as due
  from public.pc360_business_inspections i where i.org_id=p_org and i.confirmed_due_date is not null
  group by i.property_id,i.kind
 )
 select i.property_id,'inspection-'||i.kind,replace(i.kind,'_',' '),i.due from inspections i
 union all
 select a.property_id,'appliance-'||a.id::text,a.label,a.reported_next_service
  from public.pc360_business_appliances a where a.org_id=p_org and a.reported_next_service is not null
$$;
create function pc360_ops.month_stats(p_org uuid,m date) returns jsonb language sql stable set search_path='' as $$
 with t as (select m::timestamp at time zone 'Europe/London' as lo,(m+interval '1 month') at time zone 'Europe/London' as hi),
 s as (select j.property_id,
 count(*) filter(where j.created_at>=t.lo and j.created_at<t.hi) as opened,
 count(*) filter(where j.completed_at>=t.lo and j.completed_at<t.hi) as completed,
 count(*) filter(where j.completed_at>=t.lo and j.completed_at<t.hi and j.completion_outcome<>'resolved') as followups,
 count(*) filter(where j.created_at<t.hi and (j.completed_at is null or j.completed_at>=t.hi)
    and (j.status<>'Cancelled' or j.status_changed_at>=t.hi)) as outstanding
 from public.pc360_business_jobs j cross join t where j.org_id=p_org and j.created_at<t.hi group by j.property_id)
 select jsonb_build_object('month',m,'opened',coalesce(sum(s.opened),0),'completed',coalesce(sum(s.completed),0),
  'outstanding',coalesce(sum(s.outstanding),0),'followups',coalesce(sum(s.followups),0),
  'visits',(select count(*) from pc360_ops.visits v cross join t where v.org_id=p_org and kind='callout' and v.used_at>=t.lo and v.used_at<t.hi),
  'sites',coalesce(jsonb_agg(jsonb_build_object('name',p.name,'opened',s.opened,'completed',s.completed,'outstanding',s.outstanding,'followups',s.followups)
  order by p.name,p.id) filter(where s.opened+s.completed+s.outstanding>0),'[]'::jsonb))
 from s join public.pc360_business_properties p on p.id=s.property_id and p.org_id=p_org
$$;

revoke all on all functions in schema pc360_ops from public,anon,authenticated;
revoke all on function public.pc360_visit_decision(uuid,text,text) from public,anon,authenticated;
