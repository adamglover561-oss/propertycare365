-- Commercial staging only. Durable queue for new fault reports, with no external sender.
create schema if not exists pc360_internal;
revoke all on schema pc360_internal from public, anon, authenticated;

create table pc360_internal.job_alert_outbox (
 job_id uuid primary key references public.pc360_business_jobs(id) on delete cascade,
 event_type text not null default 'maintenance_requested' check (event_type='maintenance_requested'),
 state text not null default 'pending' check (state in ('pending','processing','delivered','failed')),
 attempts integer not null default 0 check (attempts>=0),
 queued_at timestamptz not null default now(),
 available_at timestamptz not null default now(),
 provider_ref text,
 last_error_code text
);
alter table pc360_internal.job_alert_outbox enable row level security;
revoke all on pc360_internal.job_alert_outbox from public, anon, authenticated;
create index job_alert_outbox_ready_idx on pc360_internal.job_alert_outbox(available_at)
 where state in ('pending','failed');

create function pc360_internal.enqueue_job_alert() returns trigger
 language plpgsql security definer set search_path='' as $$
begin
 insert into pc360_internal.job_alert_outbox(job_id) values(new.id)
 on conflict (job_id) do nothing;
 return new;
end;
$$;
revoke all on function pc360_internal.enqueue_job_alert() from public, anon, authenticated;
create trigger pc360_enqueue_job_alert after insert on public.pc360_business_jobs
 for each row execute function pc360_internal.enqueue_job_alert();
