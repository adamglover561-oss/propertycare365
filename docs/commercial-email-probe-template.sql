-- One-off controlled staging delivery probes. No customer data or live dispatch.
create table pc360_internal.commercial_email_probe(
 id uuid primary key default gen_random_uuid(),
 kind text not null check(kind in ('invitation','fault')),
 token_hash bytea not null,
 state text not null default 'queued' check(state in ('queued','sending','provider_accepted','provider_rejected','provider_unknown','sender_unconfigured')),
 expires_at timestamptz not null default now()+interval '10 minutes',
 provider_ref text,
 created_at timestamptz not null default now(),
 finished_at timestamptz
);
alter table pc360_internal.commercial_email_probe enable row level security;
revoke all on pc360_internal.commercial_email_probe from public,anon,authenticated;
create function public.pc360_claim_commercial_email_probe(p_id uuid,p_token text)
returns table(kind text,recipient text)
language plpgsql security invoker set search_path='' as $$
begin
 if p_token is null or length(p_token)<>72 then return;end if;
 return query update pc360_internal.commercial_email_probe q set state='sending'
 where q.id=p_id and q.state='queued' and q.expires_at>now() and q.token_hash=sha256(convert_to(p_token,'UTF8'))
 and exists(select 1 from auth.users u join public.pc360_business_operators o on o.user_id=u.id where lower(u.email)='configured-verified-admin@example.invalid' and u.email_confirmed_at is not null)
 returning q.kind,'configured-verified-admin@example.invalid'::text;
end $$;
create function public.pc360_finish_commercial_email_probe(p_id uuid,p_state text,p_ref text)
returns boolean language plpgsql security invoker set search_path='' as $$
begin
 if p_state is null or p_state not in ('provider_accepted','provider_rejected','provider_unknown','sender_unconfigured') then raise exception 'Invalid state';end if;
 update pc360_internal.commercial_email_probe set state=p_state,provider_ref=left(p_ref,100),finished_at=now() where id=p_id and state='sending';return found;
end $$;
grant usage on schema pc360_internal,auth to service_role;
grant select,update on pc360_internal.commercial_email_probe to service_role;
grant select(id,email,email_confirmed_at) on auth.users to service_role;
revoke all on function public.pc360_claim_commercial_email_probe(uuid,text),public.pc360_finish_commercial_email_probe(uuid,text,text) from public,anon,authenticated;
grant execute on function public.pc360_claim_commercial_email_probe(uuid,text),public.pc360_finish_commercial_email_probe(uuid,text,text) to service_role;
