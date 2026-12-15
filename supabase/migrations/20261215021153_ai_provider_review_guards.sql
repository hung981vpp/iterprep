begin;
-- F01-F04 additive local upgrade. Historical policy bodies/jobs stay immutable.
-- No provider execution, verification/activation path or derived RAG tables.
alter table app_private.operation_configs add column ai_source_config_id uuid
    references app_private.operation_configs(id);
create index operation_source_config on app_private.operation_configs(ai_source_config_id);
create index ai_admin_permit_lifetime on app_private.ai_admin_jobs(permit_id);
create index ai_budget_permit_identity on app_private.ai_budget_policies using gin((body->'permits'));
do $$ declare c record; begin
    for c in select conname from pg_constraint where conrelid='app_private.ai_budget_policies'::regclass
        and contype='c' and pg_get_constraintdef(oid) like '%schema_version%' loop
        execute format('alter table app_private.ai_budget_policies drop constraint %I',c.conname);
    end loop;
end $$;
alter table app_private.ai_budget_policies add constraint ai_budget_schema_version
    check(body->>'schema_version' in ('1','2'));

create function app_private.ai_permit_revision_guard() returns trigger language plpgsql
security definer set search_path='' as $$
declare permit jsonb; previous jsonb;
begin
    -- Legacy rows can be retained/restored as history, never admitted by v2 checks.
    if new.body->>'schema_version'<>'2' then return new; end if;
    perform pg_advisory_xact_lock(247,9);
    perform pg_advisory_xact_lock(247,10);
    if jsonb_typeof(new.body->'permits') is distinct from 'array' or jsonb_array_length(new.body->'permits')>100 then
        raise exception 'Invalid permits' using errcode='23514'; end if;
    if (select count(distinct v->>'id')<>count(*) or count(distinct v->>'authorization_ref')<>count(*)
        from jsonb_array_elements(new.body->'permits') v) then raise exception 'Duplicate permit grants' using errcode='23514'; end if;
    for permit in select value from jsonb_array_elements(new.body->'permits') loop
        if not (permit ?& array['id','provider_id','candidate_sha256','environment','model','purpose','actor_scope',
            'evidence_class','valid_from','expires_at','max_calls','max_units','unit_definition_id','authorization_ref',
            'backend_access_approved','data_use_approved']) or
            permit->>'max_calls' is null or permit->>'max_units' is null or
            permit->>'valid_from' is null or permit->>'expires_at' is null then
            raise exception 'Incomplete permit' using errcode='23514'; end if;
        if permit->>'unit_definition_id' is distinct from new.body->>'unit_definition_id' or
            permit->>'environment' is distinct from new.environment or
            permit->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY' or
            permit->>'candidate_sha256' !~ '^[a-f0-9]{64}$' or
            permit->>'authorization_ref' is null or permit->>'actor_scope' is null or
            permit->'actor_scope'->>'kind' is distinct from 'ADMIN_ALLOWLIST_V1' or
            jsonb_typeof(permit->'actor_scope'->'actor_ids') is distinct from 'array' or
            jsonb_array_length(permit->'actor_scope'->'actor_ids') not between 1 and 100 or
            (permit->>'max_calls')::bigint<1 or (permit->>'max_units')::bigint<1 or
            (permit->>'expires_at')::bigint <= (permit->>'valid_from')::bigint then
            raise exception 'Invalid permit scope' using errcode='23514'; end if;
        for previous in select old_permit from app_private.ai_budget_policies prior_policy,
            lateral jsonb_array_elements(prior_policy.body->'permits') old_permit
            where ((prior_policy.body->'permits') @> jsonb_build_array(jsonb_build_object('id',permit->>'id')) or
                (prior_policy.environment=new.environment and (prior_policy.body->'permits') @>
                    jsonb_build_array(jsonb_build_object('authorization_ref',permit->>'authorization_ref'))))
            and (old_permit->>'id'=permit->>'id' or
                (prior_policy.environment=new.environment and old_permit->>'authorization_ref'=permit->>'authorization_ref')) loop
            if previous is distinct from permit then
                raise exception 'Permit authorization is immutable across policies' using errcode='23505'; end if;
        end loop;
    end loop;
    return new;
end $$;
alter function app_private.ai_permit_revision_guard() owner to tn_ai_registry_owner;
revoke all on function app_private.ai_permit_revision_guard() from public,anon,authenticated,service_role;
create trigger a1_permit_identity before insert on app_private.ai_budget_policies
    for each row execute function app_private.ai_permit_revision_guard();

create function app_private.ai_validate_test_admission(p jsonb) returns jsonb language plpgsql
security definer set search_path='' as $$
declare v app_private.ai_provider_versions; c app_private.ai_provider_credentials;
    h app_private.ai_operator_policy_heads; b app_private.ai_budget_policies; g app_private.ai_budget_policies;
    s app_private.ai_security_policies; d jsonb; permit jsonb; grant_permit jsonb; pins jsonb;
    now_at timestamptz:=clock_timestamp(); deadline timestamptz; units bigint; seconds integer;
    window_seconds integer; used bigint; calls bigint; n bigint; subject_n bigint; concurrent_n bigint; subject_c bigint;
begin
    if not app_private.has_app_role('admin') then raise exception 'Forbidden' using errcode='42501'; end if;
    perform pg_advisory_xact_lock(247,9);
    perform pg_advisory_xact_lock(247,10);
    now_at:=clock_timestamp(); deadline:=(p->>'deadline_at')::timestamptz;
    seconds:=(p->>'deadline_seconds')::integer; units:=(p->>'reserved_units')::bigint;
    if seconds is null or deadline is null or deadline<=now_at or seconds not between 1 and 300 or
        deadline>now_at+make_interval(secs=>seconds) or units is null or units<1 then
        raise exception 'Invalid proposed deadline or reservation' using errcode='23514'; end if;
    select * into v from app_private.ai_provider_versions where id=(p->>'provider_id')::uuid and environment=p->>'environment';
    select * into c from app_private.ai_provider_credentials where id=v.credential_id;
    select * into h from app_private.ai_operator_policy_heads where environment=p->>'environment';
    if v.id is null or v.state not in ('DRAFT','VERIFIED') or c.state='REVOKED' or
        c.environment<>v.environment or c.purpose<>v.purpose or c.base_url<>v.config->>'base_url' or
        c.provider_key<>v.provider_key then raise exception 'Provider unavailable' using errcode='23514'; end if;
    if h.security_id is null or h.test_budget_id is null then raise exception 'Bootstrap missing' using errcode='23514'; end if;
    for s in select * from app_private.ai_security_policies where id in (v.security_id,h.security_id) loop
        if s.environment<>v.environment or s.state<>'AVAILABLE' or
            (s.body->>'valid_from')::numeric>extract(epoch from now_at) or
            (s.body->>'valid_until')::numeric<extract(epoch from deadline) or
            not(s.body->'allowed_base_urls' ? (v.config->>'base_url')) or
            not(s.body->'allowed_profiles' ? (v.config->>'profile')) or
            exists(select 1 from jsonb_each_text(v.config->'limits') l
                where (s.body->'limits'->>l.key)::numeric < l.value::numeric) then
            raise exception 'Security policy does not cover deadline or scope' using errcode='23514'; end if;
    end loop;
    if not exists(select 1 from app_private.ai_security_policies where id=v.security_id and
        version=(v.config->'security_policy_ref'->>'version')::integer and sha256=v.config->'security_policy_ref'->>'sha256'
        and environment=v.config->'security_policy_ref'->>'environment') then
        raise exception 'Pinned security mismatch' using errcode='23514'; end if;
    select * into b from app_private.ai_budget_policies where id=(p->>'budget_id')::uuid;
    select * into g from app_private.ai_budget_policies where id=h.test_budget_id;
    if b.id is null or g.id is null or b.body->>'unit_definition_id'<>g.body->>'unit_definition_id' then
        raise exception 'Budget unavailable' using errcode='23514'; end if;
    for d in select to_jsonb(b) union all select to_jsonb(g) loop
        if not(d->'body' ?& array['valid_from','valid_until','budget_class','unit_definition_id','max_reservation_units',
            'deadline_seconds','global_units','subject_units','global_concurrent','subject_concurrent','window_seconds','permits']) or
            d->>'environment'<>v.environment or d->>'state'<>'AVAILABLE' or
            d->'body'->>'schema_version' is distinct from '2' or
            d->'body'->>'budget_class' is distinct from 'PROVIDER_TEST' or
            (d->'body'->>'valid_from')::numeric>extract(epoch from now_at) or
            (d->'body'->>'valid_until')::numeric<extract(epoch from deadline) or
            units>(d->'body'->>'max_reservation_units')::bigint or
            seconds>(d->'body'->>'deadline_seconds')::integer then
            raise exception 'Budget does not cover deadline or reservation' using errcode='23514'; end if;
        select value into permit from jsonb_array_elements(d->'body'->'permits') where value->>'id'=p->>'permit_id';
        if permit is null or permit->>'provider_id' is distinct from v.id::text or
            permit->>'candidate_sha256' is distinct from v.config_sha256 or permit->>'model' is distinct from v.config->>'model' or
            permit->>'environment' is distinct from v.environment or permit->>'purpose' is distinct from v.purpose or
            permit->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY' or
            permit->>'unit_definition_id' is distinct from d->'body'->>'unit_definition_id' or
            permit->'actor_scope'->>'kind' is distinct from 'ADMIN_ALLOWLIST_V1' or
            not(permit->'actor_scope'->'actor_ids' ? auth.uid()::text) or
            (permit->>'valid_from')::numeric>extract(epoch from now_at) or
            (permit->>'expires_at')::numeric<extract(epoch from deadline) or
            permit->>'backend_access_approved' is distinct from 'true' or
            permit->>'data_use_approved' is distinct from 'true' then
            raise exception 'Live permit does not cover exact scope and deadline' using errcode='23514'; end if;
        if permit->>'max_calls' is null or permit->>'max_units' is null or permit->>'valid_from' is null
            or permit->>'expires_at' is null or (permit->>'max_calls')::bigint<1 or (permit->>'max_units')::bigint<1 then
            raise exception 'Incomplete permit authorization' using errcode='23514'; end if;
        if grant_permit is not null and grant_permit is distinct from permit then
            raise exception 'Permit definition changed' using errcode='23505'; end if;
        grant_permit:=permit;
    end loop;
    -- Lifetime reservation, not rolling window or current policy ID. Cancellation,
    -- expiry, retry/new job keys and policy replacement never refund this grant.
    select count(*),coalesce(sum(reserved_units),0) into calls,used from app_private.ai_admin_jobs
        where permit_id=(p->>'permit_id')::uuid;
    if calls+1>(grant_permit->>'max_calls')::bigint or used+units>(grant_permit->>'max_units')::bigint then
        raise exception 'Cumulative permit authorization exhausted' using errcode='PT429'; end if;
    window_seconds:=greatest((b.body->>'window_seconds')::integer,(g.body->>'window_seconds')::integer);
    select coalesce(sum(reserved_units) filter(where created_at>now_at-make_interval(secs=>window_seconds)),0),
        coalesce(sum(reserved_units) filter(where actor_id=auth.uid() and created_at>now_at-make_interval(secs=>window_seconds)),0),
        count(*) filter(where status='QUEUED' and deadline_at>now_at),
        count(*) filter(where actor_id=auth.uid() and status='QUEUED' and deadline_at>now_at)
        into n,subject_n,concurrent_n,subject_c from app_private.ai_admin_jobs where environment=v.environment;
    if n+units>least((b.body->>'global_units')::bigint,(g.body->>'global_units')::bigint) or
        subject_n+units>least((b.body->>'subject_units')::bigint,(g.body->>'subject_units')::bigint) or
        concurrent_n>=least((b.body->>'global_concurrent')::integer,(g.body->>'global_concurrent')::integer) or
        subject_c>=least((b.body->>'subject_concurrent')::integer,(g.body->>'subject_concurrent')::integer) then
        raise exception 'Admin test quota exceeded' using errcode='PT429'; end if;
    pins:=jsonb_build_object('provider_id',v.id,'provider_hash',v.config_sha256,'credential_id',c.id);
    for d in select to_jsonb(sv) from app_private.ai_security_policies sv where id in (v.security_id,h.security_id) loop
        if (d->>'id')::uuid=v.security_id then
            pins:=pins||jsonb_build_object('security',jsonb_build_object('id',d->'id','version',d->'version','sha256',d->'sha256','environment',d->'environment')); end if;
        if (d->>'id')::uuid=h.security_id then
            pins:=pins||jsonb_build_object('security_guard',jsonb_build_object('id',d->'id','version',d->'version','sha256',d->'sha256','environment',d->'environment')); end if;
    end loop;
    pins:=pins||jsonb_build_object('budget',jsonb_build_object('id',b.id,'version',b.version,'sha256',b.sha256,'environment',b.environment),
        'budget_guard',jsonb_build_object('id',g.id,'version',g.version,'sha256',g.sha256,'environment',g.environment));
    if p->'pins' is distinct from pins then raise exception 'Admin job pins mismatch' using errcode='23514'; end if;
    return jsonb_build_object('pins',pins,'deadline_at',deadline,'unit_definition_id',b.body->>'unit_definition_id',
        'credential_id',c.id,'security_id',v.security_id,'guard_security_id',h.security_id,'guard_budget_id',g.id);
end $$;
alter function app_private.ai_validate_test_admission(jsonb) owner to tn_ai_config_owner;
revoke all on function app_private.ai_validate_test_admission(jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_validate_test_admission(jsonb) to tn_operations;

create function app_private.ai_validate_rollback_source(source_id uuid,env text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare cfg app_private.operation_configs; h app_private.ai_operator_policy_heads;
    v app_private.ai_provider_versions; c app_private.ai_provider_credentials;
    s app_private.ai_security_policies; b app_private.ai_budget_policies;
    refs jsonb:='[]'; item record; provider_uuid uuid; now_at timestamptz:=clock_timestamp();
begin
    if not app_private.has_app_role('admin') then raise exception 'Forbidden' using errcode='42501'; end if;
    perform pg_advisory_xact_lock(247,9);
    select * into cfg from app_private.operation_configs where id=source_id and ai_environment=env;
    if cfg.id is null or cfg.settings->'ai_agent'->>'version' is distinct from 'ai-v2' or
        jsonb_typeof(cfg.settings->'ai_agent'->'providers') is distinct from 'object' then
        raise exception 'V2 source unavailable' using errcode='23514'; end if;
    select * into h from app_private.ai_operator_policy_heads where environment=env;
    for item in select key,value from jsonb_each_text(cfg.settings->'ai_agent'->'providers') loop
        if item.key not in ('generation','embedding') then raise exception 'Invalid binding' using errcode='23514'; end if;
        provider_uuid:=item.value::uuid;
        if provider_uuid is distinct from (case item.key when 'generation' then cfg.ai_generation_provider_id
            else cfg.ai_embedding_provider_id end) then raise exception 'Source binding mismatch' using errcode='23514'; end if;
        select * into v from app_private.ai_provider_versions where id=provider_uuid and environment=env;
        select * into c from app_private.ai_provider_credentials where id=v.credential_id;
        if v.id is null or v.state<>'VERIFIED' or c.state<>'USABLE' or c.environment<>env or
            c.provider_key<>v.provider_key or c.purpose<>v.purpose or c.base_url<>v.config->>'base_url' or
            v.purpose<>upper(item.key) then raise exception 'Historical provider unavailable' using errcode='23514'; end if;
        if h.security_id is null then raise exception 'Current policy unavailable' using errcode='23514'; end if;
        for s in select * from app_private.ai_security_policies where id in (v.security_id,h.security_id) loop
            if s.environment<>env or s.state<>'AVAILABLE' or (s.body->>'valid_from')::numeric>extract(epoch from now_at)
                or (s.body->>'valid_until')::numeric<=extract(epoch from now_at)
                or not(s.body->'allowed_base_urls' ? (v.config->>'base_url'))
                or not(s.body->'allowed_profiles' ? (v.config->>'profile'))
                or exists(select 1 from jsonb_each_text(v.config->'limits') l
                    where (s.body->'limits'->>l.key)::numeric < l.value::numeric) then
                raise exception 'Historical policy unavailable' using errcode='23514'; end if;
            if s.id=v.security_id and (s.sha256 is distinct from v.config->'security_policy_ref'->>'sha256' or
                s.version is distinct from (v.config->'security_policy_ref'->>'version')::integer or
                s.environment is distinct from v.config->'security_policy_ref'->>'environment') then
                raise exception 'Historical reference mismatch' using errcode='23514'; end if;
            refs:=refs||jsonb_build_array(jsonb_build_object('kind','SECURITY','id',s.id,'version',s.version,
                'sha256',s.sha256,'environment',s.environment));
        end loop;
        if v.purpose='EMBEDDING' and not exists(select 1 from app_private.embedding_models m
            where m.id=v.embedding_space_id and m.model_name=v.config->>'model'
            and m.dimensions=(v.config->>'dimensions')::integer) then
            raise exception 'Historical embedding registry unavailable' using errcode='23514'; end if;
    end loop;
    if cfg.ai_execution_budget_id is not null then
        if h.execution_budget_id is null then raise exception 'Execution guard missing' using errcode='23514'; end if;
        if (select body->>'unit_definition_id' from app_private.ai_budget_policies where id=cfg.ai_execution_budget_id)
            is distinct from (select body->>'unit_definition_id' from app_private.ai_budget_policies where id=h.execution_budget_id) then
            raise exception 'Execution budget units mismatch' using errcode='23514'; end if;
        for b in select * from app_private.ai_budget_policies where id in (cfg.ai_execution_budget_id,h.execution_budget_id) loop
            if b.environment<>env or b.state<>'AVAILABLE' or b.body->>'schema_version' is distinct from '2' or
                b.body->>'budget_class' is distinct from 'AI_EXECUTION' or
                (b.body->>'valid_from')::numeric>extract(epoch from now_at) or
                (b.body->>'valid_until')::numeric<=extract(epoch from now_at) then
                raise exception 'Execution policy unavailable' using errcode='23514'; end if;
            refs:=refs||jsonb_build_array(jsonb_build_object('kind','BUDGET','id',b.id,'version',b.version,
                'sha256',b.sha256,'environment',b.environment));
        end loop;
    end if;
    return jsonb_build_object('source_id',cfg.id,'version',cfg.version,'policies',refs);
end $$;
alter function app_private.ai_validate_rollback_source(uuid,text) owner to tn_ai_config_owner;
revoke all on function app_private.ai_validate_rollback_source(uuid,text) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_validate_rollback_source(uuid,text) to tn_operations;

create function app_private.ai_configuration_audit_ref(kind text,identity uuid) returns jsonb
language plpgsql set search_path='' as $$
declare result jsonb;
begin
    if kind='PROVIDER' then
        select jsonb_build_object('id',v.id,'version',v.version,'state',v.state,'environment',v.environment,
            'config_sha256',v.config_sha256,'credential_id',v.credential_id,
            'security',jsonb_build_object('id',s.id,'version',s.version,'sha256',s.sha256)) into result
        from app_private.ai_provider_versions v join app_private.ai_security_policies s on s.id=v.security_id where v.id=identity;
    elsif kind='CREDENTIAL' then
        select jsonb_build_object('id',id,'state',state,'provider_key',provider_key,'environment',environment) into result
            from app_private.ai_provider_credentials where id=identity;
    elsif kind='CONFIG' then
        select jsonb_build_object('id',id,'version',version,'status',status,'environment',ai_environment,
            'source_config_id',ai_source_config_id,'generation_provider_id',ai_generation_provider_id,
            'embedding_provider_id',ai_embedding_provider_id,'execution_budget_id',ai_execution_budget_id,
            'fingerprint',jsonb_build_object('algorithm','PG_JSONB_TEXT_SHA256_V1',
                'sha256',encode(pg_catalog.sha256(convert_to(settings::text,'UTF8')),'hex'))) into result
            from app_private.operation_configs where id=identity;
    elsif kind='JOB' then
        select jsonb_build_object('id',id,'status',status,'provider_id',provider_id,'credential_id',credential_id,
            'security_id',security_id,'guard_security_id',guard_security_id,'budget_id',budget_id,
            'guard_budget_id',guard_budget_id,'permit_id',permit_id,'reserved_units',reserved_units,
            'evidence_class',evidence_class,'deadline_at',deadline_at,'provider_config_sha256',
            (select config_sha256 from app_private.ai_provider_versions v where v.id=provider_id)) into result from app_private.ai_admin_jobs where id=identity;
    end if;
    return result;
end $$;
alter function app_private.ai_configuration_audit_ref(text,uuid) owner to tn_ai_config_owner;
revoke all on function app_private.ai_configuration_audit_ref(text,uuid) from public,anon,authenticated,service_role;

create or replace function app_private.ai_operator_command(command text,env text,expected_epoch bigint,
    operation_id uuid,request_hash text,p jsonb) returns jsonb language plpgsql security definer
set search_path='' as $$
declare prior jsonb; h app_private.ai_operator_policy_heads; r jsonb; t text; d jsonb;
    rid uuid; previous_version integer; w record; head_id uuid; before_ref jsonb; after_ref jsonb;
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
    before_ref:=null;
    if command in ('REGISTER_SECURITY','REGISTER_BUDGET') then
        t:=case command when 'REGISTER_SECURITY' then 'ai_security_policies' else 'ai_budget_policies' end;
        d:=(p->>'document')::jsonb;rid:=(d->>'id')::uuid;
        if d->>'environment'<>env or d->>'schema_version' is distinct from (case command when 'REGISTER_SECURITY' then '1' else '2' end) or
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
        -- Lookup in the exact registry; no body, signature or wrapper payload enters audit.
        execute format('select jsonb_build_object(''id'',id,''version'',version,''sha256'',sha256,''state'',state,''environment'',environment) from app_private.%I where id=$1',t)
            into before_ref using rid;
        if command='HEAD_BUDGET' and d->>'schema_version' is distinct from '2' then
            raise exception 'Legacy budget cannot authorize work' using errcode='23514'; end if;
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
        before_ref:=jsonb_build_object('credential_id',rid,'envelope_revision','PREVIOUS');
        update app_private.ai_provider_credentials set wrapped_dek=p->>'wrapped_dek',
            wrap_nonce=p->>'wrap_nonce',kek_version=p->>'kek_version' where id=rid;
    else raise exception 'Unknown operator command' using errcode='23514'; end if;
    update app_private.ai_operator_policy_heads set policy_epoch=policy_epoch+1 where environment=env;
    update app_private.ai_operator_policy_heads set catalog_epoch=catalog_epoch+1;
    if command='REWRAP' then after_ref:=jsonb_build_object('credential_id',rid,'envelope_revision','REWRAPPED');
    else
        execute format('select jsonb_build_object(''id'',id,''version'',version,''sha256'',sha256,''state'',state,''environment'',environment) from app_private.%I where id=$1',t)
            into after_ref using rid;
    end if;
    r:=jsonb_build_object('id',rid,'policy_epoch',h.policy_epoch+1,'action',command);
    insert into app_private.audit_events(processor,action,entity_type,entity_id,details,outcome)
        values('tn_ai_policy_operator_api','ai_operator_command','ai_policy',rid,
        jsonb_build_object('operation_id',operation_id,'request_hash',request_hash,'reason_code',command,'result',r,'before',before_ref,'after',after_ref,
                'heads_before',to_jsonb(h),'heads_after',(select to_jsonb(heads) from app_private.ai_operator_policy_heads heads where environment=env)),'SUCCEEDED');
    return r;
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
            ai_generation_provider_id,ai_embedding_provider_id,ai_execution_budget_id,ai_environment,ai_source_config_id)
            values(rid,next_version,d,auth.uid(),(d->'ai_agent'->'providers'->>'generation')::uuid,
                (d->'ai_agent'->'providers'->>'embedding')::uuid,(d->'ai_agent'->>'execution_budget_id')::uuid,e,source.id);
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

create or replace function app_private.ai_configuration_impact(target uuid,impact_action text) returns jsonb language plpgsql
security definer set search_path='' as $$
declare n bigint; plans bigint; tests bigint;
begin
    if not app_private.has_app_role('admin') then raise exception 'Forbidden' using errcode='42501'; end if;
    select count(*) into n from app_private.ai_runs r where r.status in ('QUEUED','RUNNING')
        and (case impact_action when 'ACTIVATE' then true
            when 'ROLLBACK' then r.model_config->>'config_id'=target::text
            when 'RETIRE' then r.model_config->>'provider_id'=target::text
            when 'REVOKE' then r.model_config->>'credential_id'=target::text else false end);
    select count(*) into plans from app_private.learning_plans p join app_private.ai_runs r on r.id=p.ai_run_id
        where p.status in ('DRAFT','ACTIVE') and (case impact_action when 'ACTIVATE' then true
            when 'ROLLBACK' then r.model_config->>'config_id'=target::text
            when 'RETIRE' then r.model_config->>'provider_id'=target::text
            when 'REVOKE' then r.model_config->>'credential_id'=target::text else false end);
    select count(*) into tests from app_private.ai_admin_jobs j where j.status='QUEUED' and
        (case impact_action when 'RETIRE' then j.provider_id=target
            when 'REVOKE' then j.credential_id=target else false end);
    return jsonb_build_object('learner_jobs',n,'plans',plans,'admin_jobs',tests,'total',n+plans+tests);
end $$;

create or replace function app_private.ai_v2_activation_guard() returns trigger language plpgsql
set search_path='' as $$
begin
    if tg_op='UPDATE' and old.settings->'ai_agent'->>'version'='ai-v2' and
        (to_jsonb(new)-'status' is distinct from to_jsonb(old)-'status' or
         (old.status='RETIRED' and new.status<>old.status)) then
        raise exception 'V2 historical revision immutable' using errcode='23514'; end if;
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

create or replace function app_private.ai_expire_admin_jobs(batch_size integer) returns integer
language plpgsql security definer set search_path='' as $$
declare n integer:=0; row record; before_refs jsonb:='[]'; after_refs jsonb:='[]'; epochs jsonb;
begin
    if session_user<>'tn_ai_policy_operator_api' or batch_size not between 1 and 100 then
        raise exception 'Forbidden' using errcode='42501'; end if;
    perform pg_advisory_xact_lock(247,9); perform pg_advisory_xact_lock(247,10);
    select jsonb_build_object('catalog_epoch',catalog_epoch,'operation_epoch',operation_epoch) into epochs
        from app_private.ai_operator_policy_heads where environment='_catalog';
    for row in select id,status,deadline_at from app_private.ai_admin_jobs where status='QUEUED'
        and deadline_at<=clock_timestamp() order by deadline_at,id limit batch_size for update skip locked loop
        before_refs:=before_refs||jsonb_build_array(jsonb_build_object('id',row.id,'status',row.status,'deadline_at',row.deadline_at));
        update app_private.ai_admin_jobs set status='EXPIRED',finished_at=clock_timestamp(),result_code='deadline_expired' where id=row.id;
        after_refs:=after_refs||jsonb_build_array(jsonb_build_object('id',row.id,'status','EXPIRED'));
        n:=n+1;
    end loop;
    if n>0 then
        insert into app_private.audit_events(processor,action,entity_type,entity_id,details,outcome)
        values('tn_ai_policy_operator_api','ai_admin_expiry','ai_admin_job_batch',gen_random_uuid(),
            jsonb_build_object('reason_code','DEADLINE_EXPIRED','expired_count',n,'before',before_refs,'after',after_refs,
                'epochs_before',epochs,'epochs_after',epochs),'SUCCEEDED');
    end if;
    return n;
end $$;
commit;
