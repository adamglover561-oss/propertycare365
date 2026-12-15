-- Separate staging project only. No automatic external sending by database.
create table pc360_self_service.invite_email_outbox(
 invite_id uuid primary key references pc360_self_service.invites(id) on delete cascade,
 state text not null default 'queued' check(state in ('queued','sending','provider_accepted','provider_rejected','provider_unknown')),
 created_at timestamptz not null default now(),
 attempted_at timestamptz,
 provider_ref text check(length(provider_ref)<=100)
);
alter table pc360_self_service.invite_email_outbox enable row level security;
revoke all on pc360_self_service.invite_email_outbox from public,anon,authenticated;
create function pc360_self_service.enqueue_invite_email() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 insert into pc360_self_service.invite_email_outbox(invite_id) values(new.id) on conflict do nothing;
 return new;
end $$;
revoke all on function pc360_self_service.enqueue_invite_email() from public,anon,authenticated;
create trigger pc360_enqueue_invite_email after insert on pc360_self_service.invites
 for each row execute function pc360_self_service.enqueue_invite_email();

-- Service-only, test recipient supplied by server environment, not client.
create function public.pc360_ss_claim_test_invite(p_invite uuid,p_owner uuid,p_allowed_email text)
returns table(invite_id uuid,email text)
language plpgsql security invoker set search_path='' as $$
begin
 if p_allowed_email is null or length(p_allowed_email)>254 then return; end if;
 perform pg_advisory_xact_lock(hashtextextended('pc360-staging-invite-email-global',0));
 -- A maximum of one attempted invitation email per rolling 24 hours in staging.
 if exists(select 1 from pc360_self_service.invite_email_outbox b where b.attempted_at>now()-interval '24 hours') then return; end if;
 return query
 update pc360_self_service.invite_email_outbox b set state='sending',attempted_at=now()
 from pc360_self_service.invites i
 where b.invite_id=p_invite and i.id=b.invite_id and b.state='queued'
 and i.revoked_at is null and i.accepted_by is null and i.expires_at>now()
 and i.email=lower(btrim(p_allowed_email))
 and exists(select 1 from public.pc360_business_members m where m.org_id=i.org_id and m.user_id=p_owner and m.role='manager')
 and exists(select 1 from auth.users u where u.id=p_owner and u.email_confirmed_at is not null)
 returning b.invite_id,i.email;
end $$;
create function public.pc360_ss_finish_test_invite(p_invite uuid,p_state text,p_ref text) returns boolean
language plpgsql security invoker set search_path='' as $$
begin
 if p_state is null or p_state not in ('provider_accepted','provider_rejected','provider_unknown') then raise exception 'Invalid state'; end if;
 update pc360_self_service.invite_email_outbox set state=p_state,provider_ref=left(p_ref,100) where invite_id=p_invite and state='sending';
 return found;
end $$;
grant usage on schema pc360_self_service, auth to service_role;
grant select on pc360_self_service.invites to service_role;
grant select,update on pc360_self_service.invite_email_outbox to service_role;
grant select (id,email_confirmed_at) on auth.users to service_role;
revoke all on function public.pc360_ss_claim_test_invite(uuid,uuid,text),public.pc360_ss_finish_test_invite(uuid,text,text) from public,anon,authenticated;
grant execute on function public.pc360_ss_claim_test_invite(uuid,uuid,text),public.pc360_ss_finish_test_invite(uuid,text,text) to service_role;
-- No backfill: old test invitations must never send unexpectedly.
