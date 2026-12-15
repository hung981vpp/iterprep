begin;
-- A3 only: exact runtime pins, private call ledger and leased admin probes.
-- No credential/provider promotion, ai-v2 activation, RAG index or Cloud provisioning.
create role tn_provider_runtime_owner nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
create role tn_provider_admin_worker nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
create role tn_provider_admin_worker_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
grant tn_provider_admin_worker to tn_provider_admin_worker_api with inherit false,set true;
grant connect on database postgres to tn_provider_admin_worker_api;
grant usage on schema app_private,auth to tn_provider_runtime_owner,tn_provider_admin_worker;

alter table app_private.ai_admin_jobs
    drop constraint ai_admin_jobs_status_check,
    drop constraint ai_admin_jobs_provider_calls_check,
    drop constraint ai_admin_jobs_result_code_check,
    drop constraint ai_admin_jobs_check,
    add column attempt_count integer not null default 0 check(attempt_count between 0 and 3),
    add column lease_token uuid,
    add column lease_until timestamptz,
    add column probe_kind text not null default 'AUTO_V1' check(probe_kind in ('AUTO_V1','PLAN','GENERATE','EMBEDDING_SINGLE','EMBEDDING_BATCH')),
    add column probe_suite text not null default 'iterprep-provider-probe-v1' check(probe_suite='iterprep-provider-probe-v1'),
    add column probe_schema_sha256 text check(probe_schema_sha256 ~ '^[a-f0-9]{64}$'),
    add column result_report jsonb,
    add column usage_data jsonb,
    add constraint ai_admin_status check(status in ('QUEUED','RUNNING','SUCCEEDED','FAILED','EXPIRED','CANCELLED')),
    add constraint ai_admin_calls check(provider_calls between 0 and 1),
    add constraint ai_admin_result_code check(result_code is null or result_code in
        ('cancelled','deadline_expired','policy_revoked','owner_unavailable','provider_unavailable','budget_unavailable',
         'pins_mismatch','attempt_limit','outcome_unknown','execution_not_authorized','probe_succeeded',
         'synthetic_contract_only','provider_failed','key_unavailable','source_config_unavailable')),
    add constraint ai_admin_finished check((status in ('QUEUED','RUNNING'))=(finished_at is null)),
    add constraint ai_admin_lease check((lease_token is null)=(lease_until is null)),
    add constraint ai_admin_running check(status<>'RUNNING' or lease_token is not null);
create index ai_admin_runtime_queue on app_private.ai_admin_jobs(environment,created_at,id) where status in ('QUEUED','RUNNING');

alter table app_private.ai_runs
    add column provider_execution_pins jsonb,
    add column generation_provider_id uuid references app_private.ai_provider_versions(id),
    add column embedding_provider_id uuid references app_private.ai_provider_versions(id),
    add column provider_budget_id uuid references app_private.ai_budget_policies(id),
    add column generation_check_id uuid references app_private.ai_admin_jobs(id),
    add column embedding_check_id uuid references app_private.ai_admin_jobs(id);
-- No backfill. A4 must supply actual index identity and activation guards before v2 admission.
create function app_private.ai_run_provider_pin_guard() returns trigger language plpgsql set search_path='' as $$
begin
    if tg_op='UPDATE' and (new.provider_execution_pins is distinct from old.provider_execution_pins or
        new.generation_provider_id is distinct from old.generation_provider_id or
        new.embedding_provider_id is distinct from old.embedding_provider_id or
        new.provider_budget_id is distinct from old.provider_budget_id or
        new.generation_check_id is distinct from old.generation_check_id or new.embedding_check_id is distinct from old.embedding_check_id) then
        raise exception 'Execution pins immutable' using errcode='23514'; end if;
    if new.provider_execution_pins is null then
        if new.generation_provider_id is not null or new.embedding_provider_id is not null or new.provider_budget_id is not null
            or new.generation_check_id is not null or new.embedding_check_id is not null then
            raise exception 'Partial execution pins' using errcode='23514'; end if;
    else
        -- There is deliberately no temporary production-v2 insertion bypass in A3.
        raise exception 'A4 index and activation contract required' using errcode='23514';
    end if;
    return new;
end $$;
revoke all on function app_private.ai_run_provider_pin_guard() from public,anon,authenticated,service_role;
create trigger ai_run_provider_pins before insert or update on app_private.ai_runs
    for each row execute function app_private.ai_run_provider_pin_guard();
create index ai_run_generation_provider on app_private.ai_runs(generation_provider_id);
create index ai_run_embedding_provider on app_private.ai_runs(embedding_provider_id);
create index ai_run_provider_budget on app_private.ai_runs(provider_budget_id);
create index ai_run_generation_check on app_private.ai_runs(generation_check_id);
create index ai_run_embedding_check on app_private.ai_runs(embedding_check_id);

create table app_private.ai_runtime_calls (
    id uuid primary key,admin_job_id uuid references app_private.ai_admin_jobs(id),
    ai_run_id uuid references app_private.ai_runs(id),
    provider_id uuid not null references app_private.ai_provider_versions(id),
    actor_id uuid not null references public.profiles(id),environment text not null,
    budget_class text not null check(budget_class in ('PROVIDER_TEST','AI_EXECUTION')),
    budget_id uuid not null references app_private.ai_budget_policies(id),
    guard_budget_id uuid not null references app_private.ai_budget_policies(id),
    security_id uuid not null references app_private.ai_security_policies(id),
    guard_security_id uuid not null references app_private.ai_security_policies(id),
    lease_token uuid not null,deadline_at timestamptz not null,
    authorized_at timestamptz not null default clock_timestamp(),finished_at timestamptz,
    status text not null default 'AUTHORIZED' check(status in ('AUTHORIZED','FINISHED','UNKNOWN')),
    reserved_units bigint not null check(reserved_units>0),unit_definition_id text not null,
    policy_epoch bigint not null,usage_known boolean not null default false,
    usage_data jsonb not null default '{}',
    check((admin_job_id is not null)::integer+(ai_run_id is not null)::integer=1),
    check((admin_job_id is not null)=(budget_class='PROVIDER_TEST')),
    unique(admin_job_id)
);
create function app_private.ai_runtime_call_immutable() returns trigger language plpgsql set search_path='' as $$
begin
    if tg_op='DELETE' or old.status='FINISHED' or
        to_jsonb(new)-array['status','finished_at','usage_known','usage_data'] is distinct from
        to_jsonb(old)-array['status','finished_at','usage_known','usage_data'] then
        raise exception 'Runtime call history immutable' using errcode='23514';end if;
    return new;
end $$;
revoke all on function app_private.ai_runtime_call_immutable() from public,anon,authenticated,service_role;
create trigger runtime_call_immutable before update or delete on app_private.ai_runtime_calls
    for each row execute function app_private.ai_runtime_call_immutable();
create index ai_runtime_active on app_private.ai_runtime_calls(environment,budget_class,deadline_at) where status in ('AUTHORIZED','UNKNOWN');
create index ai_runtime_owner on app_private.ai_runtime_calls(actor_id,authorized_at);
create index ai_runtime_ai_run on app_private.ai_runtime_calls(ai_run_id);
create index ai_runtime_provider on app_private.ai_runtime_calls(provider_id);
create index ai_runtime_budget on app_private.ai_runtime_calls(budget_id);
create index ai_runtime_guard_budget on app_private.ai_runtime_calls(guard_budget_id);
create index ai_runtime_security on app_private.ai_runtime_calls(security_id);
create index ai_runtime_guard_security on app_private.ai_runtime_calls(guard_security_id);
alter table app_private.ai_runtime_calls enable row level security;
revoke all on app_private.ai_runtime_calls from public,anon,authenticated,service_role;
grant select,insert,update on app_private.ai_runtime_calls to tn_provider_runtime_owner;
create policy runtime_calls on app_private.ai_runtime_calls to tn_provider_runtime_owner using(true) with check(true);

do $$ declare t text; begin
    foreach t in array array['ai_admin_jobs','ai_provider_versions','ai_provider_credentials','ai_security_policies','ai_budget_policies','ai_operator_policy_heads'] loop
        execute format('grant select on app_private.%I to tn_provider_runtime_owner',t);
        execute format('create policy runtime_read on app_private.%I for select to tn_provider_runtime_owner using(true)',t);
    end loop;
end $$;
grant update(status,finished_at,result_code,lease_token,lease_until,attempt_count,provider_calls,usage_known,result_report,usage_data) on app_private.ai_admin_jobs to tn_provider_runtime_owner;
create policy runtime_jobs_update on app_private.ai_admin_jobs for update to tn_provider_runtime_owner using(true) with check(true);
grant select on app_private.embedding_models to tn_provider_runtime_owner;
create policy runtime_registry_read on app_private.embedding_models for select to tn_provider_runtime_owner using(true);
grant select(id,account_status) on public.profiles to tn_provider_runtime_owner;
create policy runtime_account_status on public.profiles for select to tn_provider_runtime_owner using(true);
grant select(user_id,role_code) on app_private.user_roles to tn_provider_runtime_owner;
create policy runtime_actor_role on app_private.user_roles for select to tn_provider_runtime_owner using(true);
grant insert on app_private.audit_events to tn_provider_runtime_owner;
create policy provider_runtime_audit on app_private.audit_events for insert to tn_provider_runtime_owner
    with check(processor='provider-runtime-v1');

create function app_private.ai_provider_job_reason(j app_private.ai_admin_jobs) returns text
language plpgsql security definer set search_path='' as $$
declare v app_private.ai_provider_versions;c app_private.ai_provider_credentials;h app_private.ai_operator_policy_heads;
    s app_private.ai_security_policies;b app_private.ai_budget_policies;permit jsonb;grant_permit jsonb;
    now_at timestamptz:=clock_timestamp();calls bigint;units numeric;expected jsonb;
begin
    if not exists(select 1 from public.profiles p join app_private.user_roles r on r.user_id=p.id
        where p.id=j.actor_id and p.account_status='ACTIVE' and r.role_code='admin') then return 'owner_unavailable';end if;
    if j.deadline_at<=now_at then return 'deadline_expired';end if;
    if j.probe_schema_sha256 is null then return 'pins_mismatch';end if;
    if j.unit_definition_id<>'BOUNDED_PROVIDER_PROBE_V1' then return 'budget_unavailable';end if;
    select * into v from app_private.ai_provider_versions where id=j.provider_id;
    select * into c from app_private.ai_provider_credentials where id=j.credential_id;
    if v.id is null or v.state not in ('DRAFT','VERIFIED') or c.id is null or c.state='REVOKED' or
        v.credential_id<>c.id or v.environment<>j.environment or c.environment<>v.environment or
        c.purpose<>v.purpose or c.base_url<>v.config->>'base_url' or c.provider_key<>v.provider_key then
        return 'provider_unavailable';end if;
    if j.pins->>'provider_hash' is distinct from v.config_sha256 or j.pins->>'provider_id' is distinct from v.id::text
        or j.pins->>'credential_id' is distinct from c.id::text or j.security_id<>v.security_id then return 'pins_mismatch';end if;
    select * into h from app_private.ai_operator_policy_heads where environment=j.environment;
    if h.security_id is null or h.test_budget_id is null then return 'policy_revoked';end if;
    if v.purpose='EMBEDDING' and not exists(select 1 from app_private.embedding_models m where m.id=v.embedding_space_id
        and m.model_name=v.config->>'model' and m.dimensions=(v.config->>'dimensions')::integer) then return 'pins_mismatch';end if;
    for s in select * from app_private.ai_security_policies where id in(j.security_id,j.guard_security_id,h.security_id) loop
        if s.state<>'AVAILABLE' or s.environment<>j.environment or
            (s.body->>'valid_from')::numeric>extract(epoch from now_at) or
            (s.body->>'valid_until')::numeric<extract(epoch from j.deadline_at) or
            not(s.body->'allowed_base_urls' ? (v.config->>'base_url')) or
            not(s.body->'allowed_profiles' ? (v.config->>'profile')) then return 'policy_revoked';end if;
        if s.id=j.security_id then expected:=j.pins->'security';
        elsif s.id=j.guard_security_id then expected:=j.pins->'security_guard';else expected:=null;end if;
        if expected is not null and expected is distinct from jsonb_build_object('id',s.id,'version',s.version,'sha256',s.sha256,'environment',s.environment) then return 'pins_mismatch';end if;
    end loop;
    for b in select * from app_private.ai_budget_policies where id in(j.budget_id,j.guard_budget_id,h.test_budget_id) loop
        if b.state<>'AVAILABLE' or b.environment<>j.environment or b.body->>'schema_version' is distinct from '2' or
            b.body->>'budget_class' is distinct from 'PROVIDER_TEST' or b.body->>'unit_definition_id' is distinct from j.unit_definition_id or
            (b.body->>'valid_from')::numeric>extract(epoch from now_at) or
            (b.body->>'valid_until')::numeric<extract(epoch from j.deadline_at) or
            (b.body->>'deadline_seconds')::integer is null or (b.body->>'deadline_seconds')::integer<1 or
            j.deadline_at>j.created_at+make_interval(secs=>(b.body->>'deadline_seconds')::integer) or
            (b.body->>'max_reservation_units')::numeric<j.reserved_units then return 'budget_unavailable';end if;
        select value into permit from jsonb_array_elements(b.body->'permits') where value->>'id'=j.permit_id::text;
        if permit is null or permit->>'provider_id' is distinct from v.id::text or
            permit->>'candidate_sha256' is distinct from v.config_sha256 or permit->>'environment' is distinct from j.environment or
            permit->>'purpose' is distinct from v.purpose or permit->>'model' is distinct from v.config->>'model' or
            permit->>'unit_definition_id' is distinct from j.unit_definition_id or
            permit->>'evidence_class' is distinct from j.evidence_class or
            not(permit->'actor_scope'->'actor_ids' ? j.actor_id::text) or
            (permit->>'valid_from')::numeric>extract(epoch from now_at) or
            (permit->>'expires_at')::numeric<extract(epoch from j.deadline_at) then return 'budget_unavailable';end if;
        if grant_permit is not null and grant_permit is distinct from permit then return 'pins_mismatch';end if;
        grant_permit:=permit;
        if b.id=j.budget_id then expected:=j.pins->'budget';
        elsif b.id=j.guard_budget_id then expected:=j.pins->'budget_guard';else expected:=null;end if;
        if expected is not null and expected is distinct from jsonb_build_object('id',b.id,'version',b.version,'sha256',b.sha256,'environment',b.environment) then return 'pins_mismatch';end if;
        select coalesce(sum(reserved_units),0) into units from app_private.ai_admin_jobs
            where environment=j.environment and created_at>now_at-make_interval(secs=>(b.body->>'window_seconds')::integer);
        if units>(b.body->>'global_units')::numeric then return 'budget_unavailable';end if;
        select coalesce(sum(reserved_units),0) into units from app_private.ai_admin_jobs
            where environment=j.environment and actor_id=j.actor_id and created_at>now_at-make_interval(secs=>(b.body->>'window_seconds')::integer);
        if units>(b.body->>'subject_units')::numeric then return 'budget_unavailable';end if;
    end loop;
    select count(*),coalesce(sum(reserved_units),0) into calls,units from app_private.ai_admin_jobs where permit_id=j.permit_id;
    if calls>(grant_permit->>'max_calls')::numeric or units>(grant_permit->>'max_units')::numeric then return 'budget_unavailable';end if;
    return null;
end $$;
alter function app_private.ai_provider_job_reason(app_private.ai_admin_jobs) owner to tn_provider_runtime_owner;
revoke all on function app_private.ai_provider_job_reason(app_private.ai_admin_jobs) from public,anon,authenticated,service_role;

create function app_private.ai_provider_runtime_audit(identifier uuid,actor uuid,code text,metadata jsonb) returns void
language sql security invoker set search_path='' as $$
    insert into app_private.audit_events(actor_user_id,processor,action,entity_type,entity_id,details,outcome)
    values(actor,'provider-runtime-v1',code,'ai_admin_job',identifier,metadata,'SUCCEEDED');
$$;
alter function app_private.ai_provider_runtime_audit(uuid,uuid,text,jsonb) owner to tn_provider_runtime_owner;
revoke all on function app_private.ai_provider_runtime_audit(uuid,uuid,text,jsonb) from public,anon,authenticated,service_role;

create function app_private.ai_provider_worker(command text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare j app_private.ai_admin_jobs;v app_private.ai_provider_versions;c app_private.ai_provider_credentials;
    h app_private.ai_operator_policy_heads;call_row app_private.ai_runtime_calls;reason text;token uuid;
    now_at timestamptz;duration integer;batch integer;n integer:=0;active_n bigint;limit_n integer;subject_n bigint;
    b app_private.ai_budget_policies;security app_private.ai_security_policies;rows jsonb;result jsonb;
begin
    if current_setting('role',true) is distinct from 'tn_provider_admin_worker' then raise exception 'Forbidden' using errcode='42501';end if;
    perform pg_advisory_xact_lock_shared(247,9);
    perform pg_advisory_xact_lock(247,10);
    now_at:=clock_timestamp();
    if command in ('OWNERS','MAINTAIN') then
        batch:=(p->>'batch_size')::integer;
        if batch is null or batch not between 1 and 100 or p->>'environment' is null then raise exception 'Invalid batch' using errcode='22023';end if;
        if command='OWNERS' then
            select coalesce(jsonb_agg(actor_id),'[]') into rows from (
                select distinct j2.actor_id from app_private.ai_admin_jobs j2 where j2.environment=p->>'environment'
                and (j2.status='QUEUED' or j2.status='RUNNING' and j2.lease_until<=now_at)
                and app_private.ai_provider_job_reason(j2) is null order by actor_id limit batch) owners;
            return rows;
        end if;
        for j in select q.* from app_private.ai_admin_jobs q where q.environment=p->>'environment'
            and q.status in ('QUEUED','RUNNING') and (app_private.ai_provider_job_reason(q) is not null or
                q.status='RUNNING' and q.lease_until<=now_at and (q.provider_calls>0 or q.attempt_count>=3) or
                q.status='QUEUED' and q.attempt_count>=3)
            order by q.created_at,q.id limit batch for update skip locked loop
            reason:=app_private.ai_provider_job_reason(j);
            if reason is null and j.status='RUNNING' and j.lease_until<=now_at and j.provider_calls>0 then reason:='outcome_unknown';end if;
            if reason is null and j.attempt_count>=3 and (j.status='QUEUED' or j.lease_until<=now_at) then reason:='attempt_limit';end if;
            if reason is not null then
                update app_private.ai_admin_jobs set status=case when reason='deadline_expired' then 'EXPIRED' else 'FAILED' end,
                    result_code=reason,finished_at=now_at,usage_known=provider_calls=0 where id=j.id;
                perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.cleanup',jsonb_build_object('reason_code',reason));
                n:=n+1;
            end if;
        end loop;
        update app_private.ai_runtime_calls set status='UNKNOWN' where id in (
            select id from app_private.ai_runtime_calls where environment=p->>'environment'
            and status='AUTHORIZED' and deadline_at<=now_at order by deadline_at,id limit batch for update skip locked);
        return to_jsonb(n);
    end if;
    if command='CLAIM' then
        duration:=(p->>'lease_seconds')::integer;
        if duration is null or duration not between 1 and 300 or auth.uid() is null then raise exception 'Invalid claim' using errcode='22023';end if;
        select * into j from app_private.ai_admin_jobs where actor_id=auth.uid() and environment=p->>'environment'
            and (status='QUEUED' or status='RUNNING' and lease_until<=now_at)
            order by created_at,id limit 1 for update skip locked;
        if j.id is null then return null;end if;
        reason:=app_private.ai_provider_job_reason(j);
        if reason is null and j.provider_calls>0 then reason:='outcome_unknown';end if;
        if reason is null and j.attempt_count>=3 then reason:='attempt_limit';end if;
        if reason is not null then
            update app_private.ai_admin_jobs set status=case when reason='deadline_expired' then 'EXPIRED' else 'FAILED' end,
                finished_at=now_at,result_code=reason,usage_known=provider_calls=0 where id=j.id;
            perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.claim_rejected',jsonb_build_object('reason_code',reason));
            return null;
        end if;
        token:=gen_random_uuid();
        update app_private.ai_admin_jobs set status='RUNNING',lease_token=token,
            lease_until=least(deadline_at,now_at+make_interval(secs=>duration)),attempt_count=attempt_count+1 where id=j.id returning * into j;
        perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.claim',jsonb_build_object('attempt',j.attempt_count));
        return to_jsonb(j)-array['result_report','usage_data'];
    end if;
    select * into j from app_private.ai_admin_jobs where id=(p->>'id')::uuid and actor_id=auth.uid()
        and environment=p->>'environment' for update;
    if j.id is null or j.status<>'RUNNING' or j.lease_token is distinct from (p->>'lease_token')::uuid
        or j.lease_until<=now_at then raise exception 'Stale provider lease' using errcode='PT409';end if;
    reason:=app_private.ai_provider_job_reason(j);
    if command in ('AUTHORIZE','INSPECT') then
        if reason is not null then raise exception 'Provider execution unavailable' using errcode='23514';end if;
        if command='AUTHORIZE' and j.provider_calls<>0 then raise exception 'Call already authorized' using errcode='23505';end if;
        select * into h from app_private.ai_operator_policy_heads where environment=j.environment;
        select * into v from app_private.ai_provider_versions where id=j.provider_id;
        if command='AUTHORIZE' then
        -- One global per-environment security ceiling spans all managed job classes.
        select min((body->'limits'->>'max_concurrency')::integer) into limit_n
            from app_private.ai_security_policies where id in(j.security_id,j.guard_security_id,h.security_id);
        select count(*) into active_n from app_private.ai_runtime_calls where environment=j.environment
            and status in ('AUTHORIZED','UNKNOWN') and deadline_at>now_at;
        if limit_n is null or active_n>=limit_n then raise exception 'Provider busy' using errcode='PT429';end if;
        -- A per-revision provider limit cannot be bypassed with another worker/adapter instance.
        select count(*) into active_n from app_private.ai_runtime_calls rc
            join app_private.ai_provider_versions pv on pv.id=rc.provider_id
            where rc.environment=j.environment and pv.provider_key=v.provider_key
            and rc.status in ('AUTHORIZED','UNKNOWN') and rc.deadline_at>now_at;
        if active_n>=least(limit_n,(v.config->'limits'->>'max_concurrency')::integer) then
            raise exception 'Provider busy' using errcode='PT429';end if;
        for b in select * from app_private.ai_budget_policies where id in(j.budget_id,j.guard_budget_id,h.test_budget_id) loop
            select count(*),count(*) filter(where actor_id=j.actor_id) into active_n,subject_n from app_private.ai_runtime_calls
                where environment=j.environment and budget_class='PROVIDER_TEST'
                and status in ('AUTHORIZED','UNKNOWN') and deadline_at>now_at;
            if active_n>=(b.body->>'global_concurrent')::integer or subject_n>=(b.body->>'subject_concurrent')::integer then
                raise exception 'Provider busy' using errcode='PT429';end if;
        end loop;
        insert into app_private.ai_runtime_calls(id,admin_job_id,provider_id,actor_id,environment,budget_class,budget_id,guard_budget_id,
            security_id,guard_security_id,lease_token,deadline_at,reserved_units,unit_definition_id,policy_epoch)
        values(gen_random_uuid(),j.id,j.provider_id,j.actor_id,j.environment,'PROVIDER_TEST',j.budget_id,h.test_budget_id,
            j.security_id,h.security_id,j.lease_token,least(j.lease_until,j.deadline_at),j.reserved_units,j.unit_definition_id,h.policy_epoch)
        returning * into call_row;
        update app_private.ai_admin_jobs set provider_calls=1,usage_known=false where id=j.id;
        perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.authorize',jsonb_build_object('call_id',call_row.id,
            'provider_hash',v.config_sha256,'policy_epoch',h.policy_epoch,'security_id',h.security_id,'budget_id',h.test_budget_id));
        else
            -- Inspection is credential-context access, not an alternate authorization path.
            select * into call_row from app_private.ai_runtime_calls rc where rc.id=(p->>'call_id')::uuid
                and rc.admin_job_id=j.id and rc.ai_run_id is null and rc.budget_class='PROVIDER_TEST'
                and rc.actor_id=j.actor_id and rc.environment=j.environment and rc.lease_token=j.lease_token
                and rc.provider_id=j.provider_id and rc.security_id=j.security_id and rc.budget_id=j.budget_id
                and rc.status='AUTHORIZED' and rc.finished_at is null and rc.deadline_at>now_at
                and rc.deadline_at=least(j.lease_until,j.deadline_at);
            if j.provider_calls<>1 or call_row.id is null then
                raise exception 'Authorized provider call required' using errcode='PT409';end if;
        end if;
        select * into c from app_private.ai_provider_credentials where id=j.credential_id;
        return jsonb_build_object('job',to_jsonb(j),'provider',to_jsonb(v),'credential',to_jsonb(c),'call',to_jsonb(call_row),
            'embedding_registry',(select to_jsonb(m) from app_private.embedding_models m where m.id=v.embedding_space_id),
            'now',now_at,'security',(select jsonb_agg(to_jsonb(s)) from app_private.ai_security_policies s where id in(j.security_id,j.guard_security_id,h.security_id)),
            'budgets',(select jsonb_agg(to_jsonb(bu)) from app_private.ai_budget_policies bu where id in(j.budget_id,j.guard_budget_id,h.test_budget_id)));
    elsif command='FINISH' then
        if j.deadline_at<=now_at then reason:='deadline_expired';end if;
        select * into call_row from app_private.ai_runtime_calls where admin_job_id=j.id and lease_token=j.lease_token;
        result:=p->'result';
        if jsonb_typeof(result) is distinct from 'object' or octet_length(result::text)>8192 or
            exists(select 1 from jsonb_object_keys(result) k where k not in ('outcome','evidence_class','contract','schema_sha256','usage','request_id')) or
            result->>'outcome' not in ('probe_succeeded','synthetic_contract_only','execution_not_authorized','provider_failed','key_unavailable') or
            result->>'contract' is distinct from ('iterprep-provider-probe-v1:'||j.probe_kind) or
            result->>'outcome' is null or result->>'evidence_class' is null or result->>'evidence_class' not in ('LIVE_COMPATIBILITY','SYNTHETIC_CONTRACT') then
            raise exception 'Invalid safe probe result' using errcode='23514';end if;
        if result->>'outcome' in ('probe_succeeded','synthetic_contract_only') and (call_row.id is null or result->>'schema_sha256' is distinct from j.probe_schema_sha256) then
            raise exception 'Unrecorded provider call' using errcode='23514';end if;
        if result->>'outcome'='probe_succeeded' and result->>'evidence_class'<>'LIVE_COMPATIBILITY' then
            raise exception 'Synthetic evidence is not live' using errcode='23514';end if;
        reason:=coalesce(reason,result->>'outcome');
        -- Never accept arbitrary generated text, vectors, headers, error bodies or context.
        if jsonb_typeof(result->'usage') is distinct from 'object' or
            exists(select 1 from jsonb_each(result->'usage') u where u.key not in ('input_tokens','output_tokens','embedding_tokens','usage_known')
                or case when u.key='usage_known' then jsonb_typeof(u.value)<>'boolean'
                    else jsonb_typeof(u.value)<>'number' or u.value::text !~ '^[0-9]{1,18}$' end) or
            (result->>'request_id' is not null and result->>'request_id' !~ '^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$') or
            (result->>'schema_sha256' is not null and result->>'schema_sha256' !~ '^[a-f0-9]{64}$') then
            raise exception 'Unsafe usage or correlation' using errcode='23514';end if;
        update app_private.ai_admin_jobs set status=case when reason='probe_succeeded' then 'SUCCEEDED'
            when reason='deadline_expired' then 'EXPIRED' else 'FAILED' end,finished_at=now_at,result_code=reason,
            result_report=result,usage_data=result->'usage',usage_known=coalesce((result->'usage'->>'usage_known')::boolean,false) where id=j.id;
        if call_row.id is not null then
            update app_private.ai_runtime_calls set status='FINISHED',finished_at=now_at,usage_data=result->'usage',
                usage_known=coalesce((result->'usage'->>'usage_known')::boolean,false) where id=call_row.id;
        end if;
        perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.finish',jsonb_build_object('reason_code',reason,
            'call_id',call_row.id,'provider_id',j.provider_id,'policy_epoch',(select policy_epoch from app_private.ai_operator_policy_heads where environment=j.environment)));
        return jsonb_build_object('id',j.id,'status',case when reason='probe_succeeded' then 'SUCCEEDED' when reason='deadline_expired' then 'EXPIRED' else 'FAILED' end,'result_code',reason);
    end if;
    raise exception 'Unknown worker command' using errcode='22023';
end $$;
alter function app_private.ai_provider_worker(text,jsonb) owner to tn_provider_runtime_owner;
revoke all on function app_private.ai_provider_worker(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_provider_worker(text,jsonb) to tn_provider_admin_worker;

create or replace function app_private.ai_configuration_immutable() returns trigger language plpgsql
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
        if new.status='SUCCEEDED' and (old.status<>'RUNNING' or old.provider_calls<>1 or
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

create or replace function app_private.ai_validate_test_admission(p jsonb) returns jsonb language plpgsql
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
        count(*) filter(where status in ('QUEUED','RUNNING') and deadline_at>now_at),
        count(*) filter(where actor_id=auth.uid() and status in ('QUEUED','RUNNING') and deadline_at>now_at)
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



create function app_private.ai_queue_provider_test(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r jsonb;requested_probe text:=coalesce(p->>'probe_kind','AUTO_V1');purpose text;
begin
    if requested_probe not in ('AUTO_V1','PLAN','GENERATE','EMBEDDING_SINGLE','EMBEDDING_BATCH') then raise exception 'Invalid probe contract' using errcode='23514';end if;
    r:=app_private.ai_configuration_command('QUEUE_TEST',p);
    select v.purpose into purpose from app_private.ai_provider_versions v where id=(p->>'provider_id')::uuid;
    if requested_probe<>'AUTO_V1' and ((purpose='GENERATION') is distinct from (requested_probe in ('PLAN','GENERATE'))) then
        raise exception 'Probe purpose mismatch' using errcode='23514';end if;
    if p->>'probe_schema_sha256' is null or p->>'probe_schema_sha256' !~ '^[a-f0-9]{64}$' then raise exception 'Explicit schema identity required' using errcode='23514';end if;
    update app_private.ai_admin_jobs set probe_kind=requested_probe,probe_schema_sha256=p->>'probe_schema_sha256' where id=(r->>'id')::uuid;
    insert into app_private.audit_events(actor_user_id,action,entity_type,entity_id,details,outcome)
    values(auth.uid(),'provider.probe_contract','ai_admin_job',(r->>'id')::uuid,jsonb_build_object('reason_code','PROBE_CONTRACT_PINNED','contract',requested_probe,'schema_sha256',p->>'probe_schema_sha256'),'SUCCEEDED');
    return r||jsonb_build_object('blocker','A6_LIVE_AUTHORIZATION_REQUIRED');
end $$;
alter function app_private.ai_queue_provider_test(jsonb) owner to tn_ai_config_owner;
revoke all on function app_private.ai_queue_provider_test(jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_queue_provider_test(jsonb) to tn_operations;

create function app_private.ai_cancel_provider_test(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare j app_private.ai_admin_jobs;
begin
    if not app_private.has_app_role('admin') then raise exception 'Forbidden' using errcode='42501';end if;
    perform pg_advisory_xact_lock(247,9);perform pg_advisory_xact_lock(247,10);
    select * into j from app_private.ai_admin_jobs where id=(p->>'id')::uuid and actor_id=auth.uid()
        and environment=p->>'environment' and status in ('QUEUED','RUNNING') for update;
    if j.id is null then raise exception 'Job unavailable' using errcode='23514';end if;
    update app_private.ai_admin_jobs set status='CANCELLED',finished_at=clock_timestamp(),result_code='cancelled' where id=j.id;
    -- Keep any authorized/in-flight call's concurrency until completion/deadline, never refund unknown spend.
    insert into app_private.audit_events(actor_user_id,action,entity_type,entity_id,details,outcome)
        values(auth.uid(),'provider.cancel','ai_admin_job',j.id,jsonb_build_object('reason_code','PROVIDER_TEST_CANCELLED','before',j.status,'after','CANCELLED'),'SUCCEEDED');
    return jsonb_build_object('id',j.id,'status','CANCELLED');
end $$;
alter function app_private.ai_cancel_provider_test(jsonb) owner to tn_ai_config_owner;
revoke all on function app_private.ai_cancel_provider_test(jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_cancel_provider_test(jsonb) to tn_operations;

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
    select count(*) into tests from app_private.ai_admin_jobs j where j.status in ('QUEUED','RUNNING') and
        (case impact_action when 'RETIRE' then j.provider_id=target
            when 'REVOKE' then j.credential_id=target else false end);
    return jsonb_build_object('learner_jobs',n,'plans',plans,'admin_jobs',tests,'total',n+plans+tests);
end $$;


commit;
