-- Preserve existing scoped RPCs while moving privileged implementations outside the exposed API schema.
alter function public.pc360_my_commercial_fault_test_state(uuid) set schema pc360_internal;
alter function public.pc360_staging_my_fault_alert_states(uuid[]) set schema pc360_internal;
revoke all on function pc360_internal.pc360_my_commercial_fault_test_state(uuid),pc360_internal.pc360_staging_my_fault_alert_states(uuid[]) from public,anon;
grant execute on function pc360_internal.pc360_my_commercial_fault_test_state(uuid),pc360_internal.pc360_staging_my_fault_alert_states(uuid[]) to authenticated;
create function public.pc360_my_commercial_fault_test_state(p_job uuid) returns text language sql stable security invoker set search_path='' as $$ select pc360_internal.pc360_my_commercial_fault_test_state(p_job) $$;
create function public.pc360_staging_my_fault_alert_states(p_job_ids uuid[]) returns table(job_id uuid,state text,attempts integer,failure text) language sql stable security invoker set search_path='' as $$ select * from pc360_internal.pc360_staging_my_fault_alert_states(p_job_ids) $$;
revoke all on function public.pc360_my_commercial_fault_test_state(uuid),public.pc360_staging_my_fault_alert_states(uuid[]) from public,anon,authenticated;
grant execute on function public.pc360_my_commercial_fault_test_state(uuid),public.pc360_staging_my_fault_alert_states(uuid[]) to authenticated;