-- Read-only acceptance evidence. Save the receipt before cleanup.
-- provider_accepted confirms Resend accepted the email; it does not itself prove inbox delivery.
select j.id as job_id,j.issue,a.assignment_id,q.id as notification_id,q.state,q.created_at,q.leased_at,q.send_attempted_at,q.finished_at,q.provider_ref,
 (select count(*) from pc360_notify.outbox f where f.kind='fault' and f.event_id=j.id) as ordinary_fault_notifications,
 (select count(*) from pc360_internal.job_alert_outbox f where f.job_id=j.id) as legacy_fault_notifications,
 (select count(*) from pc360_notify.outbox n where n.kind='assignment' and n.event_id=a.assignment_id) as assignment_notification_count
 from public.pc360_business_jobs j
 join public.pc360_business_job_assignments a on a.job_id=j.id
 left join pc360_notify.outbox q on q.kind='assignment' and q.event_id=a.assignment_id
 where j.id='effd6580-64b4-46c5-8a7f-48cf147f8f75'
  and j.org_id='c63ff671-6d99-4822-a98d-f6eda1bb0010';
