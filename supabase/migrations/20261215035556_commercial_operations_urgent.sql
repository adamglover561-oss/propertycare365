-- Keep the office alert visible while the job editor is in use.
-- Return only counts and times. Work through the existing verified operator role.
create function pc360_ops.waiting() returns jsonb language plpgsql stable security definer set search_path='' as $fn$
begin
 if not exists(select 1 from public.pc360_business_operators where user_id=auth.uid())
    then raise exception 'Office only' using errcode='42501'; end if;
 return (select jsonb_build_object('waiting',count(*),'overdue',count(*) filter(where created_at<=now()-interval '15 minutes'),'oldest',min(created_at))
    from public.pc360_business_jobs j
    where j.status='New' and j.appointment_at is null and j.reported_impact in ('active_leak','heating_hot_water','safety_concern')
      and not exists(select 1 from pc360_ops.ack a where a.job_id=j.id));
end $fn$;
create function public.pc360_commercial_waiting() returns jsonb language sql stable security invoker set search_path='' as $fn$
 select pc360_ops.waiting()
$fn$;
revoke all on function pc360_ops.waiting(), public.pc360_commercial_waiting() from public,anon;
grant execute on function pc360_ops.waiting(), public.pc360_commercial_waiting() to authenticated;
notify pgrst,'reload schema';
