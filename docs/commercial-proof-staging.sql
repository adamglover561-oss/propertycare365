-- Commercial staging only. Structured customer-visible completion records.
alter table public.pc360_business_jobs
 add column completion_outcome text check (completion_outcome in ('resolved','assessment_only','follow_up_required','made_safe')),
 add column completion_summary text check (char_length(trim(completion_summary)) between 1 and 2000),
 add column completion_follow_up text check (char_length(completion_follow_up)<=1000),
 add column completed_at timestamptz;
grant update(completion_outcome,completion_summary,completion_follow_up) on public.pc360_business_jobs to authenticated;
create function public.pc360_guard_job_completion() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if old.status='Completed' and old.completed_at is not null then
   if new.status is distinct from old.status or new.completion_outcome is distinct from old.completion_outcome
      or new.completion_summary is distinct from old.completion_summary or new.completion_follow_up is distinct from old.completion_follow_up
      or new.completed_at is distinct from old.completed_at then
      raise exception 'Recorded completion is immutable; create a follow-up job.' using errcode='23514';
   end if;
 elsif new.status='Completed' and old.status<>'Completed' then
   if new.completion_outcome is null or nullif(trim(new.completion_summary),'') is null then
      raise exception 'Select outcome and provide completion findings.' using errcode='23514';
   end if;
   if new.completion_outcome in ('follow_up_required','made_safe') and nullif(trim(new.completion_follow_up),'') is null then
      raise exception 'Record follow-up action before closing.' using errcode='23514';
   end if;
   if new.completion_outcome='resolved' and exists(
      select 1 from public.pc360_business_quotes q
      where q.job_id=new.id and not exists(select 1 from public.pc360_business_quote_decisions d where d.quote_id=q.id and d.decision='approved')
   ) then raise exception 'Existing quotation has not been approved; record assessment or follow-up instead.' using errcode='23514'; end if;
   new.completed_at=now();
 elsif new.completion_outcome is distinct from old.completion_outcome or new.completion_summary is distinct from old.completion_summary
    or new.completion_follow_up is distinct from old.completion_follow_up or new.completed_at is distinct from old.completed_at then
   raise exception 'Completion fields can only be recorded when closing a job.' using errcode='23514';
 end if;
 return new;
end $$;
revoke all on function public.pc360_guard_job_completion() from public,anon,authenticated;
create trigger pc360_guard_job_completion before update on public.pc360_business_jobs for each row execute function public.pc360_guard_job_completion();
