-- Commercial staging only. Record latest job status/appointment change; existing records remain unknown.
alter table public.pc360_business_jobs add column status_changed_at timestamptz;
create function public.pc360_stamp_job_status() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if new.status is distinct from old.status or new.appointment_at is distinct from old.appointment_at then
   new.status_changed_at=now();
 end if;
 return new;
end $$;
revoke all on function public.pc360_stamp_job_status() from public,anon,authenticated;
create trigger pc360_stamp_job_status before update on public.pc360_business_jobs for each row execute function public.pc360_stamp_job_status();