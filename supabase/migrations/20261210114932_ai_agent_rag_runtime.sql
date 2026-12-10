begin;
create role tn_agents_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
create role tn_rag_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
grant connect on database postgres to tn_agents_api,tn_rag_api;
grant tn_agents to tn_agents_api with inherit false,set true;
grant tn_rag to tn_rag_api with inherit false,set true;
-- Phase 8: reuse existing tables. No hosted resources or production config is installed.
-- Runtime logins are provisioned separately; capabilities remain NOLOGIN/NOBYPASSRLS.
grant select on app_private.operation_configs to tn_agents,tn_rag;
create policy ai_operation_read on app_private.operation_configs for select to tn_agents,tn_rag
    using(status='ACTIVE' and (app_private.has_app_role('learner') or app_private.has_app_role('expert')));
grant insert on app_private.source_versions,app_private.source_skills to tn_rag;
create policy source_skill_ingest on app_private.source_skills for insert to tn_rag
    with check(app_private.has_app_role('expert'));

-- Do not let mutable media metadata redirect an activated immutable source artifact.
create function app_private.guard_activated_source_media() returns trigger
language plpgsql security definer set search_path='' as $$
begin
    if old.purpose='SOURCE' and exists(select 1 from app_private.source_versions
        where media_object_id=old.id) then
        if tg_op='DELETE' or to_jsonb(new) is distinct from to_jsonb(old) then
            raise exception 'Bound source media is immutable' using errcode='23514'; end if;
    end if;
    if tg_op='DELETE' then return old; end if;
    return new;
end $$;
create trigger activated_source_media_guard before update or delete on app_private.media_objects
    for each row execute function app_private.guard_activated_source_media();
revoke all on function app_private.guard_activated_source_media() from public,anon,authenticated,service_role;
create index source_media_reference on app_private.source_versions(media_object_id);

-- A trigger-only fence serializes source withdrawal against result finalization.
create function app_private.ai_source_fence() returns trigger
language plpgsql security definer set search_path='' as $$
begin
    perform pg_advisory_xact_lock(247,8);
    if tg_op='DELETE' then return old; end if;
    return new;
end $$;
create trigger a0_ai_source_fence before update or delete on app_private.source_versions
    for each row execute function app_private.ai_source_fence();
revoke all on function app_private.ai_source_fence() from public,anon,authenticated,service_role;

-- Quota is not the existing concurrent reservation. Conservatively charge every created
-- job's worst-case envelope for the configured window, including FAILED jobs/unknown usage.
create function app_private.ai_window_quota() returns trigger
language plpgsql security definer set search_path='' as $$
declare p jsonb; owner_id uuid; window_start timestamptz; units numeric; n bigint;
begin
    -- Legacy pre-Phase-8 jobs retain their original reservation semantics.
    if not new.model_config ? 'policy' then return new; end if;
    perform pg_advisory_xact_lock(247,3);
    select settings->'ai_agent' into p from app_private.operation_configs where status='ACTIVE';
    if p is null or not p ?& array['version','quota_window_seconds','reservation_units',
       'user_quota_units','global_quota_units','user_max_jobs','global_max_jobs']
       or new.model_config->'policy' is distinct from p then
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
create trigger ai_window_quota before insert on app_private.ai_runs
    for each row execute function app_private.ai_window_quota();
revoke all on function app_private.ai_window_quota() from public,anon,authenticated,service_role;

create function app_private.ai_lease_guard() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if not new.model_config ? 'policy' then return new; end if;
    if new.status='RUNNING' and old.status='QUEUED' then
        if new.attempt_count<>old.attempt_count+1 or new.lease_until<=clock_timestamp()
           or new.lease_until>new.deadline_at or new.deadline_at<=clock_timestamp()
           or new.attempt_count>(new.model_config->'policy'->>'max_claims')::integer then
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
create trigger ai_lease_guard before update on app_private.ai_runs
    for each row execute function app_private.ai_lease_guard();
revoke all on function app_private.ai_lease_guard() from public,anon,authenticated,service_role;


-- Read only predicate: agents never receive assessment question keys or pool content.
create function app_private.ai_assessment_usable(assessment uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select app_private.owns_assessment(assessment) and app_private.has_app_role('learner')
      and exists(select 1 from app_private.assessments a join app_private.assessment_configs cfg on cfg.id=a.config_id
        where a.id=assessment and a.status='COMPLETED' and cfg.measurement_mode='CALIBRATED')
      and exists(select 1 from app_private.skill_results where assessment_id=assessment)
      and not exists(select 1 from app_private.skill_results where assessment_id=assessment
        and (status not in ('MET','BELOW') or theta_hat is null
             or diagnosis_snapshot->'publication_eligible' is distinct from 'true'::jsonb))
      and not exists(select 1 from app_private.assessment_items i
        join app_private.assessment_candidates ac on ac.assessment_id=i.assessment_id and ac.question_version_id=i.question_version_id
        join app_private.question_versions q on q.id=i.question_version_id
        join app_private.question_parameters p on p.id=ac.parameter_id
        where i.assessment_id=assessment and i.state='ANSWERED'
        and (q.retired_at is not null or q.review_status<>'APPROVED' or q.validation_status<>'VALID'
             or q.data_scope<>'OPERATIONAL' or p.retired_at is not null or p.kind<>'CALIBRATED'));
$$;
revoke all on function app_private.ai_assessment_usable(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_assessment_usable(uuid) to tn_agents;

-- Boolean-only duplicate check never returns private bank text or keys to agents.
create function app_private.ai_duplicate(stem_text text) returns boolean
language sql stable security definer set search_path='' as $$
    select app_private.has_app_role('learner') and exists(
        select 1 from app_private.question_versions
        where lower(regexp_replace(btrim(stem),'\s+',' ','g'))=
              lower(regexp_replace(btrim(stem_text),'\s+',' ','g')));
$$;
revoke all on function app_private.ai_duplicate(text) from public,anon,authenticated,service_role;
grant execute on function app_private.ai_duplicate(text) to tn_agents;

-- Narrow candidate sink instead of granting agents general bank write/read permissions.
-- Payload comes only from the immutable terminal run, never a separate learner argument.
create function app_private.persist_ai_candidate(run_id uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare r app_private.ai_runs; q jsonb; ctx jsonb; chunk text; source_count integer;
begin
    perform pg_advisory_xact_lock_shared(247,8);
    select * into r from app_private.ai_runs where id=run_id;
    if r.id is null or not app_private.owns_goal(r.goal_id) or not app_private.has_app_role('learner')
       or r.status<>'SUCCEEDED' or r.kind<>'GENERATE' then
        raise exception 'Candidate requires owned successful run' using errcode='42501'; end if;
    q:=r.result_ref->'candidate';ctx:=r.request_data->'context';
    if exists(select 1 from app_private.question_versions where id=r.id and ai_run_id=r.id) then
        return r.id; end if;
    if q is null or q->>'skill_id' is distinct from r.request_data->'request'->>'skill_id'
       or q->>'level' is distinct from ctx->>'level' or q->>'technology' is distinct from ctx->>'technology'
       or app_private.ai_duplicate(q->>'stem') then
        raise exception 'Invalid or duplicate candidate' using errcode='23514'; end if;
    perform pg_advisory_xact_lock(hashtextextended(lower(regexp_replace(btrim(q->>'stem'),'\s+',' ','g')),248));
    if app_private.ai_duplicate(q->>'stem') then raise exception 'Duplicate candidate' using errcode='23514'; end if;
    select count(*) into source_count from jsonb_array_elements_text(q->'source_ids');
    if source_count=0 or source_count<>(select count(distinct value) from jsonb_array_elements_text(q->'source_ids')) then
        raise exception 'Candidate needs distinct sources' using errcode='23514'; end if;
    for chunk in select jsonb_array_elements_text(q->'source_ids') loop
        if not exists(select 1 from app_private.source_chunks c join app_private.source_versions s on s.id=c.source_version_id
            where c.id=chunk::uuid and s.status='ACTIVE' and exists(
                select 1 from jsonb_array_elements(r.result_ref->'sources') pin
                where pin->>'chunk_id'=chunk and pin->>'text_hash'=c.text_hash)) then
            raise exception 'Source withdrawn or ungrounded candidate' using errcode='23514'; end if;
    end loop;
    insert into app_private.question_versions(id,question_key,version,family_key,skill_id,level,technologies,
        kind,origin,stem,code_snippet,options,correct_option,explanation,distractor_tags,content_hash,
        created_by,ai_run_id,data_scope,authoring_meta)
    values(r.id,r.id,1,r.id,(q->>'skill_id')::uuid,q->>'level',array[q->>'technology'],
        case when nullif(q->>'code_snippet','') is null then 'SINGLE_CHOICE' else 'CODE_SINGLE_CHOICE' end,
        'AI',q->>'stem',q->>'code_snippet',q->'options',q->>'correct_option',q->>'explanation',
        q->'distractor_tags',r.result_ref->>'content_hash',auth.uid(),r.id,'OPERATIONAL',
        jsonb_build_object('knowledge_objective',q->>'knowledge_objective',
            'expected_difficulty',q->>'difficulty_hint','explanation_distractors',q->'distractor_explanations',
            'validation_scope','STRUCTURAL_ONLY_SEMANTIC_UNKNOWN'));
    for chunk in select jsonb_array_elements_text(q->'source_ids') loop
        insert into app_private.question_sources(question_version_id,chunk_id,note)
        values(r.id,chunk::uuid,'AI candidate; structural validation only; expert review required');
    end loop;
    -- Flush deferred readiness constraints while still inside this narrow definer
    -- capability. No general bank SELECT is granted to the caller at commit time.
    set constraints app_private.question_ready,app_private.question_source_ready immediate;
    set constraints app_private.question_ready,app_private.question_source_ready deferred;
    return r.id;
end $$;
revoke all on function app_private.persist_ai_candidate(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.persist_ai_candidate(uuid) to tn_agents;
-- Independent queue/quota history lookup index; no vector model-specific production index is invented.
create index ai_run_window_created on app_private.ai_runs(created_at,goal_id);
commit;
