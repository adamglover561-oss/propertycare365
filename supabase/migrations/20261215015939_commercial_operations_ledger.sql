create function pc360_ops.capture_receipt() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.livemode and new.membership_active and new.subscription_status='active' and new.paid_until>now()
 and new.invoice_status='paid' and new.latest_invoice_id is not null and new.stripe_subscription_id is not null then
  insert into pc360_ops.receipts(invoice,org_id,attempt,amount)
   select new.latest_invoice_id,new.org_id,a.id,a.monthly_pence from public.pc360_business_checkout_attempts a
   where a.id=new.active_attempt_id and a.org_id=new.org_id and a.livemode and a.account_id=new.stripe_account_id
   on conflict(invoice) do nothing;
 end if;return new;
end $$;
create trigger pc360_capture_paid_invoice after insert or update on public.pc360_business_billing_accounts
 for each row execute function pc360_ops.capture_receipt();

create function pc360_ops.cover(p_org uuid,p_property uuid,p_when timestamptz default now())
 returns jsonb language plpgsql security definer set search_path='' as $$
declare b public.pc360_business_billing_accounts%rowtype;a public.pc360_business_checkout_attempts%rowtype;
 anchor date; d date:=(p_when at time zone 'Europe/London')::date;
 cycle_start date;roll date;yrs int;total int:=0;taken int:=0;held int:=0;
 state text:='No paid membership';includes_service boolean:=false;
begin
 select * into b from public.pc360_business_billing_accounts where org_id=p_org and livemode;
 if b.stripe_subscription_id is not null then
  select * into a from public.pc360_business_checkout_attempts where id=b.active_attempt_id and org_id=p_org
   and livemode and status='complete' and stripe_subscription_id=b.stripe_subscription_id;
  select (min(received) at time zone 'Europe/London')::date into anchor from pc360_ops.receipts where attempt=a.id and org_id=p_org;
  state:=case when b.subscription_status in ('canceled','incomplete_expired') then 'Cancelled'
   when b.subscription_status<>'active' or not b.membership_active or b.invoice_status is distinct from 'paid' then 'Payment not confirmed'
   when b.paid_until is null or b.paid_until<=now() then 'Paid period expired'
   when anchor is null or a.id is null then 'Plan needs review' else 'Active' end;
  if anchor is not null then
   yrs:=greatest(0,extract(year from d)::int-extract(year from anchor)::int);
   if (anchor+make_interval(years=>yrs))::date>d then yrs:=greatest(0,yrs-1);end if;
   cycle_start:=(anchor+make_interval(years=>yrs))::date;roll:=(anchor+make_interval(years=>yrs+1))::date;
   total:=coalesce((a.selections->>'calls')::integer,0);includes_service:=coalesce((a.selections->>'service')::boolean,false);
   select count(*) filter(where used_at is not null),count(*) filter(where used_at is null) into taken,held
    from pc360_ops.visits where attempt=a.id and cycle=cycle_start and kind='callout';
   if state='Active' and p_property is not null and not exists(select 1 from jsonb_array_elements(a.portfolio_snapshot) x where x->>'property_id'=p_property::text)
     then state:='Property outside paid plan';end if;
   if state='Active' and b.cancel_at_period_end and p_when>=b.paid_until then state:='Ends before visit';end if;
  end if;
 end if;
 return jsonb_build_object('state',state,'total',total,'used',taken,'held',held,'available',greatest(0,total-taken-held),
 'renewal',roll,'cycle',cycle_start,'attempt',a.id,'service',includes_service,'ending',coalesce(b.cancel_at_period_end,false));
end $$;

-- Serialise reservations per company. Cancel only before attendance to release a visit.
create function pc360_ops.reconcile(p_job uuid) returns void language plpgsql security definer set search_path='' as $$
declare j public.pc360_business_jobs%rowtype; mode text; c jsonb;attended boolean;
begin
 select * into j from public.pc360_business_jobs where id=p_job for update;
 if not found then return;end if;
 perform pg_advisory_xact_lock(hashtextextended('pc360:visits:'||j.org_id::text,0));
 if exists(select 1 from pc360_ops.visits where job_id=j.id and used_at is not null) then return;end if;
 -- Preserve the record for a released reservation without using the annual balance.
 update pc360_ops.visits set kind='released' where job_id=j.id and used_at is null;
 if j.status='Cancelled' or (j.status='New' and j.appointment_at is null) then return;end if;
 attended:=j.status in ('In progress','Completed');
 select d.mode into mode from pc360_ops.decisions d where d.job_id=j.id;
 mode:=coalesce(mode,'callout');
 c:=pc360_ops.cover(j.org_id,j.property_id,case when attended then now() else greatest(now(),j.appointment_at) end);
 if mode<>'separate' then
  if c->>'state'<>'Active' then raise exception '% — check with the office or record separate approval first.',c->>'state' using errcode='23514';end if;
  if mode='service' and not (c->>'service')::boolean then raise exception 'Annual servicing is outside this plan. Record separate approval first.' using errcode='23514';end if;
  if mode='callout' and (c->>'available')::int<=0 then raise exception 'No shared call-outs left. Agree an extra visit and record approval before booking.' using errcode='23514';end if;
 end if;
 insert into pc360_ops.visits values(j.id,j.org_id,(c->>'attempt')::uuid,(c->>'cycle')::date,mode,case when attended then now() end)
 on conflict(job_id) do update set attempt=excluded.attempt,cycle=excluded.cycle,kind=excluded.kind,used_at=excluded.used_at;
end $$;

create function pc360_ops.sync_slot(p_job uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.pc360_business_jobs where id=p_job for update;
 update pc360_ops.slots set starts=null where job_id=p_job;
 insert into pc360_ops.slots
 select j.id,a.engineer_user_id,j.appointment_at from public.pc360_business_jobs j
 join public.pc360_business_job_assignments a on a.job_id=j.id
 where j.id=p_job and j.appointment_at is not null and j.status not in ('Completed','Cancelled')
 on conflict(job_id) do update set engineer=excluded.engineer,starts=excluded.starts;
exception when unique_violation then
 raise exception 'This engineer already has an appointment at that time. Choose another start time.' using errcode='23514';
end $$;
create function pc360_ops.sync_assignment() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='DELETE' then perform pc360_ops.sync_slot(old.job_id);return old;end if;
 perform pc360_ops.sync_slot(new.job_id);return new;
end $$;
create trigger pc360_engineer_slot after insert or update or delete on public.pc360_business_job_assignments
 for each row execute function pc360_ops.sync_assignment();
revoke all on all functions in schema pc360_ops from public,anon,authenticated;
