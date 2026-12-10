begin;
alter table app_private.learning_plans add column policy_snapshot jsonb not null default '{}' check(jsonb_typeof(policy_snapshot)='object');
alter table app_private.practice_items add column content_snapshot jsonb not null default '{}' check(jsonb_typeof(content_snapshot)='object');
create unique index plan_one_ai_materialization on app_private.learning_plans(ai_run_id) where ai_run_id is not null;
create unique index practice_one_issued_task on app_private.practice_items(task_id) where task_id is not null and state='ISSUED';
grant select on app_private.operation_configs to tn_learning;
create policy learning_operation_read on app_private.operation_configs for select to tn_learning
    using(status='ACTIVE' and app_private.has_app_role('learner'));
grant execute on function app_private.ai_assessment_usable(uuid) to tn_learning,tn_assessment;
-- Existing predicate checks the same published/calibrated evidence; no bank keys granted.
create or replace function app_private.guard_question_review() returns trigger
language plpgsql security invoker set search_path='' as $$
declare q app_private.question_versions;
begin
    select * into q from app_private.question_versions where id=new.question_version_id for update;
    if new.rubric->>'type'='PRACTICE_RELEASE_V1' then
        if q.id is null or new.decision<>'APPROVE' or q.review_status<>'APPROVED' or q.validation_status<>'VALID'
            or q.retired_at is not null or q.origin<>'AI' or q.data_scope<>'OPERATIONAL'
            or q.revision<>new.question_revision or new.rubric->>'content_hash' is distinct from q.content_hash
            or not exists(select 1 from app_private.ai_runs where id=q.ai_run_id and status='SUCCEEDED' and kind='GENERATE')
            or not app_private.has_app_role('expert') or new.reviewer_id is distinct from app_private.current_user_id()
            or not new.rubric ?& array['key_confirmed','source_checked','family_checked',
                'semantic_correctness_confirmed','grounding_checked','distractors_checked','content_hash',
                'relevance','clarity','distractor_quality']
            or exists(select 1 from unnest(array['key_confirmed','source_checked','family_checked',
                'semantic_correctness_confirmed','grounding_checked','distractors_checked']) k
                where new.rubric->k is distinct from 'true'::jsonb)
            or exists(select 1 from unnest(array['relevance','clarity','distractor_quality']) k
                where jsonb_typeof(new.rubric->k) is distinct from 'number' or (new.rubric->>k)::integer not between 1 and 4)
            or not exists(select 1 from app_private.question_sources where question_version_id=q.id)
            or exists(select 1 from app_private.question_sources qs
                left join app_private.source_chunks c on c.id=qs.chunk_id
                left join app_private.source_versions s on s.id=c.source_version_id
                where qs.question_version_id=q.id and (c.id is null or s.status<>'ACTIVE')) then
            raise exception 'Practice release requires exact reviewed content and active grounded sources' using errcode='23514';
        end if;
        return new;
    end if;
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
create or replace function app_private.apply_question_review() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if new.rubric->>'type'='PRACTICE_RELEASE_V1' then return null; end if;
    update app_private.question_versions set review_status=case new.decision
        when 'APPROVE' then 'APPROVED' when 'REJECT' then 'REJECTED' else 'REVISE' end,
        validation_status=case new.decision when 'APPROVE' then 'VALID' else 'DRAFT' end
        where id=new.question_version_id;
    return new;
end $$;


create function app_private.practice_question_ready(question uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select exists(select 1 from app_private.question_versions q where q.id=question
        and q.retired_at is null and q.review_status='APPROVED' and q.validation_status in ('VALID','PRACTICE_READY')
        and q.data_scope='OPERATIONAL' and (q.origin='EXPERT' or (
            exists(select 1 from app_private.ai_runs r where r.id=q.ai_run_id and r.status='SUCCEEDED' and r.kind='GENERATE')
            and exists(select 1 from app_private.question_reviews r where r.question_version_id=q.id
                and r.question_revision=q.revision and r.decision='APPROVE'
                and r.rubric->>'type'='PRACTICE_RELEASE_V1' and r.rubric->>'content_hash'=q.content_hash)
            and exists(select 1 from app_private.question_sources where question_version_id=q.id)
            and not exists(select 1 from app_private.question_sources qs
                left join app_private.source_chunks c on c.id=qs.chunk_id
                left join app_private.source_versions s on s.id=c.source_version_id
                where qs.question_version_id=q.id and (c.id is null or s.status<>'ACTIVE')))));
$$;
revoke all on function app_private.practice_question_ready(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.practice_question_ready(uuid) to tn_learning,tn_content;
create or replace function app_private.can_practice_question(question uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select app_private.has_app_role('learner') and app_private.practice_question_ready(question)
        and not exists(select 1 from app_private.assessment_candidates candidate
            join app_private.assessments a on a.id=candidate.assessment_id
            join app_private.learner_goals g on g.id=a.goal_id
            join app_private.question_versions q on q.id=question
            where g.user_id=auth.uid() and a.status in ('ACTIVE','PAUSED') and candidate.family_key=q.family_key);
$$;
create function app_private.practice_source_pins(question uuid) returns jsonb
language sql stable security definer set search_path='' as $$
    select coalesce(jsonb_agg(jsonb_build_object('chunk_id',c.id,'source_version_id',c.source_version_id,
        'text_hash',c.text_hash,'locator',c.locator) order by c.id),'[]')
        from app_private.question_sources qs join app_private.source_chunks c on c.id=qs.chunk_id
        join app_private.source_versions s on s.id=c.source_version_id
        where qs.question_version_id=question and s.status='ACTIVE'
            and (app_private.has_app_role('expert') or app_private.can_practice_question(question));
$$;
revoke all on function app_private.practice_source_pins(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.practice_source_pins(uuid) to tn_content,tn_learning;
-- RLS still checks ownership; direct runtime insertion cannot bypass research/review/source gates.
create function app_private.guard_operational_practice() returns trigger
language plpgsql security definer set search_path='' as $$
begin
    if (tg_op='INSERT' or new.state='ANSWERED') and not app_private.practice_question_ready(new.question_version_id) then
        raise exception 'Question is not operational practice ready' using errcode='23514'; end if;
    if new.state<>'VOID' and new.task_id is not null and exists(select 1 from app_private.learning_tasks t
        join app_private.learning_plans p on p.id=t.plan_id where t.id=new.task_id and p.policy_snapshot ? 'learning') then
        if not exists(select 1 from app_private.learning_tasks t
            join app_private.learning_plans p on p.id=t.plan_id
            join app_private.learner_goals g on g.id=p.goal_id join app_private.frameworks f on f.id=g.framework_id
            join app_private.question_versions q on q.id=new.question_version_id
            join app_private.operation_configs cfg on cfg.id=(p.policy_snapshot->>'config_id')::uuid
            where t.id=new.task_id and t.task_type='PRACTICE' and p.status='ACTIVE' and g.is_current
                and cfg.status='ACTIVE' and q.level=f.level and f.technology=any(q.technologies)
                and new.content_snapshot->>'question_id'=q.id::text
                and new.content_snapshot->>'content_hash'=q.content_hash
                and (new.content_snapshot->>'revision')::integer=q.revision
                and new.content_snapshot->'learning_policy'=p.policy_snapshot->'learning'
                and new.content_snapshot->'sources'=app_private.practice_source_pins(q.id)) then
            raise exception 'Practice snapshot/scope/policy mismatch' using errcode='23514'; end if;
        if new.state='ANSWERED' and (new.content_snapshot->>'expires_at')::timestamptz<=clock_timestamp() then
            raise exception 'Practice answer expired' using errcode='23514'; end if;
    end if;
    return new;
end $$;
create trigger operational_practice_guard before insert or update on app_private.practice_items
    for each row execute function app_private.guard_operational_practice();
revoke all on function app_private.guard_operational_practice() from public,anon,authenticated,service_role;
-- Strengthen managed plans only; historical plans keep their existing schema/semantics.
create function app_private.guard_managed_learning() returns trigger
language plpgsql security invoker set search_path='' as $$
declare p app_private.learning_plans; n integer; correct integer;
begin
    if tg_table_name='learning_plans' then
        if new.policy_snapshot ? 'learning' and new.parent_plan_id is not null and not exists(
            select 1 from app_private.learning_plans parent where parent.id=new.parent_plan_id
                and parent.goal_id=new.goal_id and parent.version<new.version) then
            raise exception 'Managed parent plan must be an earlier version of the same goal' using errcode='23514'; end if;
        if new.policy_snapshot ? 'learning' and new.status='COMPLETED'
            and exists(select 1 from app_private.learning_tasks where plan_id=new.id and status<>'COMPLETED') then
            raise exception 'Plan tasks not completed' using errcode='23514'; end if;
        return new;
    end if;
    select * into p from app_private.learning_plans where id=new.plan_id;
    if not p.policy_snapshot ? 'learning' then return new; end if;
    if new.carried_from_id is not null and not exists(select 1 from app_private.learning_tasks t
        where t.id=new.carried_from_id and t.plan_id=p.parent_plan_id and t.skill_id=new.skill_id
            and t.task_type=new.task_type and t.criteria=new.criteria and t.source_refs=new.source_refs
            and (new.status<>'COMPLETED' or t.status='COMPLETED')) then
        raise exception 'Carry must match exact parent task criteria and sources' using errcode='23514'; end if;
    if tg_op='UPDATE' and new.status is distinct from old.status then
        if p.status<>'ACTIVE' or old.status not in ('PENDING','IN_PROGRESS')
            or new.status not in ('IN_PROGRESS','COMPLETED')
            or exists(select 1 from app_private.learning_tasks where plan_id=p.id
                and position<new.position and status<>'COMPLETED') then
            raise exception 'Invalid task transition or prerequisite' using errcode='23514'; end if;
        if new.status='COMPLETED' and new.task_type='PRACTICE' then
            select count(*),count(*) filter(where is_correct) into n,correct from app_private.practice_items
                where task_id=new.id and state='ANSWERED'
                and (not (new.criteria->'practice'->>'require_unassisted')::boolean or hint_count=0);
            if n<(new.criteria->'practice'->>'min_answers')::integer or n=0
                or correct::double precision/n<(new.criteria->'practice'->>'min_accuracy')::double precision then
                raise exception 'Practice criteria not satisfied by server evidence' using errcode='23514'; end if;
        end if;
        if new.status='COMPLETED' and new.task_type='REASSESS' and not exists(
            select 1 from app_private.assessments a where a.goal_id=p.goal_id and a.mode='REASSESS'
                and a.baseline_id=p.based_on_assessment_id and a.created_at>=p.confirmed_at
                and app_private.ai_assessment_usable(a.id)) then
            raise exception 'Reassessment evidence not available' using errcode='23514'; end if;
    end if;
    return new;
end $$;
create trigger managed_plan_guard before insert or update on app_private.learning_plans
    for each row execute function app_private.guard_managed_learning();
create trigger managed_task_guard before insert or update on app_private.learning_tasks
    for each row execute function app_private.guard_managed_learning();
revoke all on function app_private.guard_managed_learning() from public,anon,authenticated,service_role;
create function app_private.practice_generation_status(run uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r app_private.ai_runs; q app_private.question_versions;
begin
    select * into r from app_private.ai_runs where id=run and kind='GENERATE' and app_private.owns_goal(goal_id);
    if r.id is null then return null; end if;
    select * into q from app_private.question_versions where ai_run_id=r.id order by version desc,id limit 1;
    return jsonb_build_object('id',r.id,'status',r.status,'question_version_id',q.id,
        'review_status',q.review_status,'validation_status',q.validation_status,
        'practice_ready',coalesce(app_private.can_practice_question(q.id),false),
        'reason',case when q.id is null then 'generation_pending_or_failed'
            when app_private.can_practice_question(q.id) then 'ready' else 'review_release_or_eligibility_required' end);
end $$;
revoke all on function app_private.practice_generation_status(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.practice_generation_status(uuid) to tn_learning;
create function app_private.guard_reassessment_baseline() returns trigger
language plpgsql security invoker set search_path='' as $$
declare baseline app_private.assessments;
begin
    if new.mode='REASSESS' then
        select * into baseline from app_private.assessments where id=new.baseline_id;
        if baseline.id is null or baseline.goal_id is distinct from new.goal_id or baseline.status<>'COMPLETED'
            or not app_private.ai_assessment_usable(baseline.id)
            or new.scope_snapshot->>'scale_key' is distinct from baseline.scope_snapshot->>'scale_key'
            or new.scope_snapshot->'target_scale_link' is distinct from baseline.scope_snapshot->'target_scale_link'
            or new.scope_snapshot->'skills' is distinct from baseline.scope_snapshot->'skills'
            or new.scope_snapshot->>'measurement_mode'<>'CALIBRATED'
            or new.scope_snapshot->'reassessment'->>'baseline_id' is distinct from baseline.id::text
            or new.scope_snapshot->'reassessment'->>'baseline_measurement_hash' is distinct from baseline.scope_snapshot->>'measurement_hash'
            or new.scope_snapshot->'reassessment'->>'independence_policy' is distinct from 'UNSEEN_EVER'
            or new.scope_snapshot->'reassessment'->'prior_reset' is distinct from 'true'::jsonb then
            raise exception 'Invalid reassessment baseline/scale snapshot' using errcode='23514'; end if;
    end if;
    return new;
end $$;
create trigger reassessment_baseline_guard before insert on app_private.assessments
    for each row execute function app_private.guard_reassessment_baseline();
revoke all on function app_private.guard_reassessment_baseline() from public,anon,authenticated,service_role;
commit;
