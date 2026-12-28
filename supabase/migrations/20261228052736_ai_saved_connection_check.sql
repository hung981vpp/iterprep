-- Admin-only encrypted context for a non-inference GET /models connectivity check.
-- Never returns plaintext or grants direct credential-table access.
create function app_private.ai_connection_check_context(identity uuid,env text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v app_private.ai_provider_versions;c app_private.ai_provider_credentials;
begin
 if current_setting('role',true)<>'tn_operations' or not exists(
  select 1 from public.profiles p join app_private.user_roles r on r.user_id=p.id
  where p.id=(select auth.uid()) and p.account_status='ACTIVE' and r.role_code='admin') then
  raise exception 'Admin required' using errcode='42501';end if;
 select * into v from app_private.ai_provider_versions where id=identity and environment=env;
 if v.id is null or v.state not in ('DRAFT','VERIFIED') then
  raise exception 'Provider unavailable' using errcode='23514';end if;
 select * into c from app_private.ai_provider_credentials where id=v.credential_id
  and environment=v.environment and provider_key=v.provider_key and purpose=v.purpose;
 if c.id is null or c.state='REVOKED' then
  raise exception 'Credential unavailable' using errcode='23514';end if;
 return to_jsonb(c);
end $$;
alter function app_private.ai_connection_check_context(uuid,text) owner to tn_provider_runtime_owner;
revoke all on function app_private.ai_connection_check_context(uuid,text) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_connection_check_context(uuid,text) to tn_operations;
