-- Separate conversational chat. No assessment, proof, calibration or AI/RAG activation writes.
create table app_private.assistant_chat_requests (
 id uuid primary key,user_id uuid not null references public.profiles(id),session_id uuid not null,
 provider_id uuid not null references app_private.ai_provider_versions(id),
 request_hash text not null check(request_hash ~ '^[a-f0-9]{64}$'),
 status text not null default 'RUNNING' check(status in ('RUNNING','SUCCEEDED','FAILED')),
 reply text check(length(reply)<=20000),error_code text check(error_code ~ '^[a-z_]{1,80}$'),
 created_at timestamptz not null default clock_timestamp(),
 deadline_at timestamptz not null default clock_timestamp()+interval '90 seconds',
 check((status='SUCCEEDED')=(reply is not null))
);
alter table app_private.assistant_chat_requests owner to tn_provider_runtime_owner;
alter table app_private.assistant_chat_requests enable row level security;
alter table app_private.assistant_chat_requests force row level security;
create policy chat_owner on app_private.assistant_chat_requests to tn_provider_runtime_owner using(true) with check(true);
revoke all on app_private.assistant_chat_requests from public,anon,authenticated,service_role;
create index assistant_chat_user_time on app_private.assistant_chat_requests(user_id,created_at);
create index assistant_chat_provider on app_private.assistant_chat_requests(provider_id);

create function app_private.assistant_chat(command text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=nullif(current_setting('request.jwt.claim.sub',true),'')::uuid;
 r app_private.assistant_chat_requests;v app_private.ai_provider_versions;c app_private.ai_provider_credentials;
 h app_private.ai_operator_policy_heads;policies jsonb;
begin
 if current_setting('role',true)<>'tn_agents' or not exists(select 1 from public.profiles where id=uid and account_status='ACTIVE') then
  raise exception 'Active user required' using errcode='42501';end if;
 if command='CONTEXT' then
  select * into v from app_private.ai_provider_versions where id=(p->>'provider_id')::uuid
   and environment=p->>'environment' and purpose='GENERATION' and state in ('DRAFT','VERIFIED')
   and config->>'profile'='STANDARD_V1' and config->>'adapter'='OPENAI_CHAT_COMPLETIONS_V1'
   and coalesce(config->>'data_scope','OPERATIONAL')='OPERATIONAL';
  if v.id is null then raise exception 'Chat provider unavailable' using errcode='23514';end if;
  select * into c from app_private.ai_provider_credentials where id=v.credential_id and state<>'REVOKED'
   and environment=v.environment and provider_key=v.provider_key and purpose=v.purpose;
  select * into h from app_private.ai_operator_policy_heads where environment=v.environment;
  if c.id is null or h.security_id is null then raise exception 'Chat context unavailable' using errcode='23514';end if;
  select jsonb_agg(to_jsonb(s) order by s.id) into policies from app_private.ai_security_policies s
   where s.id in(v.security_id,h.security_id);
  return jsonb_build_object('provider',to_jsonb(v),'credential',to_jsonb(c),'policies',policies,'security_id',h.security_id);
 end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text||':assistant_chat',0));
 select * into r from app_private.assistant_chat_requests where id=(p->>'id')::uuid for update;
 if r.id is not null and (r.user_id<>uid or r.session_id<>(p->>'session_id')::uuid) then
  raise exception 'Request unavailable' using errcode='42501';end if;
 if command='START' then
  if r.id is not null then
   if r.request_hash<>p->>'request_hash' or r.provider_id<>(p->>'provider_id')::uuid then
    raise exception 'Request conflict' using errcode='PT409';end if;
   if r.status='RUNNING' and r.deadline_at<=clock_timestamp() then
    update app_private.assistant_chat_requests set status='FAILED',error_code='chat_outcome_unknown' where id=r.id returning * into r;
   end if;
   return jsonb_build_object('new',false,'request',to_jsonb(r));
  end if;
  if (select count(*) from app_private.assistant_chat_requests where user_id=uid and created_at>clock_timestamp()-interval '1 minute')>=6
   or exists(select 1 from app_private.assistant_chat_requests where user_id=uid and status='RUNNING' and deadline_at>clock_timestamp()) then
   raise exception 'Chat rate limit' using errcode='PT429';end if;
  insert into app_private.assistant_chat_requests(id,user_id,session_id,provider_id,request_hash)
   values((p->>'id')::uuid,uid,(p->>'session_id')::uuid,(p->>'provider_id')::uuid,p->>'request_hash') returning * into r;
  return jsonb_build_object('new',true,'request',to_jsonb(r));
 elsif command='FINISH' and r.status='RUNNING' then
  if p->>'status' not in ('SUCCEEDED','FAILED') then raise exception 'Invalid result' using errcode='23514';end if;
  if r.deadline_at<=clock_timestamp() then
   update app_private.assistant_chat_requests set status='FAILED',error_code='chat_outcome_unknown'
    where id=r.id returning * into r;
   return jsonb_build_object('request',to_jsonb(r));end if;
  update app_private.assistant_chat_requests set status=p->>'status',reply=p->>'reply',error_code=p->>'error_code'
   where id=r.id returning * into r;
  return jsonb_build_object('request',to_jsonb(r));
 end if;
 raise exception 'Invalid chat command' using errcode='23514';
end $$;
alter function app_private.assistant_chat(text,jsonb) owner to tn_provider_runtime_owner;
revoke all on function app_private.assistant_chat(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.assistant_chat(text,jsonb) to tn_agents;
