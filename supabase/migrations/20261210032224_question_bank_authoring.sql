begin;

-- External AI authorship is recorded without inventing an internal ai_run.
create table app_private.question_import_batches (
    id uuid primary key default gen_random_uuid(),
    package_name text not null check (length(btrim(package_name)) between 1 and 160),
    package_version text not null check (length(btrim(package_version)) between 1 and 40),
    artifact_sha256 text not null check (artifact_sha256 ~ '^[a-f0-9]{64}$'),
    data_class text not null check (data_class='AI_AUTHORED_CANDIDATE'),
    provenance jsonb not null check (jsonb_typeof(provenance)='object'),
    created_by uuid not null references public.profiles(id),
    created_at timestamptz not null default now(),
    unique(package_name,package_version), unique(artifact_sha256)
);
alter table app_private.question_versions
    add column revision integer not null default 1 check (revision>0),
    add column external_batch_id uuid references app_private.question_import_batches(id),
    add column data_scope text not null default 'OPERATIONAL'
        check (data_scope in ('OPERATIONAL','RESEARCH')),
    add column authoring_meta jsonb not null default '{}' check (jsonb_typeof(authoring_meta)='object');
alter table app_private.question_versions drop constraint question_versions_check;
alter table app_private.question_versions add constraint question_ai_provenance check (
    (origin='AI' and num_nonnulls(ai_run_id,external_batch_id)=1)
    or (origin='EXPERT' and external_batch_id is null)
);
alter table app_private.question_versions add constraint external_question_research_only
    check (external_batch_id is null or (origin='AI' and data_scope='RESEARCH'));
create index question_external_batch_idx on app_private.question_versions(external_batch_id);
create index question_search_page on app_private.question_versions(review_status,id);

create table app_private.question_import_items (
    batch_id uuid not null references app_private.question_import_batches(id),
    external_id text not null check (length(btrim(external_id)) between 1 and 100),
    item_sha256 text not null check (item_sha256 ~ '^[a-f0-9]{64}$'),
    question_version_id uuid not null references app_private.question_versions(id),
    primary key(batch_id,external_id)
);

create index question_batch_author_idx on app_private.question_import_batches(created_by);

create index question_import_version_idx on app_private.question_import_items(question_version_id);

-- Keep chunk references compatible; add independent bibliographic URL references.
alter table app_private.question_sources drop constraint question_sources_pkey;
alter table app_private.question_sources
    add column id uuid not null default gen_random_uuid(),
    add column reference_url text check (reference_url ~ '^https://[^/]+'),
    add column title text,
    add column locator text,
    add column license_note text,
    alter column chunk_id drop not null,
    add primary key(id),
    add unique(question_version_id,chunk_id),
    add constraint question_reference_shape check (
        (chunk_id is not null and reference_url is null)
        or (chunk_id is null and reference_url is not null and nullif(btrim(title),'') is not null
            and nullif(btrim(license_note),'') is not null)
    );
create unique index question_reference_url_unique
    on app_private.question_sources(question_version_id,reference_url) where reference_url is not null;
alter table app_private.question_reviews
    add column question_revision integer not null default 1 check (question_revision>0),
    add column rubric jsonb not null default '{}' check (jsonb_typeof(rubric)='object');

create or replace function app_private.question_is_used(question uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select ((select auth.uid()) is null or app_private.has_app_role('expert')
        or app_private.has_app_role('admin')) and
        (exists(select 1 from app_private.assessment_candidates where question_version_id=question)
         or exists(select 1 from app_private.practice_items where question_version_id=question));
$$;

create function app_private.guard_question_authoring() returns trigger
language plpgsql security invoker set search_path='' as $$
declare task_decision text;
begin
    if tg_op='INSERT' then
        if new.review_status<>'DRAFT' or new.validation_status<>'DRAFT' or new.revision<>1
            or new.retired_at is not null then
            raise exception 'Question must start as an unreviewed draft' using errcode='23514'; end if;
        if app_private.current_user_id() is not null and new.created_by<>app_private.current_user_id()
        then raise exception 'Author must match runtime identity' using errcode='42501'; end if;
    else
        if (new.id,new.question_key,new.version,new.family_key,new.origin,new.ai_run_id,
                new.external_batch_id,new.data_scope,new.created_by,new.created_at)
            is distinct from
            (old.id,old.question_key,old.version,old.family_key,old.origin,old.ai_run_id,
                old.external_batch_id,old.data_scope,old.created_by,old.created_at)
        then raise exception 'Question identity/provenance is immutable' using errcode='23514'; end if;
        if old.retired_at is not null then
            raise exception 'Retired question is immutable' using errcode='23514'; end if;
        if old.review_status='IN_REVIEW' and
            (to_jsonb(new)-array['review_status','validation_status','retired_at']) is distinct from
            (to_jsonb(old)-array['review_status','validation_status','retired_at'])
        then raise exception 'Submitted content is frozen' using errcode='23514'; end if;
        if new.review_status is distinct from old.review_status then
            if new.review_status='IN_REVIEW' then
                if old.review_status not in ('DRAFT','REVISE') or not exists(
                    select 1 from app_private.question_sources where question_version_id=old.id)
                then raise exception 'Submission needs a draft and references' using errcode='23514'; end if;
            elsif new.review_status in ('APPROVED','REJECTED','REVISE') then
                task_decision:=case new.review_status when 'APPROVED' then 'APPROVE'
                    when 'REJECTED' then 'REJECT' else 'REVISE' end;
                if old.review_status<>'IN_REVIEW' or not exists(
                    select 1 from app_private.question_reviews r where r.question_version_id=old.id
                        and r.question_revision=old.revision and r.decision=task_decision)
                then raise exception 'Review decision must come from a recorded review' using errcode='23514'; end if;
            elsif new.review_status<>'DRAFT' or old.review_status not in ('DRAFT','REVISE') then
                raise exception 'Illegal question state transition' using errcode='23514';
            end if;
        end if;
        if new.validation_status='VALID' and new.review_status<>'APPROVED' then
            raise exception 'Content validation requires approval' using errcode='23514'; end if;
        if old.review_status not in ('APPROVED','REJECTED') and not app_private.question_is_used(old.id) then
            new.revision:=old.revision+1;
        else new.revision:=old.revision; end if;
    end if;
    return new;
end $$;
create trigger question_authoring_guard before insert or update on app_private.question_versions
    for each row execute function app_private.guard_question_authoring();

create function app_private.guard_question_reference() returns trigger
language plpgsql security invoker set search_path='' as $$
declare q app_private.question_versions;
begin
    select * into q from app_private.question_versions
        where id=case when tg_op='DELETE' then old.question_version_id else new.question_version_id end
        for update;
    if q.review_status not in ('DRAFT','REVISE') or q.retired_at is not null
        or app_private.question_is_used(q.id) then
        raise exception 'References of submitted/frozen content cannot change' using errcode='23514'; end if;
    if tg_op='UPDATE' and new.question_version_id<>old.question_version_id then
        raise exception 'Reference identity cannot change' using errcode='23514'; end if;
    if tg_op='DELETE' then return old; end if;
    return new;
end $$;
create trigger question_reference_guard before insert or update or delete on app_private.question_sources
    for each row execute function app_private.guard_question_reference();

create function app_private.guard_question_review() returns trigger
language plpgsql security invoker set search_path='' as $$
declare q app_private.question_versions;
begin
    select * into q from app_private.question_versions where id=new.question_version_id for update;
    if q.review_status<>'IN_REVIEW' or q.retired_at is not null or q.revision<>new.question_revision then
        raise exception 'Review requires current submitted revision' using errcode='23514'; end if;
    if not exists(select 1 from public.profiles p join app_private.user_roles r on r.user_id=p.id
        where p.id=new.reviewer_id and p.account_status='ACTIVE' and r.role_code='expert')
        or (app_private.current_user_id() is not null and new.reviewer_id<>app_private.current_user_id())
    then raise exception 'Review requires current expert identity' using errcode='42501'; end if;
    if new.decision='APPROVE' and (
        new.rubric->'key_confirmed' is distinct from 'true'::jsonb or new.rubric->'source_checked' is distinct from 'true'::jsonb
        or new.rubric->'family_checked' is distinct from 'true'::jsonb
        or not new.rubric ?& array['key_confirmed','source_checked','family_checked']
    ) then raise exception 'Approval needs explicit key/source/family checks' using errcode='23514'; end if;
    return new;
end $$;
create trigger question_review_guard before insert on app_private.question_reviews
    for each row execute function app_private.guard_question_review();
create or replace function app_private.apply_question_review() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    update app_private.question_versions set review_status=case new.decision
        when 'APPROVE' then 'APPROVED' when 'REJECT' then 'REJECTED' else 'REVISE' end,
        validation_status=case new.decision when 'APPROVE' then 'VALID' else 'DRAFT' end
        where id=new.question_version_id;
    return new;
end $$;

-- External research content cannot enter formal assessment even with forged parameters.
create function app_private.guard_research_assessment() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if exists(select 1 from app_private.question_versions where id=new.question_version_id
        and data_scope<>'OPERATIONAL') then
        raise exception 'Research questions cannot enter formal assessment' using errcode='23514'; end if;
    return new;
end $$;
create trigger research_assessment_guard before insert on app_private.assessment_candidates
    for each row execute function app_private.guard_research_assessment();

-- Runtime: admin can edit drafts; only expert can record reviews. No client table access.
do $$ declare t text; begin
    foreach t in array array['question_versions','question_sources'] loop
        execute format('drop policy content_write on app_private.%I',t);
        execute format('create policy content_write on app_private.%I for all to tn_content
            using(app_private.has_app_role(''expert'') or app_private.has_app_role(''admin''))
            with check(app_private.has_app_role(''expert'') or app_private.has_app_role(''admin''))',t);
    end loop;
    foreach t in array array['question_import_batches','question_import_items'] loop
        execute format('alter table app_private.%I enable row level security',t);
        execute format('revoke all on app_private.%I from public,anon,authenticated,service_role',t);
        execute format('grant select,insert on app_private.%I to tn_content',t);
        execute format('create policy content_import on app_private.%I for all to tn_content
            using(app_private.has_app_role(''expert'') or app_private.has_app_role(''admin''))
            with check(app_private.has_app_role(''expert'') or app_private.has_app_role(''admin''))',t);
        execute format('create trigger immutable_import before update or delete on app_private.%I
            for each row execute function app_private.reject_mutation()',t);
    end loop;
end $$;
create policy admin_review_read on app_private.question_reviews for select to tn_content
    using(app_private.has_app_role('admin'));
create policy admin_parameter_read on app_private.question_parameters for select to tn_content
    using(app_private.has_app_role('admin'));
revoke execute on all functions in schema app_private from public,anon,authenticated,service_role;
commit;
