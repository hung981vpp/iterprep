begin;
-- A2 only. No keys, passwords, runtime v2 resolver, worker or placeholder RAG indexes.
create role tn_ai_config_owner nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
create role tn_ai_registry_owner nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
create role tn_ai_policy_operator nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
create role tn_operations_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
create role tn_ai_policy_operator_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
grant tn_operations to tn_operations_api with inherit false, set true;
grant tn_ai_policy_operator to tn_ai_policy_operator_api with inherit false, set true;
grant connect on database postgres to tn_operations_api,tn_ai_policy_operator_api;
grant usage on schema app_private,auth to tn_ai_config_owner,tn_ai_registry_owner,tn_ai_policy_operator;
grant execute on function app_private.has_app_role(text) to tn_ai_config_owner;

-- Signed documents retain exact canonical bytes. PostgreSQL verifies the stored digest;
-- the separate operator tool AND every consuming API verify Ed25519 against mounted trust.
do $$ declare t text; begin
    foreach t in array array['ai_security_policies','ai_budget_policies'] loop
        execute format('create table app_private.%I (
            id uuid primary key,policy_key uuid not null,version integer not null check(version>0),
            environment text not null check(environment ~ ''^[a-z][a-z0-9_-]{0,31}$''),
            document text not null check(octet_length(document)<=32768),
            body jsonb not null check(jsonb_typeof(body)=''object''),
            sha256 text not null check(sha256=encode(pg_catalog.sha256(convert_to(document,''UTF8'')),''hex'')),
            signing_key_id text not null,signature text not null,
            state text not null default ''AVAILABLE'' check(state in (''AVAILABLE'',''REVOKED'')),
            created_at timestamptz not null default clock_timestamp(),
            unique(environment,policy_key,version),
            check(body=document::jsonb),check(body->>''schema_version''=''1''),
            check((body->>''id'')::uuid=id),check((body->>''policy_key'')::uuid=policy_key),
            check((body->>''version'')::integer=version),check(body->>''environment''=environment))',t);
    end loop;
end $$;
alter table app_private.ai_security_policies add check(body->>'kind'='SECURITY');
alter table app_private.ai_budget_policies add check(body->>'kind'='BUDGET' and
    body->>'budget_class' in ('PROVIDER_TEST','AI_EXECUTION','INGESTION'));
create table app_private.ai_operator_policy_heads (
    environment text primary key,security_id uuid references app_private.ai_security_policies(id),
    test_budget_id uuid references app_private.ai_budget_policies(id),
    execution_budget_id uuid references app_private.ai_budget_policies(id),
    ingestion_budget_id uuid references app_private.ai_budget_policies(id),
    policy_epoch bigint not null default 0 check(policy_epoch>=0),
    catalog_epoch bigint not null default 0 check(catalog_epoch>=0),
    operation_epoch bigint not null default 0 check(operation_epoch>=0)
);
create table app_private.ai_provider_credentials (
    id uuid primary key,provider_key uuid not null,purpose text not null check(purpose in ('GENERATION','EMBEDDING')),
    base_url text not null,environment text not null,
    binding jsonb not null,
    ciphertext text not null check(length(ciphertext) between 24 and 24000),
    nonce text not null check(length(nonce)=16),wrapped_dek text not null check(length(wrapped_dek)=64),
    wrap_nonce text not null check(length(wrap_nonce)=16),kek_version text not null,
    algorithm text not null check(algorithm='AES_256_GCM_V1'),
    state text not null default 'STAGED' check(state in ('STAGED','USABLE','REVOKED')),
    created_by uuid not null references public.profiles(id),created_at timestamptz not null default clock_timestamp(),
    check(binding=jsonb_build_object('credential_id',id,'provider_key',provider_key,'purpose',purpose,
          'base_url',base_url,'environment',environment,'format',1))
);
create index ai_credential_binding on app_private.ai_provider_credentials(provider_key,purpose,environment);
create table app_private.ai_provider_versions (
    id uuid primary key,provider_key uuid not null,version integer not null check(version>0),
    environment text not null,parent_id uuid references app_private.ai_provider_versions(id),
    purpose text not null check(purpose in ('GENERATION','EMBEDDING')),
    credential_id uuid not null references app_private.ai_provider_credentials(id),
    security_id uuid not null references app_private.ai_security_policies(id),
    embedding_space_id text references app_private.embedding_models(id),
    config jsonb not null check(jsonb_typeof(config)='object'),canonical_config text not null,
    config_sha256 text not null check(config_sha256=encode(pg_catalog.sha256(convert_to(canonical_config,'UTF8')),'hex')),
    state text not null default 'DRAFT' check(state in ('DRAFT','VERIFIED','RETIRED','REVOKED')),
    created_by uuid not null references public.profiles(id),created_at timestamptz not null default clock_timestamp(),
    unique(provider_key,version),check(config=canonical_config::jsonb),
    check((purpose='EMBEDDING')=(embedding_space_id is not null))
);
create index ai_provider_catalog on app_private.ai_provider_versions(environment,created_at desc,id desc);
create index ai_provider_credential on app_private.ai_provider_versions(credential_id);
create index ai_provider_security on app_private.ai_provider_versions(security_id);
create index ai_provider_parent on app_private.ai_provider_versions(parent_id);
create index ai_provider_space on app_private.ai_provider_versions(embedding_space_id);
create table app_private.ai_admin_jobs (
    id uuid primary key,kind text not null check(kind='PROVIDER_TEST'),
    actor_id uuid not null references public.profiles(id),environment text not null,
    provider_id uuid not null references app_private.ai_provider_versions(id),
    credential_id uuid not null references app_private.ai_provider_credentials(id),
    security_id uuid not null references app_private.ai_security_policies(id),
    guard_security_id uuid not null references app_private.ai_security_policies(id),
    budget_id uuid not null references app_private.ai_budget_policies(id),
    guard_budget_id uuid not null references app_private.ai_budget_policies(id),
    operation_config_id uuid check(operation_config_id is null),
    evidence_class text not null check(evidence_class='LIVE_COMPATIBILITY'),
    pins jsonb not null,request_hash text not null,permit_id uuid not null,
    reserved_units bigint not null check(reserved_units>0),unit_definition_id text not null,
    status text not null default 'QUEUED' check(status in ('QUEUED','FAILED','EXPIRED','CANCELLED')),
    -- A3 will add execution/lease transitions. A2 cannot fabricate live verification.
    deadline_at timestamptz not null,created_at timestamptz not null default clock_timestamp(),
    finished_at timestamptz,usage_known boolean not null default true,
    provider_calls integer not null default 0 check(provider_calls=0),
    result_code text check(result_code in ('cancelled','deadline_expired','policy_revoked')),
    check((status='QUEUED')=(finished_at is null))
);
create index ai_admin_budget_window on app_private.ai_admin_jobs(environment,created_at);
create index ai_admin_actor_window on app_private.ai_admin_jobs(actor_id,created_at);
create index ai_admin_provider on app_private.ai_admin_jobs(provider_id);
create index ai_admin_credentials on app_private.ai_admin_jobs(credential_id);
create index ai_admin_security on app_private.ai_admin_jobs(security_id);
create index ai_admin_guard_security on app_private.ai_admin_jobs(guard_security_id);
create index ai_admin_budget on app_private.ai_admin_jobs(budget_id);
create index ai_admin_guard_budget on app_private.ai_admin_jobs(guard_budget_id);
create index ai_admin_queue on app_private.ai_admin_jobs(deadline_at,id) where status='QUEUED';
alter table app_private.request_receipts add column integrity_key_version text;
alter table app_private.operation_configs
    add column ai_environment text,
    add column ai_generation_provider_id uuid references app_private.ai_provider_versions(id),
    add column ai_embedding_provider_id uuid references app_private.ai_provider_versions(id),
    add column ai_execution_budget_id uuid references app_private.ai_budget_policies(id);
create index operation_generation_provider on app_private.operation_configs(ai_generation_provider_id);
create index operation_embedding_provider on app_private.operation_configs(ai_embedding_provider_id);
create index operation_execution_budget on app_private.operation_configs(ai_execution_budget_id);
-- Operator has no user identity; reuse immutable audit records for operator replay.
create unique index ai_operator_replay on app_private.audit_events(processor,(details->>'operation_id'))
    where action='ai_operator_command';

-- Explicit privilege tables. Neither role owns tables nor has BYPASSRLS.
do $$ declare t text; begin
    foreach t in array array['ai_security_policies','ai_budget_policies','ai_operator_policy_heads',
        'ai_provider_versions','ai_provider_credentials','ai_admin_jobs'] loop
        execute format('alter table app_private.%I enable row level security',t);
        execute format('revoke all on app_private.%I from public,anon,authenticated,service_role',t);
    end loop;
    foreach t in array array['ai_security_policies','ai_budget_policies','ai_operator_policy_heads'] loop
        execute format('grant select on app_private.%I to tn_operations,tn_ai_config_owner,tn_ai_registry_owner',t);
        execute format('grant insert,update on app_private.%I to tn_ai_registry_owner',t);
        execute format('create policy admin_read on app_private.%I for select to tn_operations using(app_private.has_app_role(''admin''))',t);
        execute format('create policy config_read on app_private.%I for select to tn_ai_config_owner using(app_private.has_app_role(''admin''))',t);
        execute format('create policy operator_store on app_private.%I to tn_ai_registry_owner using(true) with check(true)',t);
    end loop;
    foreach t in array array['ai_provider_versions','ai_provider_credentials','ai_admin_jobs'] loop
        execute format('grant select,insert,update on app_private.%I to tn_ai_config_owner',t);
        execute format('create policy config_store on app_private.%I to tn_ai_config_owner using(app_private.has_app_role(''admin'')) with check(app_private.has_app_role(''admin''))',t);
    end loop;
    foreach t in array array['ai_provider_versions','ai_admin_jobs'] loop
        execute format('grant select on app_private.%I to tn_operations',t);
        execute format('create policy admin_read on app_private.%I for select to tn_operations using(app_private.has_app_role(''admin''))',t);
    end loop;
end $$;
grant select(id,provider_key,purpose,base_url,environment,binding,wrapped_dek,wrap_nonce,kek_version,state)
    on app_private.ai_provider_credentials to tn_ai_registry_owner;
grant update(wrapped_dek,wrap_nonce,kek_version) on app_private.ai_provider_credentials to tn_ai_registry_owner;
create policy operator_wrapper on app_private.ai_provider_credentials to tn_ai_registry_owner using(true) with check(true);
grant update(catalog_epoch,operation_epoch) on app_private.ai_operator_policy_heads to tn_ai_config_owner;
create policy config_epochs on app_private.ai_operator_policy_heads for update to tn_ai_config_owner
    using(app_private.has_app_role('admin')) with check(app_private.has_app_role('admin'));
grant select on app_private.embedding_models,app_private.operation_configs to tn_ai_config_owner;
grant insert,update on app_private.operation_configs to tn_ai_config_owner;
create policy config_operation on app_private.operation_configs to tn_ai_config_owner
    using(app_private.has_app_role('admin')) with check(app_private.has_app_role('admin'));
grant select,insert on app_private.request_receipts to tn_ai_config_owner;
create policy config_receipt on app_private.request_receipts to tn_ai_config_owner
    using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
grant insert on app_private.audit_events to tn_ai_config_owner,tn_ai_registry_owner;
grant select on app_private.audit_events to tn_ai_registry_owner;
create policy config_audit on app_private.audit_events for insert to tn_ai_config_owner
    with check(actor_user_id=(select auth.uid()) and app_private.has_app_role('admin'));
create policy operator_audit_insert on app_private.audit_events for insert to tn_ai_registry_owner
    with check(actor_user_id is null and processor='tn_ai_policy_operator_api');
create policy operator_audit_read on app_private.audit_events for select to tn_ai_registry_owner
    using(processor='tn_ai_policy_operator_api' and action='ai_operator_command');

-- Immutable payload, terminal state and no synthetic promotion guards.
create function app_private.ai_configuration_immutable() returns trigger language plpgsql
set search_path='' as $$
begin
    if tg_op='DELETE' then raise exception 'Immutable history' using errcode='23514'; end if;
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
        if old.status<>'QUEUED' or new.status='QUEUED'
            or to_jsonb(new)-array['status','finished_at','result_code'] is distinct from
                to_jsonb(old)-array['status','finished_at','result_code']
        then raise exception 'Admin job transition forbidden' using errcode='23514'; end if;
    else
        if to_jsonb(new)-'state' is distinct from to_jsonb(old)-'state' or old.state<>'AVAILABLE'
            or new.state<>'REVOKED' then raise exception 'Policy immutable' using errcode='23514'; end if;
    end if;
    return new;
end $$;
do $$ declare t text; begin
    foreach t in array array['ai_provider_credentials','ai_provider_versions','ai_admin_jobs',
                            'ai_security_policies','ai_budget_policies'] loop
        execute format('create trigger immutable before update or delete on app_private.%I for each row execute function app_private.ai_configuration_immutable()',t);
    end loop;
end $$;

-- No ai-v2 ACTIVE path before A3/A4 and live evidence. Legacy v1 is unchanged.
create function app_private.ai_v2_activation_guard() returns trigger language plpgsql
set search_path='' as $$
begin
    if tg_op='UPDATE' and old.settings->'ai_agent'->>'version'='ai-v2' and
        (new.settings is distinct from old.settings or new.ai_generation_provider_id is distinct from old.ai_generation_provider_id
         or new.ai_embedding_provider_id is distinct from old.ai_embedding_provider_id
         or new.ai_execution_budget_id is distinct from old.ai_execution_budget_id or new.ai_environment is distinct from old.ai_environment) then
        raise exception 'V2 revision immutable' using errcode='23514';
    end if;
    if new.settings->'ai_agent'->>'version'='ai-v2' and
        (new.ai_environment is distinct from new.settings->'ai_agent'->>'environment'
        or new.ai_environment is null
        or new.ai_generation_provider_id is distinct from (new.settings->'ai_agent'->'providers'->>'generation')::uuid
        or new.ai_embedding_provider_id is distinct from (new.settings->'ai_agent'->'providers'->>'embedding')::uuid
        or new.ai_execution_budget_id is distinct from (new.settings->'ai_agent'->>'execution_budget_id')::uuid
        or exists(select 1 from jsonb_object_keys(new.settings->'ai_agent') k where k not in
            ('version','providers','execution_budget_id','runtime_status','environment'))
        or exists(select 1 from jsonb_object_keys(new.settings->'ai_agent'->'providers') k where k not in ('generation','embedding'))
        or new.settings->'ai_agent'->>'runtime_status' is distinct from 'A3_A4_UNAVAILABLE') then
        raise exception 'V2 binding mismatch' using errcode='23514';
    end if;
    if new.status='ACTIVE' and new.settings->'ai_agent'->>'version'='ai-v2' then
        raise exception 'AI v2 runtime unavailable' using errcode='23514';
    end if;
    return new;
end $$;
create trigger ai_v2_activation before insert or update on app_private.operation_configs
    for each row execute function app_private.ai_v2_activation_guard();
-- Every operation mutation participates in the same monotonic catalog observation.
create function app_private.ai_operation_epochs() returns trigger language plpgsql security definer
set search_path='' as $$
begin
    update app_private.ai_operator_policy_heads set catalog_epoch=catalog_epoch+1,
        operation_epoch=operation_epoch+case when tg_op='INSERT' then
            case when new.status='ACTIVE' then 1 else 0 end
            when tg_op='DELETE' then case when old.status='ACTIVE' then 1 else 0 end
            else case when old.status is distinct from new.status and
                (old.status='ACTIVE' or new.status='ACTIVE') then 1 else 0 end end;
    return null;
end $$;
alter function app_private.ai_operation_epochs() owner to tn_ai_registry_owner;
create trigger z_ai_operation_epochs after insert or update or delete on app_private.operation_configs
    for each row execute function app_private.ai_operation_epochs();
revoke all on function app_private.ai_configuration_immutable(),app_private.ai_v2_activation_guard(),
    app_private.ai_operation_epochs() from public,anon,authenticated,service_role;

-- Reserved observation row exists before operator bootstrap.
insert into app_private.ai_operator_policy_heads(environment) values('_catalog');
create function app_private.ai_credential_metadata(credential uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r jsonb;
begin
    if not app_private.has_app_role('admin') then raise exception 'Forbidden' using errcode='42501'; end if;
    select jsonb_build_object('id',id,'provider_key',provider_key,'purpose',purpose,'base_url',base_url,
        'environment',environment,'state',state,'configured',true,'display','********') into r
        from app_private.ai_provider_credentials where id=credential;
    return r;
end $$;
alter function app_private.ai_credential_metadata(uuid) owner to tn_ai_config_owner;
revoke all on function app_private.ai_credential_metadata(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_credential_metadata(uuid) to tn_operations;

create function app_private.ai_operator_command(command text,env text,expected_epoch bigint,
    operation_id uuid,request_hash text,p jsonb) returns jsonb language plpgsql security definer
set search_path='' as $$
declare prior jsonb; h app_private.ai_operator_policy_heads; r jsonb; t text; d jsonb;
    rid uuid; previous_version integer; w record; head_id uuid;
begin
    if session_user<>'tn_ai_policy_operator_api' or env !~ '^[a-z][a-z0-9_-]{0,31}$'
        or request_hash !~ '^[a-f0-9]{64}$' then raise exception 'Forbidden' using errcode='42501'; end if;
    perform pg_advisory_xact_lock(247,9);
    select details into prior from app_private.audit_events
        where processor='tn_ai_policy_operator_api' and action='ai_operator_command'
        and details->>'operation_id'=operation_id::text;
    if found then
        if prior->>'request_hash'<>request_hash then raise exception 'Replay conflict' using errcode='23505'; end if;
        return prior->'result';
    end if;
    insert into app_private.ai_operator_policy_heads(environment) values(env) on conflict do nothing;
    select * into h from app_private.ai_operator_policy_heads where environment=env for update;
    if h.policy_epoch<>expected_epoch then raise exception 'Policy epoch conflict' using errcode='23505'; end if;
    if command in ('REGISTER_SECURITY','REGISTER_BUDGET') then
        t:=case command when 'REGISTER_SECURITY' then 'ai_security_policies' else 'ai_budget_policies' end;
        d:=(p->>'document')::jsonb;rid:=(d->>'id')::uuid;
        if d->>'environment'<>env or d->>'schema_version'<>'1' or
            d->>'kind'<>(case command when 'REGISTER_SECURITY' then 'SECURITY' else 'BUDGET' end)
            or (d->>'valid_until')::bigint<=extract(epoch from clock_timestamp()) then
            raise exception 'Invalid policy' using errcode='23514'; end if;
        execute format('select coalesce(max(version),0) from app_private.%I where policy_key=$1 and environment=$2',t)
            into previous_version using (d->>'policy_key')::uuid,env;
        if (d->>'version')::integer<=previous_version then raise exception 'Nonmonotonic policy' using errcode='23505'; end if;
        if command='REGISTER_BUDGET' and exists(select 1 from app_private.ai_budget_policies b
            where b.environment=env and b.body->>'budget_class'=d->>'budget_class'
            and b.body->>'unit_definition_id'<>d->>'unit_definition_id') then
            raise exception 'Unit conversion requires review' using errcode='23514'; end if;
        execute format('insert into app_private.%I(id,policy_key,version,environment,document,body,sha256,signing_key_id,signature)
            values($1,$2,$3,$4,$5,$6,$7,$8,$9)',t) using rid,(d->>'policy_key')::uuid,
            (d->>'version')::integer,env,p->>'document',d,p->>'sha256',p->>'signing_key_id',p->>'signature';
    elsif command in ('HEAD_SECURITY','HEAD_BUDGET','REVOKE_SECURITY','REVOKE_BUDGET') then
        t:=case when command like '%SECURITY' then 'ai_security_policies' else 'ai_budget_policies' end;
        rid:=(p->>'id')::uuid;
        execute format('select body from app_private.%I where id=$1 and environment=$2 and state=''AVAILABLE''',t)
            into d using rid,env;
        if d is null then raise exception 'Policy unavailable' using errcode='23514'; end if;
        if command like 'REVOKE%' then
            execute format('update app_private.%I set state=''REVOKED'' where id=$1',t) using rid;
        else
            if (d->>'valid_until')::bigint<=extract(epoch from clock_timestamp()) or
                (d->>'valid_from')::bigint>extract(epoch from clock_timestamp()) then
                raise exception 'Policy expired' using errcode='23514'; end if;
            if command='HEAD_SECURITY' then head_id:=h.security_id;
            else head_id:=case d->>'budget_class' when 'PROVIDER_TEST' then h.test_budget_id
                when 'AI_EXECUTION' then h.execution_budget_id else h.ingestion_budget_id end; end if;
            if head_id is not null then
                execute format('select version from app_private.%I where id=$1',t) into previous_version using head_id;
                if previous_version>=(d->>'version')::integer then
                    raise exception 'Higher head version required' using errcode='23505'; end if;
            end if;
            update app_private.ai_operator_policy_heads set
                security_id=case when command='HEAD_SECURITY' then rid else security_id end,
                test_budget_id=case when command='HEAD_BUDGET' and d->>'budget_class'='PROVIDER_TEST' then rid else test_budget_id end,
                execution_budget_id=case when command='HEAD_BUDGET' and d->>'budget_class'='AI_EXECUTION' then rid else execution_budget_id end,
                ingestion_budget_id=case when command='HEAD_BUDGET' and d->>'budget_class'='INGESTION' then rid else ingestion_budget_id end
                where environment=env;
        end if;
    elsif command='REWRAP' then
        rid:=(p->>'id')::uuid;
        select id,environment,wrapped_dek,kek_version into w from app_private.ai_provider_credentials where id=rid for update;
        if not found or w.environment<>env or w.wrapped_dek<>p->>'expected_wrapped_dek'
            or w.kek_version=p->>'kek_version' then raise exception 'Wrapper conflict' using errcode='23505'; end if;
        update app_private.ai_provider_credentials set wrapped_dek=p->>'wrapped_dek',
            wrap_nonce=p->>'wrap_nonce',kek_version=p->>'kek_version' where id=rid;
    else raise exception 'Unknown operator command' using errcode='23514'; end if;
    update app_private.ai_operator_policy_heads set policy_epoch=policy_epoch+1 where environment=env;
    update app_private.ai_operator_policy_heads set catalog_epoch=catalog_epoch+1;
    r:=jsonb_build_object('id',rid,'policy_epoch',h.policy_epoch+1,'action',command);
    insert into app_private.audit_events(processor,action,entity_type,entity_id,details,outcome)
        values('tn_ai_policy_operator_api','ai_operator_command','ai_policy',rid,
        jsonb_build_object('operation_id',operation_id,'request_hash',request_hash,'reason_code',command,'result',r),'SUCCEEDED');
    return r;
end $$;
alter function app_private.ai_operator_command(text,text,bigint,uuid,text,jsonb) owner to tn_ai_registry_owner;
revoke all on function app_private.ai_operator_command(text,text,bigint,uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_operator_command(text,text,bigint,uuid,text,jsonb) to tn_ai_policy_operator;

create function app_private.ai_operator_read(resource text,identity text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r jsonb;
begin
    if session_user<>'tn_ai_policy_operator_api' then raise exception 'Forbidden' using errcode='42501'; end if;
    if resource='RECEIPT' then
        select details into r from app_private.audit_events where processor='tn_ai_policy_operator_api'
            and action='ai_operator_command' and details->>'operation_id'=identity;
    elsif resource='WRAPPER' then
        select jsonb_build_object('id',id,'binding',binding,'wrapped_dek',wrapped_dek,
            'wrap_nonce',wrap_nonce,'kek_version',kek_version) into r
            from app_private.ai_provider_credentials where id=identity::uuid;
    elsif resource='HEAD' then
        select to_jsonb(h) into r from app_private.ai_operator_policy_heads h where environment=identity;
    elsif resource='SECURITY' then
        select to_jsonb(s) into r from app_private.ai_security_policies s where id=identity::uuid;
    elsif resource='BUDGET' then
        select to_jsonb(b) into r from app_private.ai_budget_policies b where id=identity::uuid;
    else raise exception 'Unsupported read' using errcode='23514'; end if;
    return r;
end $$;
alter function app_private.ai_operator_read(text,text) owner to tn_ai_registry_owner;
revoke all on function app_private.ai_operator_read(text,text) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_operator_read(text,text) to tn_ai_policy_operator;

create function app_private.ai_configuration_command(command text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare h app_private.ai_operator_policy_heads; v app_private.ai_provider_versions;
    c app_private.ai_provider_credentials; b app_private.ai_budget_policies; g app_private.ai_budget_policies;
    source app_private.operation_configs; r jsonb; d jsonb; rid uuid; cid uuid; e text;
    units bigint; n bigint; subject_n bigint; concurrent_n bigint; subject_c bigint;
    window_seconds integer; next_version integer; observed record; observed_impact jsonb;
begin
    if not app_private.has_app_role('admin') then raise exception 'Forbidden' using errcode='42501'; end if;
    perform pg_advisory_xact_lock(247,9);
    e:=p->>'environment';rid:=(p->>'id')::uuid;
    select * into h from app_private.ai_operator_policy_heads where environment=e;
    if command in ('RETIRE_PROVIDER','REVOKE_CREDENTIAL','ROLLBACK_CONFIG') then
        select * into observed from app_private.ai_operator_policy_heads where environment='_catalog';
        if (p->'expected_epochs'->>'operation_epoch')::bigint is distinct from observed.operation_epoch
            or (p->'expected_epochs'->>'catalog_epoch')::bigint is distinct from observed.catalog_epoch
            or (p->'expected_epochs'->>'policy_epoch')::bigint is distinct from coalesce(h.policy_epoch,0) then
            raise exception 'Configuration CAS conflict' using errcode='23505'; end if;
        observed_impact:=app_private.ai_configuration_impact(rid,case command when 'RETIRE_PROVIDER' then 'RETIRE'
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
            if source.settings->'ai_agent'->>'version' is distinct from 'ai-v2' then
                raise exception 'V2 source required' using errcode='23514'; end if;
            for cid in select trim(both '"' from value::text)::uuid
                from jsonb_each(source.settings->'ai_agent'->'providers') loop
                if not exists(select 1 from app_private.ai_provider_versions pv join app_private.ai_provider_credentials pc
                    on pc.id=pv.credential_id where pv.id=cid and pv.state='VERIFIED' and pc.state='USABLE') then
                    raise exception 'Rollback reference unavailable' using errcode='23514'; end if;
            end loop;
            d:=source.settings;
        else
            if p->'bindings'->>'version'<>'ai-v2' then raise exception 'V2 required' using errcode='23514'; end if;
            d:=source.settings||jsonb_build_object('ai_agent',p->'bindings');
        end if;
        select coalesce(max(version),0)+1 into next_version from app_private.operation_configs;
        insert into app_private.operation_configs(id,version,settings,created_by,
            ai_generation_provider_id,ai_embedding_provider_id,ai_execution_budget_id,ai_environment)
            values(rid,next_version,d,auth.uid(),(d->'ai_agent'->'providers'->>'generation')::uuid,
                (d->'ai_agent'->'providers'->>'embedding')::uuid,(d->'ai_agent'->>'execution_budget_id')::uuid,e);
        r:=jsonb_build_object('id',rid,'version',next_version,'status','DRAFT');
    elsif command='QUEUE_TEST' then
        perform pg_advisory_xact_lock(247,10);
        select * into v from app_private.ai_provider_versions where id=(p->>'provider_id')::uuid and environment=e;
        select * into c from app_private.ai_provider_credentials where id=v.credential_id;
        if v.id is null or v.state not in ('DRAFT','VERIFIED') or c.state='REVOKED' then
            raise exception 'Provider unavailable' using errcode='23514'; end if;
        if h.security_id is null or h.test_budget_id is null then raise exception 'Bootstrap missing' using errcode='23514'; end if;
        if exists(select 1 from app_private.ai_security_policies s where s.id in (h.security_id,v.security_id)
            and (s.state<>'AVAILABLE' or (s.body->>'valid_until')::bigint<extract(epoch from clock_timestamp())
                or not(s.body->'allowed_base_urls' ? (v.config->>'base_url')))) then
            raise exception 'Security unavailable' using errcode='23514'; end if;
        select * into b from app_private.ai_budget_policies where id=(p->>'budget_id')::uuid and environment=e;
        select * into g from app_private.ai_budget_policies where id=h.test_budget_id;
        if b.id is null or b.state<>'AVAILABLE' or g.state<>'AVAILABLE' or
            b.body->>'budget_class'<>'PROVIDER_TEST' or g.body->>'budget_class'<>'PROVIDER_TEST' or
            b.body->>'unit_definition_id'<>g.body->>'unit_definition_id' then
            raise exception 'Budget unavailable' using errcode='23514'; end if;
        if p->'pins'->>'provider_id' is distinct from v.id::text or
            p->'pins'->>'provider_hash' is distinct from v.config_sha256 or
            p->'pins'->>'credential_id' is distinct from c.id::text then
            raise exception 'Admin job pin mismatch' using errcode='23514'; end if;
        units:=(p->>'reserved_units')::bigint;
        if units<1 then raise exception 'Invalid reservation' using errcode='23514'; end if;
        for d in select b.body union all select g.body loop
            if (d->>'valid_from')::bigint>extract(epoch from clock_timestamp()) or
                (d->>'valid_until')::bigint<extract(epoch from clock_timestamp()) or
                units>(d->>'max_reservation_units')::bigint or (p->>'deadline_seconds')::integer<1 or
                (p->>'deadline_seconds')::integer>(d->>'deadline_seconds')::integer or
                not exists(select 1 from jsonb_array_elements(d->'permits') permit
                    where permit->>'id'=p->>'permit_id' and permit->>'provider_id'=v.id::text
                    and permit->>'purpose'=v.purpose and (permit->>'max_units')::bigint>=units
                    and (permit->>'expires_at')::bigint>=extract(epoch from clock_timestamp())+(p->>'deadline_seconds')::integer
                    and permit->>'backend_access_approved'='true' and permit->>'data_use_approved'='true')
            then raise exception 'Live permit missing' using errcode='23514'; end if;
        end loop;
        -- Stable environment/class ledger: no policy-key/version reset. Unknown usage
        -- retains the entire reservation; expired/cancelled rows remain in window sums.
        window_seconds:=greatest((b.body->>'window_seconds')::integer,(g.body->>'window_seconds')::integer);
        select coalesce(sum(reserved_units) filter(where created_at>clock_timestamp()-make_interval(secs=>window_seconds)),0),
            coalesce(sum(reserved_units) filter(where actor_id=auth.uid() and created_at>clock_timestamp()-make_interval(secs=>window_seconds)),0),
            count(*) filter(where status='QUEUED' and deadline_at>clock_timestamp()),
            count(*) filter(where actor_id=auth.uid() and status='QUEUED' and deadline_at>clock_timestamp())
            into n,subject_n,concurrent_n,subject_c from app_private.ai_admin_jobs where environment=e;
        if n+units>least((b.body->>'global_units')::bigint,(g.body->>'global_units')::bigint)
            or subject_n+units>least((b.body->>'subject_units')::bigint,(g.body->>'subject_units')::bigint)
            or concurrent_n>=least((b.body->>'global_concurrent')::integer,(g.body->>'global_concurrent')::integer)
            or subject_c>=least((b.body->>'subject_concurrent')::integer,(g.body->>'subject_concurrent')::integer) then
            raise exception 'Admin test quota exceeded' using errcode='PT429'; end if;
        insert into app_private.ai_admin_jobs(id,kind,actor_id,environment,provider_id,credential_id,security_id,
            guard_security_id,budget_id,guard_budget_id,evidence_class,pins,request_hash,permit_id,reserved_units,
            unit_definition_id,deadline_at) values(rid,'PROVIDER_TEST',auth.uid(),e,v.id,c.id,v.security_id,
            h.security_id,b.id,g.id,'LIVE_COMPATIBILITY',p->'pins',p->>'request_hash',(p->>'permit_id')::uuid,
            units,b.body->>'unit_definition_id',clock_timestamp()+make_interval(secs=>(p->>'deadline_seconds')::integer));
        r:=jsonb_build_object('id',rid,'status','QUEUED','execution_available',false,'blocker','A3_WORKER_NOT_IMPLEMENTED');
    elsif command='CANCEL_TEST' then
        update app_private.ai_admin_jobs set status='CANCELLED',finished_at=clock_timestamp(),result_code='cancelled'
            where id=rid and actor_id=auth.uid() and environment=e and status='QUEUED';
        if not found then raise exception 'Job unavailable' using errcode='23514'; end if;
        r:=jsonb_build_object('id',rid,'status','CANCELLED');
    else raise exception 'Unsupported command' using errcode='23514'; end if;
    update app_private.ai_operator_policy_heads set catalog_epoch=catalog_epoch+1;
    insert into app_private.audit_events(actor_user_id,action,entity_type,entity_id,details,outcome)
        values(auth.uid(),'ai_configuration_'||lower(command),'ai_configuration',rid,
            jsonb_build_object('environment',e),'SUCCEEDED');
    return r;
end $$;
alter function app_private.ai_configuration_command(text,jsonb) owner to tn_ai_config_owner;
revoke all on function app_private.ai_configuration_command(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_configuration_command(text,jsonb) to tn_operations;
comment on role tn_operations_api is 'A2 Admin API only; LOGIN/password provisioned outside migrations.';
comment on role tn_ai_policy_operator_api is 'Signed-policy and encrypted-DEK wrapper commands only; no credential payload SELECT.';

create policy provider_embedding_read on app_private.embedding_models for select to tn_ai_config_owner,tn_operations
    using(app_private.has_app_role('admin'));
grant select on app_private.embedding_models to tn_operations;
-- Only aggregate impact counts, never rows/context. Existing v1 references also count.
grant select(id,status,model_config) on app_private.ai_runs to tn_ai_config_owner;
grant select(id,status,ai_run_id) on app_private.learning_plans to tn_ai_config_owner;
create policy provider_job_impact on app_private.ai_runs for select to tn_ai_config_owner using(app_private.has_app_role('admin'));
create policy provider_plan_impact on app_private.learning_plans for select to tn_ai_config_owner using(app_private.has_app_role('admin'));
create function app_private.ai_configuration_impact(target uuid,impact_action text) returns jsonb language plpgsql
security definer set search_path='' as $$
declare n bigint; plans bigint; tests bigint;
begin
    if not app_private.has_app_role('admin') then raise exception 'Forbidden' using errcode='42501'; end if;
    select count(*) into n from app_private.ai_runs r where r.status in ('QUEUED','RUNNING')
        and (impact_action='ACTIVATE' or r.model_config->>'provider_id'=target::text or
            r.model_config->>'credential_id'=target::text);
    select count(*) into plans from app_private.learning_plans p join app_private.ai_runs r on r.id=p.ai_run_id
        where p.status in ('DRAFT','ACTIVE') and (impact_action='ACTIVATE' or
            r.model_config->>'provider_id'=target::text or r.model_config->>'credential_id'=target::text);
    select count(*) into tests from app_private.ai_admin_jobs j where j.status='QUEUED' and
        (j.provider_id=target or j.credential_id=target);
    return jsonb_build_object('learner_jobs',n,'plans',plans,'admin_jobs',tests,'total',n+plans+tests);
end $$;
alter function app_private.ai_configuration_impact(uuid,text) owner to tn_ai_config_owner;
revoke all on function app_private.ai_configuration_impact(uuid,text) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_configuration_impact(uuid,text) to tn_operations;

-- Bounded operator maintenance; no credential/context/answer payload access.
grant select(id,status,deadline_at) on app_private.ai_admin_jobs to tn_ai_registry_owner;
grant update(status,finished_at,result_code) on app_private.ai_admin_jobs to tn_ai_registry_owner;
create policy registry_expiry on app_private.ai_admin_jobs to tn_ai_registry_owner using(true) with check(true);
create function app_private.ai_expire_admin_jobs(batch_size integer) returns integer
language plpgsql security definer set search_path='' as $$
declare n integer;
begin
    if session_user<>'tn_ai_policy_operator_api' or batch_size not between 1 and 100 then
        raise exception 'Forbidden' using errcode='42501'; end if;
    perform pg_advisory_xact_lock(247,9);
    perform pg_advisory_xact_lock(247,10);
    with expired as (select id from app_private.ai_admin_jobs where status='QUEUED'
        and deadline_at<=clock_timestamp() order by deadline_at,id limit batch_size for update skip locked)
    update app_private.ai_admin_jobs j set status='EXPIRED',finished_at=clock_timestamp(),result_code='deadline_expired'
        from expired e where j.id=e.id;
    get diagnostics n=row_count;
    if n>0 then
        insert into app_private.audit_events(processor,action,entity_type,entity_id,details,outcome)
        values('tn_ai_policy_operator_api','ai_admin_expiry','ai_admin_job',gen_random_uuid(),
            jsonb_build_object('expired_count',n),'SUCCEEDED');
    end if;
    return n;
end $$;
alter function app_private.ai_expire_admin_jobs(integer) owner to tn_ai_registry_owner;
revoke all on function app_private.ai_expire_admin_jobs(integer) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_expire_admin_jobs(integer) to tn_ai_policy_operator;

create index ai_heads_security on app_private.ai_operator_policy_heads(security_id);
create index ai_heads_test_budget on app_private.ai_operator_policy_heads(test_budget_id);
create index ai_heads_execution_budget on app_private.ai_operator_policy_heads(execution_budget_id);
create index ai_heads_ingestion_budget on app_private.ai_operator_policy_heads(ingestion_budget_id);
create index ai_credentials_creator on app_private.ai_provider_credentials(created_by);
create index ai_provider_creator on app_private.ai_provider_versions(created_by);
commit;
