begin;
-- A6.1: explicit signed SECURITY acceptance grants and immutable derived proofs.
-- No live evidence, credential, login or operational config is provisioned.
create table app_private.ai_provider_verifications (
 id uuid primary key,provider_id uuid not null references app_private.ai_provider_versions(id),
 security_id uuid not null references app_private.ai_security_policies(id),
 acceptance_id uuid not null,environment text not null,data_scope text not null check(data_scope in ('TEST','OPERATIONAL')),
 body jsonb not null,sha256 text not null check(sha256=app_private.rag_sha(body)),
 created_by uuid not null references public.profiles(id),created_at timestamptz not null default clock_timestamp(),
 unique(provider_id,security_id,acceptance_id),unique(provider_id)
);
create index ai_verification_security on app_private.ai_provider_verifications(security_id);
create index ai_verification_actor on app_private.ai_provider_verifications(created_by);
alter table app_private.ai_provider_verifications enable row level security;
revoke all on app_private.ai_provider_verifications from public,anon,authenticated,service_role;
grant select,insert on app_private.ai_provider_verifications to tn_ai_config_owner;
grant execute on function app_private.rag_sha(jsonb) to tn_ai_config_owner;
grant select on app_private.ai_provider_verifications to tn_rag_index_owner;
create policy config_verification on app_private.ai_provider_verifications to tn_ai_config_owner
 using(app_private.has_app_role('admin')) with check(app_private.has_app_role('admin'));
create policy internal_verification on app_private.ai_provider_verifications for select to tn_rag_index_owner using(true);
create trigger immutable before update or delete on app_private.ai_provider_verifications
 for each row execute function app_private.reject_mutation();

create function app_private.ai_acceptance_evidence(pid uuid,sid uuid,aid uuid,at_time timestamptz)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v app_private.ai_provider_versions;c app_private.ai_provider_credentials;s app_private.ai_security_policies;
 a jsonb;kv record;j app_private.ai_admin_jobs;rc app_private.ai_runtime_calls;pol record;p jsonb;
 expected text;scope text;proof jsonb:='{}';policy_ids uuid[]:=array[sid];required text[];now_s numeric:=extract(epoch from at_time);
begin
 select * into v from app_private.ai_provider_versions where id=pid;
 select * into c from app_private.ai_provider_credentials where id=v.credential_id;
 select * into s from app_private.ai_security_policies where id=sid;
 select x into a from jsonb_array_elements(coalesce(s.body->'provider_acceptances','[]')) x where x->>'id'=aid::text;
 scope:=coalesce(v.config->>'data_scope','OPERATIONAL');
 if at_time is null or v.id is null or v.state not in ('DRAFT','VERIFIED','RETIRED') or c.state not in ('STAGED','USABLE')
  or a is null or s.state is distinct from 'AVAILABLE' or s.environment is distinct from v.environment
  or a->'provider'->>'id' is distinct from v.id::text or a->'provider'->>'sha256' is distinct from v.config_sha256
  or (a->'provider'->>'version')::integer is distinct from v.version or a->'provider'->>'environment' is distinct from v.environment
  or a->>'credential_id' is distinct from v.credential_id::text or a->>'purpose' is distinct from v.purpose
  or a->>'data_scope' is distinct from scope or scope not in ('TEST','OPERATIONAL')
  or scope='TEST' and v.environment not like 'test\_%' escape '\'
  or a->>'backend_access_approved' is distinct from 'true' or a->>'data_use_approved' is distinct from 'true'
  or coalesce(a->>'capability_review_ref','')='' or v.purpose='GENERATION' and a->>'strict_schema_approved' is distinct from 'true'
  or v.purpose='EMBEDDING' and a->>'embedding_contract_approved' is distinct from 'true'
  or a->'actor_scope'->>'kind' is distinct from 'ADMIN_ALLOWLIST_V1'
  or a->>'valid_from' is null or a->>'valid_until' is null
  or now_s not between (a->>'valid_from')::numeric and (a->>'valid_until')::numeric
  or (a->>'valid_until')::numeric>(s.body->>'valid_until')::numeric
  or (a->>'valid_from')::numeric<(s.body->>'valid_from')::numeric then
  raise exception 'Acceptance unavailable or mismatched' using errcode='23514';end if;
 if v.purpose='EMBEDDING' and v.embedding_space_id !~ '^[A-Za-z0-9][A-Za-z0-9_.:-]{0,199}$' then raise exception 'Canonical probe registry identity required' using errcode='23514';end if;
 required:=case v.purpose when 'GENERATION' then array['PLAN','GENERATE'] else array['EMBEDDING_SINGLE','EMBEDDING_BATCH'] end;
 if jsonb_typeof(a->'checks') is distinct from 'object' or (select count(*) from jsonb_object_keys(a->'checks'))<>2
  or not (a->'checks' ?& required) then raise exception 'Incomplete capabilities' using errcode='23514';end if;
 for kv in select key,value #>> '{}' as jid from jsonb_each(a->'checks') loop
  select * into j from app_private.ai_admin_jobs where id=kv.jid::uuid;
  select * into rc from app_private.ai_runtime_calls where admin_job_id=j.id and lease_token=j.lease_token;
  expected:=case kv.key when 'PLAN' then '3c273edcbc3bccaf3f751cdca09e8392be74e5322a6942f3cf9c0271f4f7d53f' when 'GENERATE' then 'd2a4274b2fc04f2d974df1e5910c15016cc511e8d17f3f68fe7c1634502f5382'
   else encode(pg_catalog.sha256(convert_to('{"contract":"iterprep-provider-probe-v1","count":'||case kv.key when 'EMBEDDING_BATCH' then '2' else '1' end||',"dimensions":'||(v.config->>'dimensions')::integer::text||',"registry_id":'||to_jsonb(v.embedding_space_id)::text||',"representation":"FLOAT32_V1"}','UTF8')),'hex') end;
  if j.id is null or j.kind<>'PROVIDER_TEST' or j.provider_id<>v.id or j.credential_id<>c.id or j.environment<>v.environment
   or j.pins->>'provider_hash' is distinct from v.config_sha256 or j.probe_kind<>kv.key or j.probe_suite<>'iterprep-provider-probe-v1'
   or j.probe_schema_sha256 is distinct from expected or j.result_report->>'schema_sha256' is distinct from expected
   or j.result_report->>'contract' is distinct from ('iterprep-provider-probe-v1:'||kv.key)
   or j.provider_calls<>1 or j.finished_at is null or (a->'actor_scope'->'actor_ids' ? j.actor_id::text) is distinct from true
   or scope='OPERATIONAL' and (j.status<>'SUCCEEDED' or j.result_code is distinct from 'probe_succeeded' or j.result_report->>'outcome' is distinct from 'probe_succeeded' or j.result_report->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY')
   or scope='TEST' and (j.status<>'FAILED' or j.result_code is distinct from 'synthetic_contract_only' or j.result_report->>'outcome' is distinct from 'synthetic_contract_only' or j.result_report->>'evidence_class' is distinct from 'SYNTHETIC_CONTRACT')
   or rc.id is null or rc.status<>'FINISHED' or rc.finished_at is null or rc.actor_id<>j.actor_id or rc.provider_id<>v.id
   or rc.environment<>j.environment or rc.budget_class<>'PROVIDER_TEST' or rc.budget_id<>j.budget_id or rc.security_id<>j.security_id
   or j.finished_at<rc.authorized_at or j.finished_at>rc.deadline_at then
   raise exception 'Exact eligible persisted evidence required' using errcode='23514';end if;
  -- Signed refs must remain exact. No user-supplied PASS, missing usage=>zero or new call.
  if j.pins->'security'->>'sha256' is distinct from (select sha256 from app_private.ai_security_policies where id=j.security_id)
   or j.pins->'security_guard'->>'sha256' is distinct from (select sha256 from app_private.ai_security_policies where id=j.guard_security_id)
   or j.pins->'budget'->>'sha256' is distinct from (select sha256 from app_private.ai_budget_policies where id=j.budget_id)
   or j.pins->'budget_guard'->>'sha256' is distinct from (select sha256 from app_private.ai_budget_policies where id=j.guard_budget_id) then
   raise exception 'Evidence policy mismatch' using errcode='23514';end if;
  policy_ids:=policy_ids||array[j.security_id,j.guard_security_id,j.budget_id,j.guard_budget_id,rc.guard_security_id,rc.guard_budget_id];
  for pol in select * from app_private.ai_budget_policies where id in(j.budget_id,j.guard_budget_id,rc.guard_budget_id) loop
   select x into p from jsonb_array_elements(pol.body->'permits') x where x->>'id'=j.permit_id::text;
   if p is null or p->>'provider_id' is distinct from v.id::text or p->>'candidate_sha256' is distinct from v.config_sha256
    or p->>'purpose' is distinct from v.purpose or p->>'model' is distinct from v.config->>'model'
    or p->>'environment' is distinct from v.environment or p->>'valid_from' is null or p->>'expires_at' is null
    or p->>'backend_access_approved' is distinct from 'true' or p->>'data_use_approved' is distinct from 'true'
    or p->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY' or (p->'actor_scope'->'actor_ids' ? j.actor_id::text) is distinct from true
    or now_s not between (p->>'valid_from')::numeric and (p->>'expires_at')::numeric then
    raise exception 'Evidence permit expired or mismatched' using errcode='23514';end if;
  end loop;
  proof:=proof||jsonb_build_object(kv.key,jsonb_build_object('id',j.id,'job_sha256',app_private.rag_sha(to_jsonb(j)),
   'call_id',rc.id,'call_sha256',app_private.rag_sha(to_jsonb(rc)),'schema_sha256',expected));
 end loop;
 for pol in select id,body,state,environment from app_private.ai_security_policies where id=any(policy_ids)
  union all select id,body,state,environment from app_private.ai_budget_policies where id=any(policy_ids) loop
  if pol.state<>'AVAILABLE' or pol.environment<>v.environment or pol.body->>'valid_from' is null or pol.body->>'valid_until' is null or now_s not between (pol.body->>'valid_from')::numeric and (pol.body->>'valid_until')::numeric then
   raise exception 'Evidence policy expired or revoked' using errcode='23514';end if;
  if pol.body->>'kind'='SECURITY' and (not (pol.body->'allowed_base_urls' ? (v.config->>'base_url'))
    or not (pol.body->'allowed_profiles' ? (v.config->>'profile'))) then raise exception 'Destination not permitted' using errcode='23514';end if;
 end loop;
 return jsonb_build_object('provider_id',v.id,'provider_sha256',v.config_sha256,'credential_id',c.id,'security_id',sid,
  'security_sha256',s.sha256,'acceptance_id',aid,'data_scope',scope,'environment',v.environment,'checks',proof,
  'valid_until',a->'valid_until','authorization_ref',a->'authorization_ref','policy_ids',to_jsonb(policy_ids));
end $$;
alter function app_private.ai_acceptance_evidence(uuid,uuid,uuid,timestamptz) owner to tn_rag_index_owner;
revoke all on function app_private.ai_acceptance_evidence(uuid,uuid,uuid,timestamptz) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_acceptance_evidence(uuid,uuid,uuid,timestamptz) to tn_ai_config_owner;

create function app_private.ai_verification(vid uuid,at_time timestamptz,historical boolean default false) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare r app_private.ai_provider_verifications;expected jsonb;policies jsonb;
begin
 select * into r from app_private.ai_provider_verifications where id=vid;
 if r.id is null then raise exception 'Verification missing' using errcode='23514';end if;
 expected:=app_private.ai_acceptance_evidence(r.provider_id,r.security_id,r.acceptance_id,case when historical then r.created_at else at_time end);
 if expected is distinct from r.body or r.sha256<>app_private.rag_sha(expected) then raise exception 'Verification integrity mismatch' using errcode='23514';end if;
 select jsonb_agg(x.row) into policies from (
  select to_jsonb(s) as row from app_private.ai_security_policies s where r.body->'policy_ids' ? s.id::text
  union all select to_jsonb(b) from app_private.ai_budget_policies b where r.body->'policy_ids' ? b.id::text) x;
 return jsonb_build_object('ref',jsonb_build_object('id',r.id,'version',1,'sha256',r.sha256,'environment',r.environment),
  'body',r.body,'policies',policies);
end $$;
alter function app_private.ai_verification(uuid,timestamptz,boolean) owner to tn_rag_index_owner;
revoke all on function app_private.ai_verification(uuid,timestamptz,boolean) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_verification(uuid,timestamptz,boolean) to tn_ai_config_owner;

create function app_private.ai_verification_read(vid uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if current_setting('role',true)<>'tn_operations' or not app_private.has_app_role('admin') then raise exception 'Admin required' using errcode='42501';end if;
 begin return app_private.ai_verification(vid,clock_timestamp());
 exception when check_violation then return jsonb_build_object('available',false);end;
end $$;
alter function app_private.ai_verification_read(uuid) owner to tn_rag_index_owner;
revoke all on function app_private.ai_verification_read(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_verification_read(uuid) to tn_operations;

create function app_private.ai_verify_provider(p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare v app_private.ai_provider_versions;s app_private.ai_security_policies;a jsonb;proof jsonb;vid uuid:=gen_random_uuid();
begin
 if current_setting('role',true)<>'tn_operations' or not app_private.has_app_role('admin') then raise exception 'Admin required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(247,9);
 select * into v from app_private.ai_provider_versions where id=(p->>'provider_id')::uuid;
 select * into s from app_private.ai_security_policies where id=(p->>'security_id')::uuid;
 select x into a from jsonb_array_elements(coalesce(s.body->'provider_acceptances','[]')) x where x->>'id'=p->>'acceptance_id';
 if v.state not in ('DRAFT','VERIFIED') or v.environment is distinct from p->>'environment'
  or s.id is distinct from (select security_id from app_private.ai_operator_policy_heads where environment=v.environment)
  or a is null or (a->'actor_scope'->'actor_ids' ? auth.uid()::text) is distinct from true then raise exception 'Scoped operator acceptance required' using errcode='23514';end if;
 proof:=app_private.ai_acceptance_evidence(v.id,s.id,(p->>'acceptance_id')::uuid,clock_timestamp());
 insert into app_private.ai_provider_verifications(id,provider_id,security_id,acceptance_id,environment,data_scope,body,sha256,created_by)
 values(vid,v.id,s.id,(p->>'acceptance_id')::uuid,v.environment,proof->>'data_scope',proof,app_private.rag_sha(proof),auth.uid());
 update app_private.ai_provider_credentials set state='USABLE' where id=v.credential_id and state='STAGED';
 update app_private.ai_provider_versions set state='VERIFIED' where id=v.id and state='DRAFT';
 update app_private.ai_operator_policy_heads set catalog_epoch=catalog_epoch+1;
 insert into app_private.audit_events(actor_user_id,processor,action,entity_type,entity_id,details,outcome)
 values(auth.uid(),'tn_operations_api','provider.verified','ai_provider',v.id,jsonb_build_object('reason_code','PROVIDER_VERIFIED',
  'verification_id',vid,'before_state',v.state,'after_state','VERIFIED','provider_sha256',v.config_sha256,'security_id',s.id,'acceptance_id',p->>'acceptance_id','data_scope',proof->>'data_scope'),'SUCCEEDED');
 return jsonb_build_object('id',v.id,'state','VERIFIED','verification_ref',jsonb_build_object('id',vid,'version',1,'sha256',app_private.rag_sha(proof),'environment',v.environment),'data_scope',proof->>'data_scope');
end $$;
alter function app_private.ai_verify_provider(jsonb) owner to tn_ai_config_owner;
revoke all on function app_private.ai_verify_provider(jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_verify_provider(jsonb) to tn_operations;

create function app_private.ai_config_verifications(cid uuid,historical boolean default false) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare cfg app_private.operation_configs;a jsonb;r jsonb;v jsonb;result jsonb:='[]';purpose text;pid uuid;qid uuid;
begin
 select * into cfg from app_private.operation_configs where id=cid;a:=cfg.settings->'ai_agent';
 if a->>'runtime_status' is distinct from 'VERIFIED_V1' or jsonb_typeof(a->'verifications') is distinct from 'object'
  or (select count(*) from jsonb_object_keys(a->'verifications'))<>2 then raise exception 'Pinned verifications required' using errcode='23514';end if;
 foreach purpose in array array['generation','embedding'] loop
  pid:=(a->'providers'->>purpose)::uuid;qid:=(a->'checks'->>purpose)::uuid;
  v:=app_private.ai_verification((a->'verifications'->purpose->>'id')::uuid,clock_timestamp(),historical);
  if v->'ref' is distinct from a->'verifications'->purpose or v->'body'->>'provider_id' is distinct from pid::text
   or v->'body'->>'environment' is distinct from cfg.ai_environment
   or v->'body'->>'data_scope' is distinct from a->'policy'->>'purpose' and not (v->'body'->>'data_scope'='TEST' and a->'policy'->>'purpose'='TEST')
   or not exists(select 1 from jsonb_each(v->'body'->'checks') x where x.value->>'id'=qid::text) then
   raise exception 'Verification scope mismatch' using errcode='23514';end if;
  result:=result||(v->'policies');
 end loop;
 return result;
end $$;
alter function app_private.ai_config_verifications(uuid,boolean) owner to tn_rag_index_owner;
revoke all on function app_private.ai_config_verifications(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_config_verifications(uuid,boolean) to tn_ai_config_owner;

-- Activation validation does not mutate a DRAFT just to evaluate its readiness.
create function app_private.ai_activation_scope(cid uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare cfg app_private.operation_configs;a jsonb;scope jsonb;proofs jsonb;b app_private.ai_budget_policies;
 h app_private.ai_operator_policy_heads;s app_private.ai_security_policies;component text;pv app_private.ai_provider_versions;p jsonb;
 end_s numeric;policies jsonb:='[]';
begin
 select * into cfg from app_private.operation_configs where id=cid;a:=cfg.settings->'ai_agent';
 if cfg.id is null or cfg.status not in ('DRAFT','ACTIVE','RETIRED') or cfg.ai_execution_budget_id is null
  or a->'policy'->>'purpose' not in ('TEST','OPERATIONAL') then raise exception 'Eligible draft required' using errcode='23514';end if;
 proofs:=app_private.ai_config_verifications(cid);
 scope:=app_private.rag_config_core(cid,false);
 end_s:=extract(epoch from clock_timestamp())+(a->'policy'->>'deadline_seconds')::integer;
 select * into h from app_private.ai_operator_policy_heads where environment=cfg.ai_environment;
 if h.security_id is null or h.execution_budget_id is null or end_s is null then raise exception 'Current policies missing' using errcode='23514';end if;
 foreach component in array array['generation','embedding'] loop
  select * into pv from app_private.ai_provider_versions where id=(a->'providers'->>component)::uuid;
  for s in select * from app_private.ai_security_policies where id in(pv.security_id,h.security_id) loop
   if s.state<>'AVAILABLE' or s.environment<>cfg.ai_environment or s.body->>'valid_from' is null or s.body->>'valid_until' is null or extract(epoch from clock_timestamp())<(s.body->>'valid_from')::numeric
    or end_s>(s.body->>'valid_until')::numeric or not (s.body->'allowed_base_urls' ? (pv.config->>'base_url'))
    or not (s.body->'allowed_profiles' ? (pv.config->>'profile'))
    or exists(select 1 from jsonb_each(pv.config->'limits') l where (l.value::text)::numeric>(s.body->'limits'->>l.key)::numeric
     or s.body->'limits'->>l.key is null) then raise exception 'Current destination policy unavailable' using errcode='23514';end if;
   policies:=policies||jsonb_build_array(to_jsonb(s));
  end loop;
  for b in select * from app_private.ai_budget_policies where id in(cfg.ai_execution_budget_id,h.execution_budget_id) loop
   select x into p from jsonb_array_elements(b.body->'permits') x where x->>'id'=a->'permits'->>component;
   if b.state<>'AVAILABLE' or b.environment<>cfg.ai_environment or b.body->>'budget_class' is distinct from 'AI_EXECUTION'
    or b.body->>'unit_definition_id' is distinct from 'BOUNDED_MANAGED_CALL_V1'
    or b.body->>'valid_from' is null or b.body->>'valid_until' is null or b.body->>'deadline_seconds' is null
    or extract(epoch from clock_timestamp())<(b.body->>'valid_from')::numeric or end_s>(b.body->>'valid_until')::numeric
    or (b.body->>'deadline_seconds')::integer<(a->'policy'->>'deadline_seconds')::integer
    or p is null or p->>'valid_from' is null or p->>'expires_at' is null or p->>'provider_id' is distinct from pv.id::text or p->>'candidate_sha256' is distinct from pv.config_sha256
    or p->>'purpose' is distinct from pv.purpose or p->>'model' is distinct from pv.config->>'model'
    or p->>'environment' is distinct from cfg.ai_environment or p->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY'
    or p->>'backend_access_approved' is distinct from 'true' or p->>'data_use_approved' is distinct from 'true'
    or p->'actor_scope'->>'kind' is distinct from 'SUBJECT_ALLOWLIST_V1'
    or extract(epoch from clock_timestamp())<(p->>'valid_from')::numeric or end_s>(p->>'expires_at')::numeric then
    raise exception 'Exact execution permit unavailable' using errcode='23514';end if;
   policies:=policies||jsonb_build_array(to_jsonb(b));
  end loop;
  perform app_private.ai_verification((a->'verifications'->component->>'id')::uuid,to_timestamp(end_s::double precision));
 end loop;
 if a->'policy'->>'purpose'='OPERATIONAL' and exists(select 1 from app_private.rag_chunk_embeddings e where e.index_id=cfg.ai_rag_index_id and not exists(select 1 from app_private.ai_provider_verifications r where r.provider_id=e.producer_id)) then raise exception 'Unproven original producer' using errcode='23514';end if;
 return jsonb_build_object('policies',proofs||policies,'lineage_policies',app_private.ai_index_verification_policies(cfg.ai_rag_index_id),'scope',scope);
end $$;
alter function app_private.ai_activation_scope(uuid) owner to tn_rag_index_owner;
revoke all on function app_private.ai_activation_scope(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_activation_scope(uuid) to tn_ai_config_owner;

create function app_private.ai_activation_read(cid uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if current_setting('role',true)<>'tn_operations' or not app_private.has_app_role('admin') then raise exception 'Admin required' using errcode='42501';end if;
 begin return app_private.ai_activation_scope(cid);
 exception when check_violation then return jsonb_build_object('available',false);end;
end $$;
alter function app_private.ai_activation_read(uuid) owner to tn_rag_index_owner;
revoke all on function app_private.ai_activation_read(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_activation_read(uuid) to tn_operations;

create function app_private.ai_activate_operation(p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg app_private.operation_configs;epochs jsonb;impact jsonb;before_id uuid;h app_private.ai_operator_policy_heads;
begin
 if current_setting('role',true)<>'tn_operations' or not app_private.has_app_role('admin') then raise exception 'Admin required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(247,9);perform pg_advisory_xact_lock_shared(247,8);
 perform pg_advisory_xact_lock_shared(247,5);perform pg_advisory_xact_lock_shared(247,1);
 select * into cfg from app_private.operation_configs where id=(p->>'id')::uuid;
 select * into h from app_private.ai_operator_policy_heads where environment=cfg.ai_environment;
 select jsonb_build_object('policy_epoch',h.policy_epoch,'catalog_epoch',catalog_epoch,'operation_epoch',operation_epoch) into epochs
  from app_private.ai_operator_policy_heads where environment='_catalog';
 if cfg.status is distinct from 'DRAFT' or cfg.ai_environment is distinct from p->>'environment' or epochs is distinct from p->'expected_epochs' then
  raise exception 'Activation CAS conflict' using errcode='23505';end if;
 impact:=app_private.ai_configuration_impact(cfg.id,'ACTIVATE');
 if (p->>'acknowledged_maximum')::bigint is null or (impact->>'total')::bigint>(p->>'acknowledged_maximum')::bigint then
  raise exception 'Impact acknowledgement required' using errcode='23514';end if;
 perform app_private.ai_activation_scope(cfg.id);
 select id into before_id from app_private.operation_configs where status='ACTIVE';
 update app_private.operation_configs set status='RETIRED' where status='ACTIVE';
 update app_private.operation_configs set status='ACTIVE' where id=cfg.id;
 insert into app_private.audit_events(actor_user_id,processor,action,entity_type,entity_id,details,outcome)
 values(auth.uid(),'tn_operations_api','operation.activated','operation_config',cfg.id,jsonb_build_object('reason_code','CONFIG_ACTIVATED',
  'before_id',before_id,'after_id',cfg.id,'config_sha256',app_private.rag_sha(cfg.settings),'epochs_before',epochs,'impact',impact),'SUCCEEDED');
 return jsonb_build_object('id',cfg.id,'status','ACTIVE','version',cfg.version);
end $$;
alter function app_private.ai_activate_operation(jsonb) owner to tn_ai_config_owner;
revoke all on function app_private.ai_activate_operation(jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_activate_operation(jsonb) to tn_operations;

create function app_private.ai_complete_draft_guard() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.settings->'ai_agent'->>'runtime_status'='VERIFIED_V1' then perform app_private.ai_config_verifications(new.id);end if;
 return new;
end $$;
alter function app_private.ai_complete_draft_guard() owner to tn_rag_index_owner;
revoke all on function app_private.ai_complete_draft_guard() from public,anon,authenticated,service_role;
create trigger ai_complete_draft after insert on app_private.operation_configs for each row execute function app_private.ai_complete_draft_guard();

create or replace function app_private.ai_configuration_immutable() returns trigger language plpgsql
set search_path='' as $$
begin
    if tg_op='DELETE' then raise exception 'Immutable history' using errcode='23514'; end if;
    if tg_table_name='ai_provider_credentials' then
      if old.state='STAGED' and new.state='USABLE' then
        if current_user='tn_ai_config_owner' and to_jsonb(new)-'state'=to_jsonb(old)-'state'
          and exists(select 1 from app_private.ai_provider_verifications r where r.body->>'credential_id'=new.id::text) then return new;end if;
        raise exception 'Guarded credential promotion required' using errcode='23514';
      end if;
    elsif tg_table_name='ai_provider_versions' then
      if old.state='DRAFT' and new.state='VERIFIED' then
        if current_user='tn_ai_config_owner' and to_jsonb(new)-'state'=to_jsonb(old)-'state'
          and exists(select 1 from app_private.ai_provider_verifications r where r.provider_id=new.id) then return new;end if;
        raise exception 'Guarded verification required' using errcode='23514';
      end if;
    end if;

    if tg_table_name='ai_provider_credentials' then
        if (to_jsonb(new)-array['state','wrapped_dek','wrap_nonce','kek_version'])
            is distinct from (to_jsonb(old)-array['state','wrapped_dek','wrap_nonce','kek_version'])
            or (new.state<>old.state and not(old.state in ('STAGED','USABLE') and new.state='REVOKED'))
        then raise exception 'Credential transition forbidden' using errcode='23514'; end if;
    elsif tg_table_name='ai_provider_versions' then
        if to_jsonb(new)-'state' is distinct from to_jsonb(old)-'state'
            or (new.state<>old.state and not(old.state in ('DRAFT','VERIFIED') and new.state in ('RETIRED','REVOKED')))
        then raise exception 'Provider transition forbidden' using errcode='23514'; end if;
    elsif tg_table_name='ai_admin_jobs' then
        if (new.upload_verified_at,new.upload_checksum) is distinct from (old.upload_verified_at,old.upload_checksum) then
            if current_user='tn_rag_index_owner' and old.kind='REINDEX' and old.status='QUEUED'
             and old.upload_verified_at is null and new.upload_verified_at is not null and old.attempt_count=0 and old.provider_calls=0
             and (old.build_request->>'new_source')::boolean and new.upload_checksum ~ '^[a-f0-9]{64}$'
             and to_jsonb(new)-array['upload_verified_at','upload_checksum']=to_jsonb(old)-array['upload_verified_at','upload_checksum'] then return new;end if;
            raise exception 'Upload acknowledgment immutable' using errcode='23514';end if;
        if new.kind='PROVIDER_TEST' and new.status='SUCCEEDED' and (old.status<>'RUNNING' or old.provider_calls<>1 or
            new.result_report->>'outcome' is distinct from 'probe_succeeded' or
            new.result_report->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY') then
            raise exception 'Successful probe requires exact authorized live evidence' using errcode='23514';end if;
        if new.probe_kind is distinct from old.probe_kind or new.probe_schema_sha256 is distinct from old.probe_schema_sha256 then
            if current_user='tn_ai_config_owner' and old.probe_kind='AUTO_V1' and old.status='QUEUED' and old.attempt_count=0
                and old.provider_calls=0 and old.probe_schema_sha256 is null and new.probe_schema_sha256 is not null
                and to_jsonb(new)-array['probe_kind','probe_schema_sha256']=to_jsonb(old)-array['probe_kind','probe_schema_sha256'] then return new;end if;
            raise exception 'Probe contract immutable' using errcode='23514';end if;
        if old.status not in ('QUEUED','RUNNING') or new.provider_calls<old.provider_calls or new.attempt_count<old.attempt_count or
            to_jsonb(new)-array['status','finished_at','result_code','lease_token','lease_until','attempt_count','provider_calls','usage_known','result_report','usage_data']
            is distinct from to_jsonb(old)-array['status','finished_at','result_code','lease_token','lease_until','attempt_count','provider_calls','usage_known','result_report','usage_data'] then
            raise exception 'Admin job transition forbidden' using errcode='23514';end if;
    else
        if to_jsonb(new)-'state' is distinct from to_jsonb(old)-'state' or old.state<>'AVAILABLE'
            or new.state<>'REVOKED' then raise exception 'Policy immutable' using errcode='23514'; end if;
    end if;
    return new;
end $$;

alter function app_private.rag_config(uuid,boolean) rename to rag_config_core;

create or replace function app_private.rag_config_core(cid uuid,historical boolean default false) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare cfg app_private.operation_configs;a jsonb;i app_private.rag_indexes;g jsonb;e jsonb;space jsonb;proof app_private.embedding_space_equivalences;budget app_private.ai_budget_policies;
begin
 select * into cfg from app_private.operation_configs where id=cid;a:=cfg.settings->'ai_agent';
 if cfg.status not in ('ACTIVE','DRAFT','RETIRED') or a->>'version' is distinct from 'ai-v2' or cfg.ai_rag_index_id is distinct from (a->'index'->>'id')::uuid
  or cfg.ai_generation_provider_id is distinct from (a->'providers'->>'generation')::uuid
  or cfg.ai_embedding_provider_id is distinct from (a->'providers'->>'embedding')::uuid
  or cfg.ai_execution_budget_id is distinct from (a->>'execution_budget_id')::uuid
  or cfg.ai_generation_check_id is distinct from (a->'checks'->>'generation')::uuid or cfg.ai_embedding_check_id is distinct from (a->'checks'->>'embedding')::uuid
  or cfg.ai_embedding_equivalence_id is distinct from (a->>'equivalence_id')::uuid then raise exception 'Managed config mismatch' using errcode='23514';end if;
 select * into i from app_private.rag_indexes where id=cfg.ai_rag_index_id;
 if historical then
  g:=app_private.rag_provider_history(cfg.ai_generation_provider_id,cfg.ai_generation_check_id);
  e:=app_private.rag_provider_history(cfg.ai_embedding_provider_id,cfg.ai_embedding_check_id);
 else
  g:=app_private.rag_provider(cfg.ai_generation_provider_id,cfg.ai_generation_check_id);
  e:=app_private.rag_provider(cfg.ai_embedding_provider_id,cfg.ai_embedding_check_id);
 end if;
 space:=app_private.rag_space(e->>'embedding_space_id');
 if not app_private.rag_index_usable(i.id) or i.sha256 is distinct from a->'index'->>'sha256' or i.version is distinct from (a->'index'->>'version')::integer
  or i.corpus_sha256 is distinct from a->'index'->>'corpus_sha256' or i.space_sha256 is distinct from a->'index'->>'space_sha256'
  or i.embedding_space_id is distinct from a->'index'->>'space_id' or i.environment is distinct from cfg.ai_environment
  or a->>'environment' is distinct from cfg.ai_environment or g->>'environment' is distinct from cfg.ai_environment or e->>'environment' is distinct from cfg.ai_environment
  or g->>'purpose' is distinct from 'GENERATION' or e->>'purpose' is distinct from 'EMBEDDING'
  or g->'config'->>'model' is distinct from a->'policy'->>'generation_model'
  or e->'config'->>'model' is distinct from a->'policy'->>'embedding_model' or e->>'embedding_space_id' is distinct from a->'policy'->>'embedding_id'
  or (e->'config'->>'dimensions')::integer is distinct from (a->'policy'->>'dimensions')::integer
  or a->'policy'->>'purpose'<>'TEST' and i.evidence_class is distinct from 'LIVE_COMPATIBILITY'
  or not app_private.rag_equivalent(i.embedding_space_id,e->>'embedding_space_id',cfg.ai_embedding_equivalence_id,i.environment)
  or i.validation->>'retrieval_policy_sha256' is distinct from app_private.rag_sha(jsonb_build_object(
     'top_k',a->'policy'->'top_k','min_similarity',a->'policy'->'min_similarity','space_sha256',i.space_sha256)) then
  raise exception 'Index scale corpus or retrieval review mismatch' using errcode='23514';end if;
 select * into budget from app_private.ai_budget_policies where id=cfg.ai_execution_budget_id;
 if (not historical and budget.state is distinct from 'AVAILABLE') or budget.environment<>cfg.ai_environment or budget.body->>'budget_class'<>'AI_EXECUTION' then
  raise exception 'Execution budget unavailable' using errcode='23514';end if;
 if cfg.ai_embedding_equivalence_id is not null then select * into proof from app_private.embedding_space_equivalences where id=cfg.ai_embedding_equivalence_id;end if;
 return jsonb_build_object('operation',jsonb_build_object('id',cfg.id,'version',cfg.version,'sha256',app_private.rag_sha(cfg.settings),'environment',cfg.ai_environment),
  'generation',g,'embedding',e,'index',to_jsonb(i)-'manifest','space',space,'budget',to_jsonb(budget),'equivalence',to_jsonb(proof),
  'heads',(select to_jsonb(h) from app_private.ai_operator_policy_heads h where environment=cfg.ai_environment),
  'space_ref',app_private.rag_space_ref(e->>'embedding_space_id',cfg.ai_environment),'generation_binding',app_private.rag_binding(g,cfg.ai_generation_check_id),
  'embedding_binding',app_private.rag_binding(e,cfg.ai_embedding_check_id),'generation_check',a->'checks'->'generation','embedding_check',a->'checks'->'embedding');
end $$;

create or replace function app_private.rag_draft(p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare source app_private.operation_configs;cfg app_private.operation_configs;i app_private.rag_indexes;g jsonb;e jsonb;policy jsonb;a jsonb;version_n integer;
begin
 if current_setting('role',true)<>'tn_operations' or not app_private.has_app_role('admin') then raise exception 'Admin required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(247,9);perform pg_advisory_xact_lock_shared(247,8);
 select * into source from app_private.operation_configs where id=(p->>'source_config_id')::uuid;
 select * into i from app_private.rag_indexes where id=(p->'index'->>'id')::uuid;
 g:=app_private.rag_provider((p->>'generation_provider_id')::uuid,(p->>'generation_check_id')::uuid);
 e:=app_private.rag_provider((p->>'embedding_provider_id')::uuid,(p->>'embedding_check_id')::uuid);
 if g->>'purpose' is distinct from 'GENERATION' or e->>'purpose' is distinct from 'EMBEDDING'
  or g->>'environment' is distinct from p->>'environment' or e->>'environment' is distinct from p->>'environment'
  or source.id is null or not app_private.rag_index_usable(i.id) or i.sha256<>p->'index'->>'sha256'
  or i.corpus_sha256<>p->'index'->>'corpus_sha256' or i.space_sha256<>p->'index'->>'space_sha256'
  or i.environment<>p->>'environment' or not app_private.rag_equivalent(i.embedding_space_id,e->>'embedding_space_id',(p->>'equivalence_id')::uuid,i.environment) then
  raise exception 'Draft index incompatible' using errcode='23514';end if;
 policy:=case when source.settings->'ai_agent'->>'version'='ai-v2' then source.settings->'ai_agent'->'policy' else source.settings->'ai_agent' end;
 policy:=policy||jsonb_build_object('generation_model',g->'config'->>'model','embedding_id',e->>'embedding_space_id','embedding_model',e->'config'->>'model',
  'dimensions',(e->'config'->>'dimensions')::integer);
 a:=jsonb_build_object('version','ai-v2','environment',p->>'environment','runtime_status','A6_REQUIRED',
  'providers',jsonb_build_object('generation',p->>'generation_provider_id','embedding',p->>'embedding_provider_id'),
  'checks',jsonb_build_object('generation',p->>'generation_check_id','embedding',p->>'embedding_check_id'),
  'permits',jsonb_build_object('generation',p->>'generation_permit_id','embedding',p->>'embedding_permit_id'),
  'execution_budget_id',p->>'execution_budget_id','index',p->'index','equivalence_id',p->'equivalence_id','policy',policy);
 if p->'generation_verification' is not null and p->'generation_verification'<>'null'::jsonb
   and p->'embedding_verification' is not null and p->'embedding_verification'<>'null'::jsonb then
  a:=a||jsonb_build_object('runtime_status','VERIFIED_V1','verifications',jsonb_build_object(
   'generation',p->'generation_verification','embedding',p->'embedding_verification'));
 end if;
 select coalesce(max(version),0)+1 into version_n from app_private.operation_configs;
 insert into app_private.operation_configs(version,settings,created_by,ai_environment,ai_generation_provider_id,ai_embedding_provider_id,ai_execution_budget_id,
  ai_source_config_id,ai_rag_index_id,ai_embedding_equivalence_id,ai_generation_check_id,ai_embedding_check_id)
 values(version_n,jsonb_set(source.settings,'{ai_agent}',a),auth.uid(),p->>'environment',(p->>'generation_provider_id')::uuid,(p->>'embedding_provider_id')::uuid,
  (p->>'execution_budget_id')::uuid,source.id,i.id,(p->>'equivalence_id')::uuid,(p->>'generation_check_id')::uuid,(p->>'embedding_check_id')::uuid) returning * into cfg;
 perform app_private.rag_audit(i.id,'rag.operation_draft',jsonb_build_object('config_id',cfg.id,'source_id',source.id,'index_sha256',i.sha256));
 return jsonb_build_object('id',cfg.id,'version',cfg.version,'status','DRAFT','activation_blocker','A6_LIVE_ACCEPTANCE_REQUIRED');
end $$;

alter function app_private.rag_provider(uuid,uuid) rename to rag_provider_legacy;
create function app_private.rag_provider(pid uuid,qid uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v app_private.ai_provider_versions;r app_private.ai_provider_verifications;x jsonb;
begin
 select * into v from app_private.ai_provider_versions where id=pid;
 if coalesce(v.config->>'data_scope','OPERATIONAL')<>'TEST' then return app_private.rag_provider_legacy(pid,qid);end if;
 select * into r from app_private.ai_provider_verifications where provider_id=pid and exists(
  select 1 from jsonb_each(body->'checks') kv where kv.value->>'id'=qid::text) order by created_at desc,id desc limit 1;
 x:=app_private.ai_verification(r.id,clock_timestamp(),false);
 if v.state not in ('VERIFIED') or x->'body'->>'data_scope'<>'TEST' then
  raise exception 'TEST verification required' using errcode='23514';end if;
 return to_jsonb(v);
end $$;
alter function app_private.rag_provider(uuid,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_provider(uuid,uuid) from public,anon,authenticated,service_role;

alter function app_private.rag_provider_history(uuid,uuid) rename to rag_provider_history_legacy;
create function app_private.rag_provider_history(pid uuid,qid uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v app_private.ai_provider_versions;r app_private.ai_provider_verifications;x jsonb;
begin
 select * into v from app_private.ai_provider_versions where id=pid;
 if coalesce(v.config->>'data_scope','OPERATIONAL')<>'TEST' then return app_private.rag_provider_history_legacy(pid,qid);end if;
 select * into r from app_private.ai_provider_verifications where provider_id=pid and exists(
  select 1 from jsonb_each(body->'checks') kv where kv.value->>'id'=qid::text) order by created_at desc,id desc limit 1;
 x:=app_private.ai_verification(r.id,clock_timestamp(),true);
 if v.state not in ('VERIFIED','RETIRED') or x->'body'->>'data_scope'<>'TEST' then
  raise exception 'TEST verification required' using errcode='23514';end if;
 return to_jsonb(v);
end $$;
alter function app_private.rag_provider_history(uuid,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_provider_history(uuid,uuid) from public,anon,authenticated,service_role;

create or replace function app_private.rag_original_lineage(index_id uuid,chunk_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((select p.state in ('VERIFIED','RETIRED') and cr.state<>'REVOKED' and (q.status='SUCCEEDED' or p.config->>'data_scope'='TEST' and q.status='FAILED')
  and (coalesce(p.config->>'data_scope','OPERATIONAL')='OPERATIONAL' and q.evidence_class='LIVE_COMPATIBILITY' and q.result_report->>'evidence_class'='LIVE_COMPATIBILITY'
   or p.config->>'data_scope'='TEST' and q.result_code='synthetic_contract_only' and q.result_report->>'evidence_class'='SYNTHETIC_CONTRACT')
  and q.provider_id=p.id and q.pins->>'provider_hash'=p.config_sha256 and q.probe_schema_sha256 is not null
  and sp.state='AVAILABLE' and bp.state='AVAILABLE'
  and extract(epoch from e.produced_at) between (sp.body->>'valid_from')::numeric and (sp.body->>'valid_until')::numeric
  and extract(epoch from e.produced_at) between (bp.body->>'valid_from')::numeric and (bp.body->>'valid_until')::numeric
  and e.vector_sha256=app_private.rag_vector_sha(e.embedding)
  and rc.status='FINISHED' and rc.provider_id=e.producer_id and rc.security_id=e.security_id and rc.budget_id=e.budget_id
  and rc.budget_class='INGESTION' and e.produced_at between rc.authorized_at and rc.deadline_at
  and rc.environment=p.environment and rc.lease_token is not null
  from app_private.rag_chunk_embeddings e join app_private.ai_provider_versions p on p.id=e.producer_id
  join app_private.ai_provider_credentials cr on cr.id=p.credential_id
  join app_private.ai_admin_jobs q on q.id=e.producer_check_id
  join app_private.ai_runtime_calls rc on rc.id=e.call_id
  join app_private.ai_security_policies sp on sp.id=e.security_id join app_private.ai_budget_policies bp on bp.id=e.budget_id
  where e.index_id=$1 and e.chunk_id=$2),false);
$$;

create or replace function app_private.ai_v2_activation_guard() returns trigger language plpgsql set search_path='' as $$
declare a jsonb:=new.settings->'ai_agent';
begin
 if tg_op='UPDATE' and old.settings->'ai_agent'->>'version'='ai-v2' and
  (to_jsonb(new)-'status' is distinct from to_jsonb(old)-'status' or old.status='RETIRED' and new.status<>old.status) then
  raise exception 'V2 historical revision immutable' using errcode='23514';end if;
 if a->>'version'='ai-v2' then
  if new.ai_environment is distinct from a->>'environment' or new.ai_environment is null
   or new.ai_generation_provider_id is distinct from (a->'providers'->>'generation')::uuid
   or new.ai_embedding_provider_id is distinct from (a->'providers'->>'embedding')::uuid
   or new.ai_execution_budget_id is distinct from (a->>'execution_budget_id')::uuid
   or exists(select 1 from jsonb_object_keys(a->'providers') k where k not in ('generation','embedding')) then
   raise exception 'V2 binding mismatch' using errcode='23514';end if;
  if a->>'runtime_status'='A3_A4_UNAVAILABLE' then
   if exists(select 1 from jsonb_object_keys(a) k where k not in ('version','providers','execution_budget_id','runtime_status','environment')) then
    raise exception 'Legacy draft shape mismatch' using errcode='23514';end if;
  elsif a->>'runtime_status' in ('A6_REQUIRED','VERIFIED_V1') then
   if exists(select 1 from jsonb_object_keys(a) k where k not in ('version','providers','execution_budget_id','runtime_status','environment','policy','checks','permits','index','equivalence_id','verifications'))
    or new.ai_rag_index_id is distinct from (a->'index'->>'id')::uuid or new.ai_generation_check_id is distinct from (a->'checks'->>'generation')::uuid
    or new.ai_embedding_check_id is distinct from (a->'checks'->>'embedding')::uuid or new.ai_embedding_equivalence_id is distinct from (a->>'equivalence_id')::uuid
    or a->'policy'->>'version' is distinct from 'ai-v1' then raise exception 'Derived draft shape mismatch' using errcode='23514';end if;
  else raise exception 'Unknown runtime version' using errcode='23514';end if;
  if a->>'runtime_status'='VERIFIED_V1' and tg_op<>'INSERT' and new.status<>'RETIRED' then perform app_private.ai_config_verifications(new.id);end if;
  if new.status='ACTIVE' and (tg_op='INSERT' or current_user<>'tn_ai_config_owner' or current_setting('role',true)<>'tn_operations'
    or a->>'runtime_status' is distinct from 'VERIFIED_V1') then
   raise exception 'Guarded complete activation required' using errcode='23514';end if;
  if new.status='ACTIVE' then perform app_private.ai_activation_scope(new.id);end if;
 end if;
 return new;
end $$;

create or replace function app_private.ai_configuration_command(command text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare h app_private.ai_operator_policy_heads; v app_private.ai_provider_versions;
    c app_private.ai_provider_credentials; b app_private.ai_budget_policies; g app_private.ai_budget_policies;
    source app_private.operation_configs; r jsonb; d jsonb; rid uuid; cid uuid; e text;
    units bigint; n bigint; subject_n bigint; concurrent_n bigint; subject_c bigint;
    window_seconds integer; next_version integer; observed record; observed_impact jsonb;
    subject_id uuid; audit_kind text; before_ref jsonb; source_ref jsonb; before_epochs jsonb;
    verified jsonb; code text;
begin
    if not app_private.has_app_role('admin') then raise exception 'Forbidden' using errcode='42501'; end if;
    perform pg_advisory_xact_lock(247,9);
    e:=p->>'environment';rid:=(p->>'id')::uuid;
    select * into h from app_private.ai_operator_policy_heads where environment=e;
    subject_id:=case when command='ROLLBACK_CONFIG' then (p->>'source_id')::uuid else rid end;
    if command='ROLLBACK_CONFIG' and rid=subject_id then raise exception 'New draft identity required' using errcode='23514'; end if;
    audit_kind:=case when command in ('CREATE_PROVIDER','RETIRE_PROVIDER') then 'PROVIDER'
        when command='REVOKE_CREDENTIAL' then 'CREDENTIAL' when command in ('CREATE_CONFIG','ROLLBACK_CONFIG') then 'CONFIG'
        when command in ('QUEUE_TEST','CANCEL_TEST') then 'JOB' end;
    before_ref:=app_private.ai_configuration_audit_ref(audit_kind,rid);
    if command in ('CREATE_CONFIG','ROLLBACK_CONFIG') then
        source_ref:=app_private.ai_configuration_audit_ref('CONFIG',(p->>'source_id')::uuid); end if;
    select jsonb_build_object('policy_epoch',coalesce(h.policy_epoch,0),'catalog_epoch',catalog_epoch,
        'operation_epoch',operation_epoch) into before_epochs from app_private.ai_operator_policy_heads where environment='_catalog';
    if command in ('RETIRE_PROVIDER','REVOKE_CREDENTIAL','ROLLBACK_CONFIG') then
        select * into observed from app_private.ai_operator_policy_heads where environment='_catalog';
        if (p->'expected_epochs'->>'operation_epoch')::bigint is distinct from observed.operation_epoch
            or (p->'expected_epochs'->>'catalog_epoch')::bigint is distinct from observed.catalog_epoch
            or (p->'expected_epochs'->>'policy_epoch')::bigint is distinct from coalesce(h.policy_epoch,0) then
            raise exception 'Configuration CAS conflict' using errcode='23505'; end if;
        observed_impact:=app_private.ai_configuration_impact(subject_id,case command when 'RETIRE_PROVIDER' then 'RETIRE'
            when 'REVOKE_CREDENTIAL' then 'REVOKE' else 'ROLLBACK' end);
        if (p->>'acknowledged_maximum')::bigint is null or (observed_impact->>'total')::bigint>(p->>'acknowledged_maximum')::bigint then
            raise exception 'Impact acknowledgement required' using errcode='23514'; end if;
    end if;
    if command='CREATE_PROVIDER' then
        d:=p->'config';cid:=(d->>'credential_id')::uuid;
        select coalesce(max(version),0)+1 into next_version from app_private.ai_provider_versions
            where provider_key=(d->>'provider_key')::uuid;
        if (d->>'version')::integer<>next_version or d->>'environment'<>e then
            raise exception 'Provider revision conflict' using errcode='23505'; end if;
        if d->>'parent_id' is not null and not exists(select 1 from app_private.ai_provider_versions
            where id=(d->>'parent_id')::uuid and provider_key=(d->>'provider_key')::uuid and environment=e
            and purpose=d->>'purpose') then raise exception 'Invalid lineage' using errcode='23514'; end if;
        if p ? 'envelope' then
            insert into app_private.ai_provider_credentials(id,provider_key,purpose,base_url,environment,
                binding,ciphertext,nonce,wrapped_dek,wrap_nonce,kek_version,algorithm,created_by)
            values(cid,(d->>'provider_key')::uuid,d->>'purpose',d->>'base_url',e,p->'envelope'->'binding',
                p->'envelope'->>'ciphertext',p->'envelope'->>'nonce',p->'envelope'->>'wrapped_dek',
                p->'envelope'->>'wrap_nonce',p->'envelope'->>'kek_version',p->'envelope'->>'algorithm',auth.uid());
        end if;
        select * into c from app_private.ai_provider_credentials where id=cid;
        if c.id is null or c.state='REVOKED' or c.provider_key<>(d->>'provider_key')::uuid
            or c.purpose<>d->>'purpose' or c.base_url<>d->>'base_url' or c.environment<>e then
            raise exception 'Credential binding mismatch' using errcode='23514'; end if;
        if not exists(select 1 from app_private.ai_security_policies s where s.id=(d->'security_policy_ref'->>'id')::uuid
            and s.state='AVAILABLE' and s.environment=e and s.version=(d->'security_policy_ref'->>'version')::integer
            and s.sha256=d->'security_policy_ref'->>'sha256') then
            raise exception 'Security reference mismatch' using errcode='23514'; end if;
        if d->>'purpose'='EMBEDDING' and not exists(select 1 from app_private.embedding_models m
            where m.id=d->>'embedding_space_id' and m.dimensions=(d->>'dimensions')::integer
            and m.model_name=d->>'model') then raise exception 'Embedding registry mismatch' using errcode='23514'; end if;
        insert into app_private.ai_provider_versions(id,provider_key,version,environment,parent_id,purpose,
            credential_id,security_id,embedding_space_id,config,canonical_config,config_sha256,created_by)
        values(rid,(d->>'provider_key')::uuid,next_version,e,(d->>'parent_id')::uuid,d->>'purpose',cid,
            (d->'security_policy_ref'->>'id')::uuid,d->>'embedding_space_id',d,p->>'canonical_config',
            p->>'sha256',auth.uid());
        r:=jsonb_build_object('id',rid,'version',next_version,'state','DRAFT','config_fingerprint',p->>'sha256',
            'credential_id',cid,'credential_configured',true,'credential_display','********');
    elsif command in ('RETIRE_PROVIDER','REVOKE_CREDENTIAL') then
        if command='RETIRE_PROVIDER' then
            update app_private.ai_provider_versions set state='RETIRED' where id=rid and environment=e
                and state in ('DRAFT','VERIFIED');
        else
            update app_private.ai_provider_credentials set state='REVOKED' where id=rid and environment=e
                and state in ('STAGED','USABLE');
        end if;
        if not found then raise exception 'Resource unavailable' using errcode='23514'; end if;
        r:=jsonb_build_object('id',rid,'state',case command when 'RETIRE_PROVIDER' then 'RETIRED' else 'REVOKED' end);
    elsif command in ('CREATE_CONFIG','ROLLBACK_CONFIG') then
        select * into source from app_private.operation_configs where id=(p->>'source_id')::uuid
            and (ai_environment is null or ai_environment=e);
        if source.id is null then raise exception 'Config missing' using errcode='23514'; end if;
        if command='ROLLBACK_CONFIG' then
            perform app_private.ai_validate_rollback_source(source.id,e);
            d:=source.settings;
        else
            if p->'bindings'->>'version'<>'ai-v2' then raise exception 'V2 required' using errcode='23514'; end if;
            d:=source.settings||jsonb_build_object('ai_agent',p->'bindings');
        end if;
        select coalesce(max(version),0)+1 into next_version from app_private.operation_configs;
        insert into app_private.operation_configs(id,version,settings,created_by,
            ai_generation_provider_id,ai_embedding_provider_id,ai_execution_budget_id,ai_environment,ai_source_config_id,ai_rag_index_id,ai_embedding_equivalence_id,ai_generation_check_id,ai_embedding_check_id)
            values(rid,next_version,d,auth.uid(),(d->'ai_agent'->'providers'->>'generation')::uuid,
                (d->'ai_agent'->'providers'->>'embedding')::uuid,(d->'ai_agent'->>'execution_budget_id')::uuid,e,source.id,(d->'ai_agent'->'index'->>'id')::uuid,(d->'ai_agent'->>'equivalence_id')::uuid,(d->'ai_agent'->'checks'->>'generation')::uuid,(d->'ai_agent'->'checks'->>'embedding')::uuid);
        r:=jsonb_build_object('id',rid,'version',next_version,'status','DRAFT','source_config_id',source.id);
    elsif command='QUEUE_TEST' then
        verified:=app_private.ai_validate_test_admission(p);
        insert into app_private.ai_admin_jobs(id,kind,actor_id,environment,provider_id,credential_id,security_id,
            guard_security_id,budget_id,guard_budget_id,evidence_class,pins,request_hash,permit_id,reserved_units,
            unit_definition_id,deadline_at) values(rid,'PROVIDER_TEST',auth.uid(),e,(p->>'provider_id')::uuid,
            (verified->>'credential_id')::uuid,(verified->>'security_id')::uuid,(verified->>'guard_security_id')::uuid,
            (p->>'budget_id')::uuid,(verified->>'guard_budget_id')::uuid,'LIVE_COMPATIBILITY',verified->'pins',
            p->>'request_hash',(p->>'permit_id')::uuid,(p->>'reserved_units')::bigint,
            verified->>'unit_definition_id',(verified->>'deadline_at')::timestamptz);
        r:=jsonb_build_object('id',rid,'status','QUEUED','execution_available',false,'blocker','A3_WORKER_NOT_IMPLEMENTED');
    elsif command='CANCEL_TEST' then
        update app_private.ai_admin_jobs set status='CANCELLED',finished_at=clock_timestamp(),result_code='cancelled'
            where id=rid and actor_id=auth.uid() and environment=e and status='QUEUED';
        if not found then raise exception 'Job unavailable' using errcode='23514'; end if;
        r:=jsonb_build_object('id',rid,'status','CANCELLED');
    else raise exception 'Unsupported command' using errcode='23514'; end if;
    code:=case command when 'CREATE_PROVIDER' then 'PROVIDER_REVISION_CREATED' when 'RETIRE_PROVIDER' then 'PROVIDER_RETIRED'
        when 'REVOKE_CREDENTIAL' then 'CREDENTIAL_REVOKED' when 'CREATE_CONFIG' then 'CONFIG_DRAFT_CREATED'
        when 'ROLLBACK_CONFIG' then 'CONFIG_ROLLBACK_DRAFT_CREATED' when 'QUEUE_TEST' then 'PROVIDER_TEST_ADMITTED'
        when 'CANCEL_TEST' then 'PROVIDER_TEST_CANCELLED' end;
    update app_private.ai_operator_policy_heads set catalog_epoch=catalog_epoch+1;
    insert into app_private.audit_events(actor_user_id,action,entity_type,entity_id,details,outcome)
        values(auth.uid(),'ai_configuration_'||lower(command),'ai_configuration',rid,
            jsonb_build_object('environment',e,'reason_code',code,'before',before_ref,'source',source_ref,
                'after',app_private.ai_configuration_audit_ref(audit_kind,rid),'epochs_before',before_epochs,
                'epochs_after',(select jsonb_build_object('policy_epoch',coalesce(h.policy_epoch,0),
                    'catalog_epoch',catalog_epoch,'operation_epoch',operation_epoch)
                    from app_private.ai_operator_policy_heads where environment='_catalog')),'SUCCEEDED');
    return r;
end $$;

create function app_private.rag_config(cid uuid,historical boolean default false) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;cfg app_private.operation_configs;
begin
 select * into cfg from app_private.operation_configs where id=cid;
 if cfg.status is distinct from 'ACTIVE' then raise exception 'Active configuration required' using errcode='23514';end if;
 result:=app_private.rag_config_core(cid,historical);
 if cfg.settings->'ai_agent'->>'runtime_status'='VERIFIED_V1' then
  result:=result||jsonb_build_object('verification_policies',app_private.ai_config_verifications(cid,historical),'lineage_policies',app_private.ai_index_verification_policies(cfg.ai_rag_index_id));
 end if;
 return result;
end $$;
alter function app_private.rag_config(uuid,boolean) owner to tn_rag_index_owner;
revoke all on function app_private.rag_config(uuid,boolean) from public,anon,authenticated,service_role;

alter function app_private.rag_guards(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,bigint,text) rename to rag_guards_core;
create function app_private.rag_guards(pid uuid,actor uuid,bid uuid,gbid uuid,gsid uuid,permit_id uuid,
 start_at timestamptz,end_at timestamptz,units bigint,cls text) returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;r app_private.ai_provider_verifications;v app_private.ai_provider_versions;x jsonb;
begin
 result:=app_private.rag_guards_core(pid,actor,bid,gbid,gsid,permit_id,start_at,end_at,units,cls);
 select * into v from app_private.ai_provider_versions where id=pid;
 select * into r from app_private.ai_provider_verifications where provider_id=pid order by created_at desc,id desc limit 1;
 if r.id is not null then
  x:=app_private.ai_verification(r.id,end_at);
  result:=result||jsonb_build_object('verification_policies',x->'policies');
 elsif v.config->>'data_scope'='TEST' then raise exception 'TEST verification required' using errcode='23514';end if;
 return result;
end $$;
alter function app_private.rag_guards(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,bigint,text) owner to tn_rag_index_owner;
revoke all on function app_private.rag_guards(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,bigint,text) from public,anon,authenticated,service_role;

create function app_private.ai_acceptance_read(p jsonb) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare proof_body jsonb;policies jsonb;
begin
 if current_setting('role',true)<>'tn_operations' or not app_private.has_app_role('admin') then raise exception 'Admin required' using errcode='42501';end if;
 proof_body:=app_private.ai_acceptance_evidence((p->>'provider_id')::uuid,(p->>'security_id')::uuid,(p->>'acceptance_id')::uuid,clock_timestamp());
 select jsonb_agg(x.row) into policies from (
  select to_jsonb(s) as row from app_private.ai_security_policies s where proof_body->'policy_ids' ? s.id::text
  union all select to_jsonb(b) from app_private.ai_budget_policies b where proof_body->'policy_ids' ? b.id::text) x;
 return jsonb_build_object('body',proof_body,'policies',policies);
end $$;
alter function app_private.ai_acceptance_read(jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.ai_acceptance_read(jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_acceptance_read(jsonb) to tn_operations;
grant select on app_private.ai_provider_verifications to tn_operations;
create policy admin_verification on app_private.ai_provider_verifications for select to tn_operations using(app_private.has_app_role('admin'));
create or replace function app_private.rag_history_config(cid uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare scope jsonb;security_rows jsonb;
begin
 if current_setting('role',true) not in ('tn_agents','tn_learning') or not app_private.has_app_role('learner') then
  raise exception 'Historical reader required' using errcode='42501';end if;
 begin scope:=app_private.rag_config(cid,true);
 exception when check_violation then return jsonb_build_object('unavailable',true);end;
 -- Only the signed security proofs pinned to this exact, currently ACTIVE config.
 select jsonb_agg(jsonb_build_object('id',s.id,'state',s.state,'document',s.document,
  'sha256',s.sha256,'signing_key_id',s.signing_key_id,'signature',s.signature) order by s.id)
  into security_rows from app_private.ai_security_policies s
  where s.id in ((scope->'generation'->>'security_id')::uuid,(scope->'embedding'->>'security_id')::uuid);
 return jsonb_build_object('operation',scope->'operation',
  'generation',jsonb_build_object('security_id',scope->'generation'->'security_id'),
  'embedding',jsonb_build_object('security_id',scope->'embedding'->'security_id'),
  'generation_binding',scope->'generation_binding','embedding_binding',scope->'embedding_binding',
  'space_ref',scope->'space_ref','index',jsonb_build_object('id',scope->'index'->'id',
   'version',scope->'index'->'version','sha256',scope->'index'->'sha256','environment',scope->'index'->'environment',
   'corpus_sha256',scope->'index'->'corpus_sha256','embedding_space_id',scope->'index'->'embedding_space_id',
   'space_sha256',scope->'index'->'space_sha256'),
  'budget',jsonb_build_object('id',scope->'budget'->'id','version',scope->'budget'->'version',
   'sha256',scope->'budget'->'sha256','environment',scope->'budget'->'environment'),
  'equivalence',case when scope->'equivalence'->>'id' is null then 'null'::jsonb else
   jsonb_build_object('id',scope->'equivalence'->'id','version',scope->'equivalence'->'version',
    'sha256',scope->'equivalence'->'sha256','environment',scope->'equivalence'->'environment') end,
  'lineage_policies',coalesce(scope->'lineage_policies','[]'::jsonb),'verification_policies',coalesce(scope->'verification_policies','[]'::jsonb),'security_policies',coalesce(security_rows,'[]'::jsonb));
end $$;

create function app_private.ai_index_verification_policies(iid uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare item record;x jsonb;policies jsonb:='[]';
begin
 for item in select r.id,min(e.produced_at) as produced_at,min(r.created_at) as verified_at from app_private.rag_chunk_embeddings e
  join app_private.ai_provider_verifications r on r.provider_id=e.producer_id where e.index_id=iid group by r.id loop
  if item.verified_at>item.produced_at then raise exception 'Post-production approval cannot backfill lineage' using errcode='23514';end if;
  x:=app_private.ai_verification(item.id,item.produced_at);
  policies:=policies||(x->'policies');
 end loop;
 return policies;
end $$;
alter function app_private.ai_index_verification_policies(uuid) owner to tn_rag_index_owner;
revoke all on function app_private.ai_index_verification_policies(uuid) from public,anon,authenticated,service_role;

alter function app_private.rag_original_lineage(uuid,uuid) rename to rag_original_lineage_core;
create function app_private.rag_original_lineage(index_id uuid,chunk_id uuid) returns boolean language plpgsql stable security definer set search_path='' as $$
declare entry app_private.rag_chunk_embeddings;v app_private.ai_provider_verifications;proof jsonb;
begin
 if not app_private.rag_original_lineage_core($1,$2) then return false;end if;
 select * into entry from app_private.rag_chunk_embeddings e where e.index_id=$1 and e.chunk_id=$2;
 select * into v from app_private.ai_provider_verifications where provider_id=entry.producer_id;
 if v.id is null then return true;end if;
 if v.created_at>entry.produced_at then return false;end if;
 begin proof:=app_private.ai_verification(v.id,entry.produced_at);
 exception when check_violation then return false;end;
 return exists(select 1 from jsonb_each(proof->'body'->'checks') j where j.value->>'id'=entry.producer_check_id::text);
end $$;
alter function app_private.rag_original_lineage(uuid,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_original_lineage(uuid,uuid) from public,anon,authenticated,service_role;

create or replace function app_private.rag_ai_context(r app_private.ai_runs,purpose text) returns jsonb language plpgsql security definer set search_path='' as $$
declare scope jsonb;a jsonb;v jsonb;g jsonb;budget_units integer;pid uuid;gsid uuid;gbid uuid;
begin
 scope:=app_private.rag_run_scope(r);a:=r.model_config->'policy';
 if purpose not in ('GENERATION','EMBEDDING') then raise exception 'Purpose required' using errcode='23514';end if;
 v:=case purpose when 'GENERATION' then scope->'generation' else scope->'embedding' end;
 pid:=(case purpose when 'GENERATION' then a->'permits'->>'generation' else a->'permits'->>'embedding' end)::uuid;
 budget_units:=(r.provider_reservation->>(case purpose when 'GENERATION' then 'generation_units' else 'embedding_units' end))::integer;
 gsid:=(r.provider_reservation->>'guard_security_id')::uuid;gbid:=(r.provider_reservation->>'guard_budget_id')::uuid;
 if budget_units is null or budget_units<1 then raise exception 'Managed reservation missing' using errcode='23514';end if;
 g:=app_private.rag_guards((v->>'id')::uuid,auth.uid(),r.provider_budget_id,gbid,gsid,pid,r.created_at,r.deadline_at,budget_units,'AI_EXECUTION');
 g:=g||jsonb_build_object('lineage_policies',coalesce(scope->'lineage_policies','[]'::jsonb));
 perform app_private.rag_quota(g,auth.uid(),0,'AI_EXECUTION',false);
 return jsonb_build_object('job',to_jsonb(r),'actor',auth.uid(),'class','AI_EXECUTION','provider',v,'guards',g,'space',scope->'space','space_ref',scope->'space_ref','permit_id',pid,
  'budget_id',r.provider_budget_id,'security_id',v->>'security_id','now',clock_timestamp(),
  'embedding_registry',(select to_jsonb(m) from app_private.embedding_models m where id=v->>'embedding_space_id'));
end $$;
create or replace function app_private.ai_window_quota() returns trigger
language plpgsql security definer set search_path='' as $$
declare p jsonb; owner_id uuid; window_start timestamptz; units numeric; n bigint;
begin
    -- Legacy pre-Phase-8 jobs retain their original reservation semantics.
    if not new.model_config ? 'policy' then return new; end if;
    perform pg_advisory_xact_lock(247,3);
    select settings->'ai_agent' into p from app_private.operation_configs where status='ACTIVE';
    if new.model_config->'policy' is distinct from p then raise exception 'Missing or incompatible AI quota policy' using errcode='23514';end if;
    if p->>'version'='ai-v2' then p:=p->'policy';end if;
    if p is null or not p ?& array['version','quota_window_seconds','reservation_units',
       'user_quota_units','global_quota_units','user_max_jobs','global_max_jobs']
       then
        raise exception 'Missing or incompatible AI quota policy' using errcode='23514'; end if;
    if (p->>'quota_window_seconds')::integer<60 or new.reserved_budget<>(p->>'reservation_units')::numeric
       or new.reserved_budget<=0 then raise exception 'Invalid AI reservation envelope' using errcode='23514'; end if;
    select user_id into owner_id from app_private.learner_goals where id=new.goal_id;
    if owner_id is distinct from auth.uid() or not app_private.has_app_role('learner') then
        raise exception 'Active owner required' using errcode='42501'; end if;
    window_start:=clock_timestamp()-make_interval(secs=>(p->>'quota_window_seconds')::integer);
    select coalesce(sum(reserved_budget),0),count(*) into units,n from app_private.ai_runs
        where created_at>=window_start;
    if units+new.reserved_budget>(p->>'global_quota_units')::numeric or n+1>(p->>'global_max_jobs')::integer then
        raise exception 'AI global window quota exceeded' using errcode='23514'; end if;
    select coalesce(sum(r.reserved_budget),0),count(*) into units,n from app_private.ai_runs r
        join app_private.learner_goals g on g.id=r.goal_id where g.user_id=owner_id and r.created_at>=window_start;
    if units+new.reserved_budget>(p->>'user_quota_units')::numeric or n+1>(p->>'user_max_jobs')::integer then
        raise exception 'AI owner window quota exceeded' using errcode='23514'; end if;
    return new;
end $$;
create or replace function app_private.ai_lease_guard() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if not new.model_config ? 'policy' then return new; end if;
    if new.status='RUNNING' and old.status='QUEUED' then
        if new.attempt_count<>old.attempt_count+1 or new.lease_until<=clock_timestamp()
           or new.lease_until>new.deadline_at or new.deadline_at<=clock_timestamp()
           or (case when new.model_config->'policy'->>'version'='ai-v2' then new.model_config->'policy'->'policy'->>'max_claims' else new.model_config->'policy'->>'max_claims' end) is null
           or new.attempt_count>(case when new.model_config->'policy'->>'version'='ai-v2' then new.model_config->'policy'->'policy'->>'max_claims' else new.model_config->'policy'->>'max_claims' end)::integer then
            raise exception 'Invalid AI claim' using errcode='23514'; end if;
    elsif new.attempt_count<>old.attempt_count then
        raise exception 'Attempt count only advances on claim' using errcode='23514';
    end if;
    if old.status='RUNNING' and new.status='QUEUED' and old.lease_until>clock_timestamp() then
        raise exception 'Live AI lease cannot be stolen' using errcode='23514'; end if;
    if old.status='RUNNING' and new.status in ('SUCCEEDED','FALLBACK') and
        (old.lease_until<=clock_timestamp() or old.deadline_at<=clock_timestamp()
        or old.lease_token is distinct from new.lease_token) then
        raise exception 'Expired AI finalization' using errcode='23514'; end if;
    return new;
end $$;
commit;
