begin;
-- BEFORE STATEMENT runs before config row locks. No UPDATE grant to agents.
-- Retirement/replacement linearizes at commit while the exclusive policy fence is held.
create function app_private.ai_policy_fence() returns trigger
language plpgsql security definer set search_path='' as $$
begin
    perform pg_advisory_xact_lock(247,9);
    return null;
end $$;
create trigger a0_ai_policy_fence before insert or update or delete on app_private.operation_configs
    for each statement execute function app_private.ai_policy_fence();
revoke all on function app_private.ai_policy_fence() from public,anon,authenticated,service_role;

-- Content authoring participates in the same normalized-stem fence as the AI sink.
-- Preserve ordinary version/family authoring semantics. A different question key may
-- not introduce an exact duplicate of a Phase-8 generated operational candidate.
-- Content-first: the AI sink returns NULL; AI-first: content authoring rejects.
create function app_private.ai_candidate_stem_fence() returns trigger
language plpgsql security definer set search_path='' as $$
declare normalized text;
begin
    normalized:=lower(regexp_replace(btrim(new.stem),'\s+',' ','g'));
    perform pg_advisory_xact_lock(hashtextextended(normalized,248));
    if exists(select 1 from app_private.question_versions q
        join app_private.ai_runs r on r.id=q.ai_run_id
        where r.model_config ? 'policy' and q.data_scope='OPERATIONAL'
        and q.question_key<>new.question_key
        and lower(regexp_replace(btrim(q.stem),'\s+',' ','g'))=normalized) then
        raise exception 'Exact duplicate of AI candidate' using errcode='23514';
    end if;
    return new;
end $$;
create trigger a0_ai_candidate_stem_fence before insert or update of stem on app_private.question_versions
    for each row execute function app_private.ai_candidate_stem_fence();
revoke all on function app_private.ai_candidate_stem_fence() from public,anon,authenticated,service_role;

-- NULL is the sole recoverable outcome (known exact duplicate); all other failures raise.
create or replace function app_private.persist_ai_candidate(run_id uuid) returns uuid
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
       or q->>'level' is distinct from ctx->>'level' or q->>'technology' is distinct from ctx->>'technology' then
        raise exception 'Invalid candidate' using errcode='23514'; end if;
    perform pg_advisory_xact_lock(hashtextextended(lower(regexp_replace(btrim(q->>'stem'),'\s+',' ','g')),248));
    if app_private.ai_duplicate(q->>'stem') then return null; end if;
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
commit;
