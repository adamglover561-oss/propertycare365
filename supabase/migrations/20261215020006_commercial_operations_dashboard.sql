create function pc360_ops.dispatch(p_time timestamptz default now()) returns void language plpgsql security definer set search_path='' as $$
declare today date:=(p_time at time zone 'Europe/London')::date;
 m date:=(date_trunc('month',today::timestamp)-interval '1 month')::date; rec record;item record; n integer;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('pc360:dispatch',0)) then return;end if;
 for rec in select j.* from public.pc360_business_jobs j where j.status='New' and j.appointment_at is null
   and j.reported_impact in ('active_leak','heating_hot_water','safety_concern')
   and j.created_at<=p_time-interval '15 minutes' and j.created_at>p_time-interval '24 hours'
   and not exists(select 1 from pc360_ops.ack a where a.job_id=j.id)
   and not exists(select 1 from pc360_ops.notices n1 where n1.job_id=j.id and n1.topic='escalation')
 loop
  perform pc360_ops.notice(rec.org_id,'escalation',rec.id::text,rec.id,rec.property_id);
 end loop;
 if extract(hour from p_time at time zone 'Europe/London')<>9 or extract(minute from p_time at time zone 'Europe/London')::int%15<>0 then return;end if;
 for rec in select distinct o.id,o.created_at from public.pc360_business_orgs o join public.pc360_business_members m1 on m1.org_id=o.id and m1.role='manager' loop
  for item in select * from pc360_ops.dates_due(rec.id) a where a.due between today and today+30
  loop
   n:=case when item.due=today then 0 when item.due<=today+7 then 7 else 30 end;
   perform pc360_ops.notice(rec.id,'reminder',item.site::text||'/'||item.ref||'/'||item.due||'/'||n,null,item.site,item.due);
  end loop;
  if rec.created_at<(m+interval '1 month') at time zone 'Europe/London'
   and (exists(select 1 from public.pc360_business_jobs where org_id=rec.id)
     or exists(select 1 from pc360_ops.receipts where org_id=rec.id)) then
   insert into pc360_ops.reports values(rec.id,m,pc360_ops.month_stats(rec.id,m)) on conflict do nothing;
   if found then perform pc360_ops.notice(rec.id,'monthly',m::text,null,null,m);end if;
  end if;
 end loop;
end $$;

create function pc360_ops.recipient(p_id uuid,p_org uuid,p_kind text) returns text language sql stable security definer set search_path='' as $$
 select lower(u.email) from pc360_ops.notices n join auth.users u on u.id=n.recipient
 left join public.pc360_business_jobs j on j.id=n.job_id and j.org_id=n.org_id
 where n.id=p_id and n.org_id=p_org and n.topic=p_kind and u.email_confirmed_at is not null and u.email is not null
 and case when p_kind='escalation' then
     exists(select 1 from pc360_prod_admin.bootstrap b join public.pc360_business_operators op on op.user_id=b.claimed_user where b.singleton and b.claimed_user=u.id)
     and j.status='New' and j.appointment_at is null and not exists(select 1 from pc360_ops.ack a where a.job_id=j.id)
     and j.created_at>now()-interval '24 hours'
 else exists(select 1 from public.pc360_business_members m where m.org_id=n.org_id and m.user_id=u.id and m.role='manager')
   and case p_kind when 'booking' then j.appointment_at=n.booked_at and j.status in ('New','Planned') and j.appointment_at>now()
     when 'completion' then j.status='Completed'
     when 'change' then (j.appointment_at is null or j.status='Cancelled') and j.status not in ('In progress','Completed')
     when 'reminder' then n.due>=(now() at time zone 'Europe/London')::date and exists(
       select 1 from pc360_ops.dates_due(n.org_id) d where d.site=n.property_id and d.due=n.due and split_part(n.unique_key,'/',2)=d.ref)
     when 'monthly' then true else false end
 end
$$;
create function pc360_ops.view_data(scope text,company uuid default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare who uuid:=auth.uid(); admin boolean; dossier jsonb:='[]';queue jsonb:='[]';inbox jsonb:='[]';due_items jsonb:='[]';reports jsonb:='[]'; c record;
begin
 perform pc360_self_service.verified_email();
 select exists(select 1 from public.pc360_business_operators where user_id=who) into admin;
 if scope='admin' and admin then null;
 elsif scope='manager' and exists(select 1 from public.pc360_business_members where org_id=company and user_id=who and role='manager') then null;
 elsif scope='engineer' and exists(select 1 from public.pc360_business_engineers where user_id=who) then null;
 else raise exception 'Account access required' using errcode='42501';end if;
 if scope<>'engineer' then
  for c in select o.id,o.name from public.pc360_business_orgs o where scope='admin' or o.id=company order by o.name loop
   dossier:=dossier||jsonb_build_array(jsonb_build_object('id',c.id,'name',c.name,'cover',pc360_ops.cover(c.id,null)-'attempt',
     'financial',case when scope='admin' then
       (select jsonb_build_object('payments',coalesce((select sum(amount) from pc360_ops.receipts where org_id=c.id),0),
        'revenue',coalesce(sum(w.job_revenue_pence),0),'cost',coalesce(sum(round((w.labour_minutes+w.travel_minutes+w.admin_minutes)::numeric*w.hourly_cost_pence/60)+w.materials_pence+w.other_cost_pence),0),
        'missing',count(*) filter(where j.status='Completed' and w.job_id is null))
       from public.pc360_business_jobs j left join public.pc360_business_work_logs w on w.job_id=j.id where j.org_id=c.id) end));
  end loop;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',j.id,'status',j.status,'site',p.name,'company',o.name,'appt',j.appointment_at,
  'engineer',coalesce(e.display_name,'Unassigned'),'impact',j.reported_impact,'created',j.created_at,
  'ack',a.job_id is not null,'mode',coalesce(d.mode,'callout'),'reason',case when scope='admin' then d.reason end,
  'reserved',v.job_id is not null and v.used_at is null,'attended',v.used_at is not null,
  'check',pc360_ops.cover(j.org_id,j.property_id,greatest(j.appointment_at,now()))-'attempt') order by j.appointment_at nulls last,j.created_at), '[]')
 into queue from public.pc360_business_jobs j join public.pc360_business_properties p on p.id=j.property_id
 join public.pc360_business_orgs o on o.id=j.org_id
 left join public.pc360_business_job_assignments b on b.job_id=j.id
 left join public.pc360_business_engineers e on e.user_id=b.engineer_user_id
 left join pc360_ops.visits v on v.job_id=j.id and v.kind<>'released' left join pc360_ops.decisions d on d.job_id=j.id left join pc360_ops.ack a on a.job_id=j.id
 where j.status not in ('Completed','Cancelled') and (scope='admin' or (scope='engineer' and b.engineer_user_id=who) or (scope='manager' and j.org_id=company));
 if scope='manager' then
  select coalesce(jsonb_agg(to_jsonb(x)),'[]') into inbox from (
   select n.job_id,n.property_id,n.topic,n.due,n.booked_at,n.created from pc360_ops.notices n
    where n.recipient=who and n.org_id=company and n.topic<>'escalation' order by n.created desc limit 30) x;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.due),'[]') into due_items from pc360_ops.dates_due(company) x
    where x.due<=(now() at time zone 'Europe/London')::date+30;
  select coalesce(jsonb_agg(x.summary order by x.month_start desc),'[]') into reports from
   (select r.month_start,r.summary from pc360_ops.reports r where r.org_id=company order by r.month_start desc limit 36)x;
  reports:=jsonb_build_array(pc360_ops.month_stats(company,date_trunc('month',now() at time zone 'Europe/London')::date))||reports;
 end if;
 return jsonb_build_object('accounts',dossier,'jobs',queue,'notices',inbox,'due',due_items,'reports',reports);
end $$;
create function public.pc360_commercial_operations(p_scope text,p_company uuid default null) returns jsonb
 language sql security invoker set search_path='' as $$select pc360_ops.view_data(p_scope,p_company)$$;
revoke all on all functions in schema pc360_ops from public,anon,authenticated;
grant execute on function pc360_ops.view_data(text,uuid),pc360_ops.decision(uuid,text,text) to authenticated;
grant execute on function pc360_ops.recipient(uuid,uuid,text) to service_role;
revoke all on function public.pc360_commercial_operations(text,uuid),public.pc360_visit_decision(uuid,text,text) from public,anon;
grant execute on function public.pc360_commercial_operations(text,uuid),public.pc360_visit_decision(uuid,text,text) to authenticated;
