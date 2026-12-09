begin;
create schema if not exists extensions;
create extension if not exists vector with schema extensions;

create domain app_private.finite_float as double precision
    check (value > '-Infinity'::float8 and value < 'Infinity'::float8);
create domain app_private.nonempty_text as text check (length(btrim(value)) > 0);

create table app_private.technologies (
    code text primary key check (code ~ '^[a-z][a-z0-9_]*$'),
    name app_private.nonempty_text not null,
    is_active boolean not null default true
);

create table app_private.skill_prerequisites (
    skill_id uuid not null references app_private.skills(id),
    prerequisite_id uuid not null references app_private.skills(id),
    primary key (skill_id, prerequisite_id),
    check (skill_id <> prerequisite_id)
);

create table app_private.frameworks (
    id uuid primary key default gen_random_uuid(),
    career_role_id uuid not null references app_private.career_roles(id),
    level text not null check (level in ('INTERN','FRESHER','JUNIOR')),
    technology text not null references app_private.technologies(code),
    version integer not null check (version > 0),
    status text not null default 'DRAFT' check (status in ('DRAFT','PUBLISHED','RETIRED')),
    created_by uuid not null references public.profiles(id),
    created_at timestamptz not null default now(),
    published_at timestamptz,
    unique (career_role_id, level, technology, version),
    check ((status = 'DRAFT' and published_at is null) or (status <> 'DRAFT' and published_at is not null))
);
create unique index one_published_framework on app_private.frameworks(career_role_id,level,technology)
    where status = 'PUBLISHED';

create table app_private.framework_skills (
    framework_id uuid not null references app_private.frameworks(id),
    skill_id uuid not null references app_private.skills(id),
    weight numeric not null check (weight > 0 and weight < 'Infinity'::numeric),
    target_theta app_private.finite_float not null,
    is_required boolean not null default true,
    primary key (framework_id,skill_id)
);

create table app_private.learner_goals (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id),
    framework_id uuid not null references app_private.frameworks(id),
    is_current boolean not null default true,
    created_at timestamptz not null default now(),
    unique (user_id,framework_id)
);
create unique index one_current_goal on app_private.learner_goals(user_id) where is_current;

create table app_private.media_objects (
    id uuid primary key default gen_random_uuid(),
    owner_id uuid not null references public.profiles(id),
    object_key app_private.nonempty_text not null unique,
    content_type app_private.nonempty_text not null,
    byte_size bigint not null check (byte_size >= 0),
    checksum text check (checksum ~ '^[a-f0-9]{64}$'),
    purpose text not null check (purpose in ('AVATAR','SOURCE','QUESTION','DOCUMENT')),
    visibility text not null default 'PRIVATE' check (visibility in ('PRIVATE','PUBLIC')),
    status text not null default 'PENDING' check (status in ('PENDING','READY','REJECTED','DELETED')),
    created_at timestamptz not null default now(),
    check (object_key !~ '^[a-zA-Z]+://' and object_key !~ '(^|/)\.\.(/|$)'),
    check (purpose <> 'SOURCE' or visibility = 'PRIVATE')
);

create table app_private.source_versions (
    id uuid primary key default gen_random_uuid(),
    source_key uuid not null default gen_random_uuid(),
    version integer not null check (version > 0),
    title app_private.nonempty_text not null,
    origin_uri text check (origin_uri ~ '^https?://'),
    media_object_id uuid references app_private.media_objects(id),
    license_note app_private.nonempty_text not null,
    checksum text not null check (checksum ~ '^[a-f0-9]{64}$'),
    technologies text[] not null default '{}',
    status text not null default 'DRAFT' check (status in ('DRAFT','PROCESSING','READY','ACTIVE','FAILED','RETIRED')),
    created_by uuid not null references public.profiles(id),
    created_at timestamptz not null default now(),
    activated_at timestamptz,
    processing_meta jsonb not null default '{}' check (jsonb_typeof(processing_meta)='object'),
    unique(source_key,version),
    check (origin_uri is not null or media_object_id is not null),
    check (status not in ('ACTIVE','RETIRED') or activated_at is not null)
);
create unique index one_active_source on app_private.source_versions(source_key) where status='ACTIVE';
create table app_private.source_skills (
    source_version_id uuid not null references app_private.source_versions(id),
    skill_id uuid not null references app_private.skills(id),
    primary key(source_version_id,skill_id)
);

-- No embedding provider/dimension is invented: immutable model registry fixes each vector's dimension.
create table app_private.embedding_models (
    id text primary key,
    provider app_private.nonempty_text not null,
    model_name app_private.nonempty_text not null,
    dimensions integer not null check (dimensions between 1 and 16000),
    config jsonb not null default '{}' check (jsonb_typeof(config)='object'),
    created_at timestamptz not null default now()
);
create table app_private.source_chunks (
    id uuid primary key default gen_random_uuid(),
    source_version_id uuid not null references app_private.source_versions(id),
    ordinal integer not null check (ordinal >= 0),
    text_body app_private.nonempty_text not null,
    locator app_private.nonempty_text not null,
    text_hash text not null check (text_hash ~ '^[a-f0-9]{64}$'),
    embedding_model text not null references app_private.embedding_models(id),
    embedding extensions.vector not null,
    unique(source_version_id,ordinal,embedding_model),
    check (extensions.vector_norm(embedding)>0)
);

create table app_private.assessment_configs (
    id uuid primary key default gen_random_uuid(),
    version integer not null unique check (version>0),
    algorithm_version app_private.nonempty_text not null,
    scale_key app_private.nonempty_text not null,
    measurement_mode text not null check (measurement_mode in ('CALIBRATED','EXPLORATORY')),
    settings jsonb not null check (jsonb_typeof(settings)='object'),
    status text not null default 'DRAFT' check (status in ('DRAFT','PUBLISHED','RETIRED')),
    created_by uuid not null references public.profiles(id),
    created_at timestamptz not null default now()
);
create table app_private.operation_configs (
    id uuid primary key default gen_random_uuid(),
    version integer not null unique check (version>0),
    status text not null default 'DRAFT' check (status in ('DRAFT','ACTIVE','RETIRED')),
    settings jsonb not null check (jsonb_typeof(settings)='object'),
    created_by uuid not null references public.profiles(id),
    created_at timestamptz not null default now()
);
create unique index one_active_operation_config on app_private.operation_configs((true)) where status='ACTIVE';

create table app_private.ai_runs (
    id uuid primary key default gen_random_uuid(),
    goal_id uuid not null references app_private.learner_goals(id),
    kind text not null check (kind in ('PLAN','GENERATE','EXPLAIN','ADJUST')),
    status text not null default 'QUEUED' check (status in ('QUEUED','RUNNING','SUCCEEDED','FALLBACK','FAILED')),
    request_data jsonb not null check (jsonb_typeof(request_data)='object'),
    result_ref jsonb check (jsonb_typeof(result_ref)='object'),
    model_config jsonb not null check (jsonb_typeof(model_config)='object'),
    validation_log jsonb not null default '[]' check (jsonb_typeof(validation_log)='array'),
    attempt_count integer not null default 0 check (attempt_count>=0),
    reserved_budget numeric not null check (reserved_budget>=0 and reserved_budget<'Infinity'::numeric),
    usage_data jsonb check (jsonb_typeof(usage_data)='object'),
    error_code text,
    deadline_at timestamptz not null,
    lease_until timestamptz,
    lease_token uuid,
    created_at timestamptz not null default now(),
    finished_at timestamptz,
    check (deadline_at>created_at),
    check ((lease_until is null)=(lease_token is null)),
    check (status<>'RUNNING' or lease_token is not null),
    check ((status in ('QUEUED','RUNNING') and finished_at is null)
        or (status in ('SUCCEEDED','FALLBACK','FAILED') and finished_at is not null))
);

create table app_private.question_versions (
    id uuid primary key default gen_random_uuid(),
    question_key uuid not null default gen_random_uuid(),
    version integer not null check (version>0),
    family_key uuid not null,
    skill_id uuid not null references app_private.skills(id),
    level text not null check (level in ('INTERN','FRESHER','JUNIOR')),
    technologies text[] not null check (cardinality(technologies)>0),
    kind text not null check (kind in ('SINGLE_CHOICE','CODE_SINGLE_CHOICE')),
    origin text not null check (origin in ('EXPERT','AI')),
    stem app_private.nonempty_text not null,
    code_snippet text,
    options jsonb not null check (jsonb_typeof(options)='array'),
    distractor_tags jsonb not null default '{}' check (jsonb_typeof(distractor_tags)='object'),
    correct_option app_private.nonempty_text not null,
    explanation app_private.nonempty_text not null,
    difficulty_hint app_private.finite_float,
    content_hash text not null check (content_hash ~ '^[a-f0-9]{64}$'),
    validation_status text not null default 'DRAFT' check (validation_status in ('DRAFT','VALID','INVALID','PRACTICE_READY')),
    review_status text not null default 'DRAFT' check (review_status in ('DRAFT','IN_REVIEW','APPROVED','REJECTED','REVISE')),
    created_by uuid not null references public.profiles(id),
    ai_run_id uuid references app_private.ai_runs(id),
    retired_at timestamptz,
    created_at timestamptz not null default now(),
    unique(question_key,version),
    check (origin<>'AI' or ai_run_id is not null),
    check (kind<>'CODE_SINGLE_CHOICE' or code_snippet is not null)
);
create table app_private.question_sources (
    question_version_id uuid not null references app_private.question_versions(id),
    chunk_id uuid not null references app_private.source_chunks(id),
    note text,
    primary key(question_version_id,chunk_id)
);
create table app_private.question_reviews (
    id uuid primary key default gen_random_uuid(),
    question_version_id uuid not null references app_private.question_versions(id),
    reviewer_id uuid not null references public.profiles(id),
    decision text not null check (decision in ('APPROVE','REJECT','REVISE')),
    reason app_private.nonempty_text not null,
    created_at timestamptz not null default now()
);
create table app_private.question_parameters (
    id uuid primary key default gen_random_uuid(),
    question_version_id uuid not null references app_private.question_versions(id),
    version integer not null check (version>0),
    scale_key app_private.nonempty_text not null,
    b app_private.finite_float not null,
    kind text not null check (kind in ('PROVISIONAL','CALIBRATED')),
    evidence_ref app_private.nonempty_text not null,
    activated_at timestamptz,
    retired_at timestamptz,
    unique(question_version_id,version),
    unique(id,question_version_id),
    check (retired_at is null or (activated_at is not null and retired_at>=activated_at))
);
create unique index one_active_parameter on app_private.question_parameters(question_version_id,scale_key)
    where activated_at is not null and retired_at is null;

create table app_private.assessments (
    id uuid primary key default gen_random_uuid(),
    goal_id uuid not null references app_private.learner_goals(id),
    config_id uuid not null references app_private.assessment_configs(id),
    baseline_id uuid references app_private.assessments(id),
    mode text not null check (mode in ('INITIAL','REASSESS')),
    status text not null default 'ACTIVE' check (status in ('ACTIVE','PAUSED','COMPLETED','CANCELLED')),
    scope_snapshot jsonb not null check (jsonb_typeof(scope_snapshot)='object'),
    created_at timestamptz not null default now(),
    expires_at timestamptz not null,
    finished_at timestamptz,
    stop_reason text,
    result_flags jsonb not null default '{}' check (jsonb_typeof(result_flags)='object'),
    check (expires_at>created_at),
    check ((mode='INITIAL' and baseline_id is null) or (mode='REASSESS' and baseline_id is not null)),
    check ((status in ('ACTIVE','PAUSED') and finished_at is null)
        or (status in ('COMPLETED','CANCELLED') and finished_at is not null and stop_reason is not null)),
    check (baseline_id is null or baseline_id<>id)
);
create unique index one_open_assessment_per_goal on app_private.assessments(goal_id) where status in ('ACTIVE','PAUSED');
create table app_private.assessment_candidates (
    assessment_id uuid not null references app_private.assessments(id),
    question_version_id uuid not null references app_private.question_versions(id),
    parameter_id uuid not null,
    family_key uuid not null,
    primary key(assessment_id,question_version_id),
    foreign key(parameter_id,question_version_id) references app_private.question_parameters(id,question_version_id)
);
create table app_private.assessment_items (
    id uuid primary key default gen_random_uuid(),
    assessment_id uuid not null,
    question_version_id uuid not null,
    slot_no integer not null check (slot_no>0),
    state text not null default 'ISSUED' check (state in ('ISSUED','ANSWERED','VOID')),
    option_order jsonb not null check (jsonb_typeof(option_order)='array'),
    selected_option text,
    is_correct boolean,
    issued_at timestamptz not null default now(),
    answered_at timestamptz,
    selection_trace jsonb not null default '{}' check (jsonb_typeof(selection_trace)='object'),
    void_reason text,
    unique(assessment_id,slot_no),
    unique(assessment_id,question_version_id),
    foreign key(assessment_id,question_version_id) references app_private.assessment_candidates(assessment_id,question_version_id),
    check ((state='ANSWERED' and selected_option is not null and is_correct is not null and answered_at is not null)
        or (state in ('ISSUED','VOID') and selected_option is null and is_correct is null and answered_at is null)),
    check (state<>'VOID' or void_reason is not null),
    check (answered_at is null or answered_at>=issued_at)
);
create unique index one_issued_item_per_session on app_private.assessment_items(assessment_id) where state='ISSUED';
create table app_private.assessment_skill_states (
    assessment_id uuid not null references app_private.assessments(id),
    skill_id uuid not null references app_private.skills(id),
    log_weights jsonb not null check (jsonb_typeof(log_weights)='array' and jsonb_array_length(log_weights)>0),
    answered_count integer not null default 0 check (answered_count>=0),
    diagnosis_state jsonb not null default '{}' check (jsonb_typeof(diagnosis_state)='object'),
    updated_at timestamptz not null default now(),
    primary key(assessment_id,skill_id)
);
create table app_private.skill_results (
    assessment_id uuid not null,
    skill_id uuid not null,
    theta_hat app_private.finite_float,
    posterior_sd app_private.finite_float check (posterior_sd>=0),
    evidence_count integer not null check (evidence_count>=0),
    target_theta app_private.finite_float not null,
    status text not null check (status in ('MET','BELOW','INSUFFICIENT')),
    diagnosis_snapshot jsonb not null default '{}' check (jsonb_typeof(diagnosis_snapshot)='object'),
    parameter_kind text not null check (parameter_kind in ('PROVISIONAL','CALIBRATED','MIXED')),
    scale_key app_private.nonempty_text not null,
    published_at timestamptz not null default now(),
    primary key(assessment_id,skill_id),
    foreign key(assessment_id,skill_id) references app_private.assessment_skill_states(assessment_id,skill_id),
    check ((theta_hat is null)=(posterior_sd is null)),
    check (evidence_count>0 or (theta_hat is null and status='INSUFFICIENT')),
    check (status='INSUFFICIENT' or (evidence_count>0 and theta_hat is not null))
);

create table app_private.learning_plans (
    id uuid primary key default gen_random_uuid(),
    goal_id uuid not null references app_private.learner_goals(id),
    based_on_assessment_id uuid not null references app_private.assessments(id),
    version integer not null check (version>0),
    status text not null default 'DRAFT' check (status in ('DRAFT','ACTIVE','COMPLETED','SUPERSEDED','REJECTED')),
    parent_plan_id uuid references app_private.learning_plans(id),
    ai_run_id uuid references app_private.ai_runs(id),
    summary app_private.nonempty_text not null,
    created_at timestamptz not null default now(),
    confirmed_at timestamptz,
    unique(goal_id,version),
    check (parent_plan_id is null or parent_plan_id<>id),
    check (status not in ('ACTIVE','COMPLETED','SUPERSEDED') or confirmed_at is not null)
);
create unique index one_active_plan_per_goal on app_private.learning_plans(goal_id) where status='ACTIVE';
create table app_private.learning_tasks (
    id uuid primary key default gen_random_uuid(),
    plan_id uuid not null references app_private.learning_plans(id),
    skill_id uuid not null references app_private.skills(id),
    position integer not null check (position>0),
    task_type text not null check (task_type in ('STUDY','PRACTICE','REASSESS')),
    title app_private.nonempty_text not null,
    reason app_private.nonempty_text not null,
    criteria jsonb not null check (jsonb_typeof(criteria)='object'),
    source_refs jsonb not null default '[]' check (jsonb_typeof(source_refs)='array'),
    status text not null default 'PENDING' check (status in ('PENDING','IN_PROGRESS','COMPLETED','SKIPPED')),
    completed_at timestamptz,
    carried_from_id uuid references app_private.learning_tasks(id),
    unique(plan_id,position),
    check ((status='COMPLETED')=(completed_at is not null)),
    check (carried_from_id is null or carried_from_id<>id)
);
create table app_private.practice_items (
    id uuid primary key default gen_random_uuid(),
    goal_id uuid not null references app_private.learner_goals(id),
    task_id uuid references app_private.learning_tasks(id),
    question_version_id uuid not null references app_private.question_versions(id),
    ai_run_id uuid references app_private.ai_runs(id),
    state text not null default 'ISSUED' check (state in ('ISSUED','ANSWERED','VOID')),
    option_order jsonb not null check (jsonb_typeof(option_order)='array'),
    selected_option text,
    hint_count integer not null default 0 check (hint_count>=0),
    is_correct boolean,
    issued_at timestamptz not null default now(),
    answered_at timestamptz,
    void_reason text,
    check ((state='ANSWERED' and selected_option is not null and is_correct is not null and answered_at is not null)
        or (state in ('ISSUED','VOID') and selected_option is null and is_correct is null and answered_at is null)),
    check (state<>'VOID' or void_reason is not null),
    check (answered_at is null or answered_at>=issued_at)
);
create table app_private.question_exposures (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id),
    question_version_id uuid not null references app_private.question_versions(id),
    family_key uuid not null,
    kind text not null check (kind in ('ASSESSMENT','PRACTICE','SOLUTION')),
    context_id uuid not null,
    created_at timestamptz not null default now(),
    unique(user_id,kind,context_id,question_version_id),
    unique(id,user_id)
);
create table app_private.question_reports (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id),
    exposure_id uuid not null,
    reason app_private.nonempty_text not null,
    status text not null default 'OPEN' check (status in ('OPEN','IN_REVIEW','RESOLVED','REJECTED')),
    resolved_by uuid references public.profiles(id),
    resolution text,
    resolved_at timestamptz,
    created_at timestamptz not null default now(),
    foreign key(exposure_id,user_id) references app_private.question_exposures(id,user_id),
    check ((status in ('RESOLVED','REJECTED') and resolved_by is not null and resolution is not null and resolved_at is not null)
        or (status in ('OPEN','IN_REVIEW') and resolved_at is null))
);
create table app_private.audit_events (
    id uuid primary key default gen_random_uuid(),
    actor_user_id uuid references public.profiles(id),
    processor text,
    action app_private.nonempty_text not null,
    entity_type app_private.nonempty_text not null,
    entity_id uuid not null,
    details jsonb not null default '{}' check (jsonb_typeof(details)='object'),
    outcome app_private.nonempty_text not null,
    created_at timestamptz not null default now(),
    check (actor_user_id is not null or nullif(btrim(processor),'') is not null)
);
create table app_private.request_receipts (
    user_id uuid not null references public.profiles(id),
    operation app_private.nonempty_text not null,
    idempotency_key uuid not null,
    request_hash text not null check (request_hash ~ '^[a-f0-9]{64}$'),
    resource_id uuid,
    response_meta jsonb not null check (jsonb_typeof(response_meta)='object'),
    created_at timestamptz not null default now(),
    primary key(user_id,operation,idempotency_key)
);

-- Selectivity/history/exposure indexes; all FK prefixes receive a supporting index below.
create index question_version_filter on app_private.question_versions(skill_id,level,review_status,retired_at);
create index question_version_family on app_private.question_versions(family_key);
create index question_technologies_gin on app_private.question_versions using gin(technologies);
create index assessment_goal_history on app_private.assessments(goal_id,created_at desc,id);
create index exposure_family_history on app_private.question_exposures(user_id,family_key,created_at);
create index exposure_question on app_private.question_exposures(user_id,question_version_id);
create index practice_goal_history on app_private.practice_items(goal_id,issued_at desc,id);
create index ai_runs_queue on app_private.ai_runs(status,lease_until,deadline_at);
create index audit_entity_history on app_private.audit_events(entity_type,entity_id,created_at desc);

do $$
declare f record;
begin
    for f in
        select c.oid,c.conrelid,n.nspname,t.relname,
            string_agg(quote_ident(a.attname),',' order by k.ordinality) as columns
        from pg_constraint c
        join pg_class t on t.oid=c.conrelid
        join pg_namespace n on n.oid=t.relnamespace
        cross join lateral unnest(c.conkey) with ordinality k(attnum,ordinality)
        join pg_attribute a on a.attrelid=c.conrelid and a.attnum=k.attnum
        where c.contype='f' and n.nspname='app_private'
            and not exists (select 1 from pg_index i where i.indrelid=c.conrelid
                and i.indpred is null and i.indisvalid
                and array(select a from unnest(i.indkey) with ordinality as x(a,pos)
                    where pos<=cardinality(c.conkey) order by pos)=c.conkey)
        group by c.oid,c.conrelid,n.nspname,t.relname
    loop
        execute format('create index %I on %I.%I (%s)', 'fk_'||left(f.relname,30)||'_'||substr(md5(f.columns),1,8),f.nspname,f.relname,f.columns);
    end loop;
end $$;

-- Deny client access until the module-specific policies in the next migration.
do $$ declare t record; begin
    for t in select tablename from pg_tables where schemaname='app_private' loop
        execute format('alter table app_private.%I enable row level security',t.tablename);
    end loop;
end $$;
revoke all on all tables in schema app_private from public,anon,authenticated,service_role;
revoke all on all sequences in schema app_private from public,anon,authenticated,service_role;
commit;
