begin;

create function app_private.reject_mutation() returns trigger
language plpgsql security invoker set search_path='' as $$
begin raise exception '% is append-only',tg_table_name using errcode='23514'; end $$;

create function app_private.guard_version() returns trigger
language plpgsql security invoker set search_path='' as $$
declare old_row jsonb; new_row jsonb; frozen boolean; allowed text[];
begin
    old_row:=to_jsonb(old);
    if tg_table_name in ('frameworks','assessment_configs','operation_configs','source_versions') then
        frozen:=old_row->>'status' not in ('DRAFT','FAILED','PROCESSING','READY');
        allowed:=array['status','retired_at'];
    elsif tg_table_name='question_versions' then
        frozen:=old.review_status='APPROVED' or old.validation_status='PRACTICE_READY'
            or app_private.question_is_used(old.id);
        allowed:=array['review_status','retired_at'];
    elsif tg_table_name='question_parameters' then
        frozen:=old.activated_at is not null
            or app_private.parameter_is_used(old.id);
        allowed:=array['retired_at'];
    else
        frozen:=true; allowed:=array[]::text[];
    end if;
    if tg_op='DELETE' then
        if frozen then raise exception 'Cannot delete frozen %',tg_table_name using errcode='23514'; end if;
        return old;
    end if;
    new_row:=to_jsonb(new);
    if frozen and ((new_row-allowed) is distinct from (old_row-allowed)) then
        raise exception 'Create a new version instead of editing %',tg_table_name using errcode='23514';
    end if;
    if frozen and old_row ? 'status' and new_row->>'status' is distinct from old_row->>'status'
        and not (old_row->>'status' in ('PUBLISHED','ACTIVE') and new_row->>'status'='RETIRED') then
        raise exception 'Illegal published version transition' using errcode='23514';
    end if;
    if tg_table_name='question_versions' and old_row->>'review_status'='APPROVED' and new_row->>'review_status'<>old_row->>'review_status'
        and new_row->>'review_status' not in ('REJECTED','REVISE') then
        raise exception 'Illegal review transition for frozen question' using errcode='23514';
    end if;
    if old_row->>'retired_at' is not null and new_row->>'retired_at' is distinct from old_row->>'retired_at' then
        raise exception 'Retirement cannot be reversed' using errcode='23514';
    end if;
    return new;
end $$;

create function app_private.validate_question() returns trigger
language plpgsql security invoker set search_path='' as $$
declare n integer; ids integer; bodies integer;
begin
    perform pg_advisory_xact_lock(hashtextextended(new.question_key::text,77));
    if exists(select 1 from app_private.question_versions
        where question_key=new.question_key and family_key<>new.family_key) then
        raise exception 'Question family must be stable across versions' using errcode='23514';
    end if;
    select count(*),count(distinct o->>'id'),count(distinct lower(btrim(o->>'text')))
        into n,ids,bodies from jsonb_array_elements(new.options) o;
    if n<2 or n>8 or n<>ids or n<>bodies or exists(
        select 1 from jsonb_array_elements(new.options) o
        where jsonb_typeof(o)<>'object' or jsonb_typeof(o->'id') is distinct from 'string'
            or jsonb_typeof(o->'text') is distinct from 'string'
            or nullif(btrim(o->>'id'),'') is null or nullif(btrim(o->>'text'),'') is null
    ) or not exists(select 1 from jsonb_array_elements(new.options) o where o->>'id'=new.correct_option)
    then raise exception 'Invalid question options/correct option' using errcode='23514'; end if;
    if new.distractor_tags ? new.correct_option or exists(
        select 1 from jsonb_object_keys(new.distractor_tags) k
        where not exists(select 1 from jsonb_array_elements(new.options) o where o->>'id'=k)
    ) then raise exception 'Invalid distractor tags' using errcode='23514'; end if;
    if exists(select 1 from unnest(new.technologies) t
        where t is null or not exists(select 1 from app_private.technologies where code=t)) then
        raise exception 'Unknown technology' using errcode='23514';
    end if;
    return new;
end $$;

create function app_private.check_question_ready() returns trigger
language plpgsql security invoker set search_path='' as $$
declare q app_private.question_versions;
begin
    if tg_table_name='question_sources' then
        select * into q from app_private.question_versions where id=coalesce(new.question_version_id,old.question_version_id);
    else
        select * into q from app_private.question_versions where id=new.id;
    end if;
    if q.origin='AI' and q.validation_status='PRACTICE_READY' and not exists(
        select 1 from app_private.question_sources qs
        join app_private.source_chunks c on c.id=qs.chunk_id
        join app_private.source_versions s on s.id=c.source_version_id
        where qs.question_version_id=q.id and s.status='ACTIVE'
    ) then raise exception 'AI practice question requires active source evidence' using errcode='23514'; end if;
    return null;
end $$;

create function app_private.guard_framework_skills() returns trigger
language plpgsql security invoker set search_path='' as $$
declare f uuid; s text;
begin
    f:=case when tg_op='DELETE' then old.framework_id else new.framework_id end;
    select status into s from app_private.frameworks where id=f for update;
    if s<>'DRAFT' or (tg_op='UPDATE' and new.framework_id<>old.framework_id) then
        raise exception 'Published framework skills are frozen' using errcode='23514';
    end if;
    if tg_op='DELETE' then return old; end if;
    return new;
end $$;

create function app_private.validate_publication() returns trigger
language plpgsql security invoker set search_path='' as $$
declare settings jsonb; weights jsonb; total numeric;
begin
    if tg_table_name='frameworks' then
        if new.status='PUBLISHED' and not exists(select 1 from app_private.framework_skills where framework_id=new.id) then
            raise exception 'Cannot publish empty framework' using errcode='23514';
        end if;
    elsif tg_table_name='assessment_configs' and new.status='PUBLISHED' then
        settings:=new.settings;
        if not settings ?& array['method','grid','prior','thresholds','weights','exclusions','policy_version','min_items','max_items','approved_by']
            or jsonb_typeof(settings->'grid') is distinct from 'array'
            or jsonb_array_length(settings->'grid')<2
            or jsonb_typeof(settings->'prior') is distinct from 'array'
            or jsonb_array_length(settings->'prior')<>jsonb_array_length(settings->'grid')
            or jsonb_typeof(settings->'thresholds') is distinct from 'object'
            or jsonb_typeof(settings->'exclusions') is distinct from 'object'
            or (settings->>'min_items') !~ '^[1-9][0-9]*$'
            or (settings->>'max_items') !~ '^[1-9][0-9]*$'
            or (settings->>'min_items')::numeric>(settings->>'max_items')::numeric
            or nullif(settings->>'policy_version','') is null then
            raise exception 'Incomplete assessment configuration' using errcode='23514';
        end if;
        if not exists(select 1 from public.profiles p join app_private.user_roles r on r.user_id=p.id
            where p.id=(settings->>'approved_by')::uuid and p.account_status='ACTIVE' and r.role_code='expert') then
            raise exception 'Published measurement config requires expert approval' using errcode='23514';
        end if;
        weights:=settings->'weights';
        if jsonb_typeof(weights) is distinct from 'object' or weights='{}'::jsonb
            or exists(select 1 from jsonb_each(weights) e where jsonb_typeof(e.value)<>'number' or (e.value::text)::numeric<0) then
            raise exception 'Invalid selection weights' using errcode='23514';
        end if;
        select sum(value::numeric) into total from jsonb_each_text(weights);
        if abs(total-1)>0.000000001 then raise exception 'Weights must sum to one' using errcode='23514'; end if;
        if exists(select 1 from jsonb_array_elements(settings->'grid') e where jsonb_typeof(e)<>'number')
            or exists(select 1 from jsonb_array_elements(settings->'prior') e where jsonb_typeof(e)<>'number' or e::text::numeric<0) then
            raise exception 'Invalid grid/prior' using errcode='23514'; end if;
        select sum(value::text::numeric) into total from jsonb_array_elements(settings->'prior');
        if abs(total-1)>0.000000001 then raise exception 'Prior must sum to one' using errcode='23514'; end if;
    elsif tg_table_name='operation_configs' and new.status='ACTIVE' then
        if not new.settings ?& array['policy_version','timeouts','budgets','retention','models'] then
            raise exception 'Incomplete operation configuration' using errcode='23514'; end if;
    end if;
    return new;
end $$;

-- Serialize graph writes before checking reachability. API also takes this lock before multi-edge edits.
create function app_private.validate_prerequisite() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    perform pg_advisory_xact_lock(247,1);
    if exists(with recursive ancestors(id) as (
        select new.prerequisite_id
        union select p.prerequisite_id from app_private.skill_prerequisites p join ancestors a on p.skill_id=a.id
        where not (tg_op='UPDATE' and p.skill_id=old.skill_id and p.prerequisite_id=old.prerequisite_id)
    ) select 1 from ancestors where id=new.skill_id) then
        raise exception 'Skill prerequisites must be acyclic' using errcode='23514'; end if;
    return new;
end $$;

create function app_private.validate_chunk() returns trigger
language plpgsql security invoker set search_path='' as $$
declare d integer; s text;
begin
    select dimensions into d from app_private.embedding_models where id=new.embedding_model;
    if extensions.vector_dims(new.embedding)<>d then
        raise exception 'Embedding dimension differs from model registry' using errcode='23514'; end if;
    if tg_op='UPDATE' and old.source_version_id<>new.source_version_id then
        raise exception 'Chunk source is immutable' using errcode='23514'; end if;
    select status into s from app_private.source_versions where id=new.source_version_id for update;
    if s in ('ACTIVE','RETIRED') then raise exception 'Source chunks are frozen' using errcode='23514'; end if;
    return new;
end $$;

create function app_private.validate_source() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if new.status='ACTIVE' and not exists(select 1 from app_private.source_chunks where source_version_id=new.id) then
        raise exception 'Cannot activate source without indexed chunks' using errcode='23514'; end if;
    if exists(select 1 from unnest(new.technologies) t where t is null or not exists(select 1 from app_private.technologies where code=t)) then
        raise exception 'Unknown source technology' using errcode='23514'; end if;
    if new.media_object_id is not null and not exists(select 1 from app_private.media_objects
        where id=new.media_object_id and purpose='SOURCE' and visibility='PRIVATE' and status='READY') then
        raise exception 'Source requires a ready private R2 object' using errcode='23514'; end if;
    return new;
end $$;

create function app_private.validate_goal() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if tg_op='UPDATE' then
        if (new.id,new.user_id,new.framework_id,new.created_at) is distinct from (old.id,old.user_id,old.framework_id,old.created_at) then
            raise exception 'Goal identity/framework is immutable' using errcode='23514'; end if;
    elsif not exists(select 1 from app_private.frameworks where id=new.framework_id and status='PUBLISHED') then
        raise exception 'Goal requires published framework' using errcode='23514';
    end if;
    return new;
end $$;

create function app_private.validate_assessment() returns trigger
language plpgsql security invoker set search_path='' as $$
declare owner_id uuid; base_owner uuid; framework uuid; skills jsonb;
begin
    if tg_op='INSERT' then
        if new.status<>'ACTIVE' then raise exception 'Assessment starts ACTIVE' using errcode='23514'; end if;
        if not exists(select 1 from app_private.assessment_configs where id=new.config_id and status='PUBLISHED') then
            raise exception 'Assessment requires published config' using errcode='23514'; end if;
        select framework_id into framework from app_private.learner_goals where id=new.goal_id;
        select jsonb_object_agg(skill_id::text,jsonb_build_object('weight',weight,'target_theta',target_theta,'is_required',is_required))
            into skills from app_private.framework_skills where framework_id=framework;
        -- Authoritative scope fields override caller-supplied values; extra trace/config data is retained.
        new.scope_snapshot:=new.scope_snapshot||jsonb_build_object('framework_id',framework,'skills',skills,'config_id',new.config_id);
        if new.baseline_id is not null then
            select g.user_id into owner_id from app_private.learner_goals g where id=new.goal_id;
            select g.user_id into base_owner from app_private.assessments a join app_private.learner_goals g on g.id=a.goal_id
                where a.id=new.baseline_id and a.status='COMPLETED';
            if base_owner is distinct from owner_id then raise exception 'Invalid baseline ownership/state' using errcode='23514'; end if;
        end if;
    else
        if (to_jsonb(new)-array['status','finished_at','stop_reason']) is distinct from
            (to_jsonb(old)-array['status','finished_at','stop_reason']) then
            raise exception 'Assessment snapshot is immutable' using errcode='23514'; end if;
        if old.status in ('COMPLETED','CANCELLED') or
            (new.status<>old.status and not (
                (old.status='ACTIVE' and new.status in ('PAUSED','COMPLETED','CANCELLED')) or
                (old.status='PAUSED' and new.status in ('ACTIVE','CANCELLED')))) then
            raise exception 'Illegal assessment transition' using errcode='23514'; end if;
    end if;
    return new;
end $$;

create function app_private.validate_candidate() returns trigger
language plpgsql security invoker set search_path='' as $$
declare q app_private.question_versions; p app_private.question_parameters; a app_private.assessments; c app_private.assessment_configs;
begin
    select * into a from app_private.assessments where id=new.assessment_id for update;
    if a.status<>'ACTIVE' or exists(select 1 from app_private.assessment_items where assessment_id=a.id) then
        raise exception 'Candidate snapshot is already sealed' using errcode='23514'; end if;
    select * into q from app_private.question_versions where id=new.question_version_id;
    select * into p from app_private.question_parameters where id=new.parameter_id;
    select * into c from app_private.assessment_configs where id=a.config_id;
    if q.family_key<>new.family_key or q.retired_at is not null or q.review_status<>'APPROVED'
        or q.validation_status not in ('VALID','PRACTICE_READY') or p.activated_at is null or p.retired_at is not null
        or p.scale_key<>c.scale_key or (q.origin='AI' and p.kind<>'CALIBRATED')
        or (c.measurement_mode='CALIBRATED' and p.kind<>'CALIBRATED')
        or not exists(select 1 from app_private.learner_goals g join app_private.framework_skills fs on fs.framework_id=g.framework_id
            where g.id=a.goal_id and fs.skill_id=q.skill_id) then
        raise exception 'Question/parameter not eligible for assessment' using errcode='23514'; end if;
    return new;
end $$;

create function app_private.validate_item() returns trigger
language plpgsql security invoker set search_path='' as $$
declare q app_private.question_versions; session_status text; g uuid; owner_id uuid;
begin
    select * into q from app_private.question_versions where id=new.question_version_id;
    if tg_op='UPDATE' then
        if old.state<>'ISSUED' or (to_jsonb(new)-array['state','selected_option','is_correct','answered_at','void_reason','hint_count'])
            is distinct from (to_jsonb(old)-array['state','selected_option','is_correct','answered_at','void_reason','hint_count']) then
            raise exception 'Issued item identity and terminal answer are immutable' using errcode='23514'; end if;
    elsif new.state<>'ISSUED' then raise exception 'Item starts ISSUED' using errcode='23514'; end if;
    if new.selected_option is not null then
        if not exists(select 1 from jsonb_array_elements(q.options) o where o->>'id'=new.selected_option)
            or new.is_correct is distinct from (new.selected_option=q.correct_option) then
            raise exception 'Answer option/scoring mismatch' using errcode='23514'; end if;
    end if;
    if jsonb_array_length(new.option_order)<>jsonb_array_length(q.options)
        or (select count(distinct value) from jsonb_array_elements_text(new.option_order))<>jsonb_array_length(q.options)
        or exists(select 1 from jsonb_array_elements_text(new.option_order) v
            where not exists(select 1 from jsonb_array_elements(q.options) o where o->>'id'=v)) then
        raise exception 'Option order must be a permutation' using errcode='23514'; end if;
    if tg_table_name='assessment_items' then
        select status,goal_id into session_status,g from app_private.assessments where id=new.assessment_id for update;
        if session_status<>'ACTIVE' then raise exception 'Assessment is not active' using errcode='23514'; end if;
        if tg_op='INSERT' then
            select user_id into owner_id from app_private.learner_goals where id=g;
            if q.retired_at is not null or exists(select 1 from app_private.question_exposures
                where user_id=owner_id and family_key=q.family_key) then
                raise exception 'Assessment question withdrawn or previously exposed' using errcode='23514'; end if;
        end if;
    else
        if tg_op='INSERT' and not app_private.can_practice_question(new.question_version_id)
            and (select auth.uid()) is not null then
            raise exception 'Practice would expose an open assessment question' using errcode='23514'; end if;
        if tg_op='INSERT' and (q.retired_at is not null or q.validation_status not in ('VALID','PRACTICE_READY')) then
            raise exception 'Question not ready for practice' using errcode='23514'; end if;
        if new.task_id is not null and not exists(select 1 from app_private.learning_tasks t
            join app_private.learning_plans p on p.id=t.plan_id where t.id=new.task_id and p.goal_id=new.goal_id
            and t.skill_id=q.skill_id and p.status='ACTIVE') then
            raise exception 'Practice task does not belong to active goal/skill' using errcode='23514'; end if;
        if new.ai_run_id is not null and not exists(select 1 from app_private.ai_runs
            where id=new.ai_run_id and goal_id=new.goal_id and status in ('SUCCEEDED','FALLBACK')) then
            raise exception 'Invalid practice AI run' using errcode='23514'; end if;
    end if;
    return new;
end $$;

create function app_private.record_exposure() returns trigger
language plpgsql security invoker set search_path='' as $$
declare owner_id uuid; family uuid; k text;
begin
    if tg_table_name='assessment_items' then
        select g.user_id into owner_id from app_private.assessments a join app_private.learner_goals g on g.id=a.goal_id where a.id=new.assessment_id;
        k:='ASSESSMENT';
    else
        select user_id into owner_id from app_private.learner_goals where id=new.goal_id;
        k:='PRACTICE';
    end if;
    select family_key into family from app_private.question_versions where id=new.question_version_id;
    insert into app_private.question_exposures(user_id,question_version_id,family_key,kind,context_id)
    values(owner_id,new.question_version_id,family,k,new.id);
    return new;
end $$;

create function app_private.validate_exposure() returns trigger
language plpgsql security invoker set search_path='' as $$
declare owner_id uuid; question uuid;
begin
    if new.kind='ASSESSMENT' then
        select g.user_id,i.question_version_id into owner_id,question from app_private.assessment_items i
        join app_private.assessments a on a.id=i.assessment_id join app_private.learner_goals g on g.id=a.goal_id where i.id=new.context_id;
    else
        -- SOLUTION references an existing practice item, never an open assessment item.
        select g.user_id,i.question_version_id into owner_id,question from app_private.practice_items i
        join app_private.learner_goals g on g.id=i.goal_id where i.id=new.context_id;
    end if;
    if owner_id is distinct from new.user_id or question is distinct from new.question_version_id
        or not exists(select 1 from app_private.question_versions where id=question and family_key=new.family_key) then
        raise exception 'Exposure context/owner/question mismatch' using errcode='23514'; end if;
    return new;
end $$;

create function app_private.validate_skill_state() returns trigger
language plpgsql security invoker set search_path='' as $$
declare a app_private.assessments; grid jsonb;
begin
    select * into a from app_private.assessments where id=new.assessment_id for update;
    select settings->'grid' into grid from app_private.assessment_configs where id=a.config_id;
    if a.status<>'ACTIVE' or jsonb_array_length(grid)<>jsonb_array_length(new.log_weights)
        or exists(select 1 from jsonb_array_elements(new.log_weights) v where jsonb_typeof(v)<>'number')
        or not exists(select 1 from app_private.learner_goals g join app_private.framework_skills fs on fs.framework_id=g.framework_id
            where g.id=a.goal_id and fs.skill_id=new.skill_id) then
        raise exception 'Invalid posterior state/scope' using errcode='23514'; end if;
    if new.answered_count<>(select count(*) from app_private.assessment_items i
        join app_private.question_versions q on q.id=i.question_version_id
        where i.assessment_id=new.assessment_id and q.skill_id=new.skill_id and i.state='ANSWERED') then
        raise exception 'Posterior evidence count differs from answered items' using errcode='23514'; end if;
    return new;
end $$;

create function app_private.validate_result() returns trigger
language plpgsql security invoker set search_path='' as $$
declare a app_private.assessments;
begin
    select * into a from app_private.assessments where id=new.assessment_id;
    if a.status<>'COMPLETED' then raise exception 'Results require completed assessment' using errcode='23514'; end if;
    if not exists(select 1 from app_private.assessment_skill_states
        where assessment_id=new.assessment_id and skill_id=new.skill_id and answered_count=new.evidence_count) then
        raise exception 'Result evidence differs from final state' using errcode='23514'; end if;
    if new.scale_key<>(select scale_key from app_private.assessment_configs where id=a.config_id)
        or new.target_theta<>(select fs.target_theta from app_private.learner_goals g
            join app_private.framework_skills fs on fs.framework_id=g.framework_id where g.id=a.goal_id and fs.skill_id=new.skill_id) then
        raise exception 'Result scale/target differs from frozen scope' using errcode='23514'; end if;
    return null;
end $$;

create function app_private.check_completed_results() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if new.status='COMPLETED' and (
        not exists(select 1 from app_private.assessment_skill_states where assessment_id=new.id)
        or exists(select 1 from jsonb_object_keys(new.scope_snapshot->'skills') skill
            where not exists(select 1 from app_private.assessment_skill_states s
                where s.assessment_id=new.id and s.skill_id=skill::uuid))
        or exists(select 1 from app_private.assessment_skill_states s where s.assessment_id=new.id
            and not exists(select 1 from app_private.skill_results r where r.assessment_id=s.assessment_id and r.skill_id=s.skill_id))
        or exists(select 1 from app_private.assessment_items where assessment_id=new.id and state='ISSUED')
    ) then raise exception 'Completion and all skill results must commit together' using errcode='23514'; end if;
    return null;
end $$;

create function app_private.validate_plan() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if not exists(select 1 from app_private.assessments where id=new.based_on_assessment_id and goal_id=new.goal_id and status='COMPLETED')
        or (new.parent_plan_id is not null and not exists(select 1 from app_private.learning_plans where id=new.parent_plan_id and goal_id=new.goal_id))
        or (new.ai_run_id is not null and not exists(select 1 from app_private.ai_runs where id=new.ai_run_id and goal_id=new.goal_id and status in ('SUCCEEDED','FALLBACK'))) then
        raise exception 'Plan provenance/goal mismatch' using errcode='23514'; end if;
    if tg_op='UPDATE' then
        if old.status<>'DRAFT' and (to_jsonb(new)-array['status','confirmed_at']) is distinct from
            (to_jsonb(old)-array['status','confirmed_at']) then
            raise exception 'Confirmed plan content is frozen' using errcode='23514'; end if;
        if new.status<>old.status and not (
            (old.status='DRAFT' and new.status in ('ACTIVE','REJECTED')) or
            (old.status='ACTIVE' and new.status in ('COMPLETED','SUPERSEDED'))) then
            raise exception 'Illegal plan transition' using errcode='23514'; end if;
    elsif new.status<>'DRAFT' then raise exception 'Plan starts as draft' using errcode='23514'; end if;
    if new.status='ACTIVE' and not exists(select 1 from app_private.learning_tasks where plan_id=new.id) then
        raise exception 'Cannot activate empty plan' using errcode='23514'; end if;
    if new.status='ACTIVE' and exists(select 1 from app_private.learning_tasks t
        join app_private.skill_prerequisites p on p.skill_id=t.skill_id
        join app_private.learning_tasks prerequisite on prerequisite.skill_id=p.prerequisite_id and prerequisite.plan_id=t.plan_id
        where t.plan_id=new.id and prerequisite.position>=t.position) then
        raise exception 'Plan order violates prerequisites' using errcode='23514'; end if;
    return new;
end $$;

create function app_private.validate_task() returns trigger
language plpgsql security invoker set search_path='' as $$
declare p app_private.learning_plans;
begin
    select * into p from app_private.learning_plans where id=new.plan_id for update;
    if tg_op='UPDATE' and (p.status<>'DRAFT' and (to_jsonb(new)-array['status','completed_at'])
        is distinct from (to_jsonb(old)-array['status','completed_at'])) then
        raise exception 'Confirmed task content is frozen' using errcode='23514'; end if;
    if tg_op='INSERT' and p.status<>'DRAFT' then raise exception 'Task insertion requires draft plan' using errcode='23514'; end if;
    if new.carried_from_id is not null and not exists(select 1 from app_private.learning_tasks t
        join app_private.learning_plans old_p on old_p.id=t.plan_id
        where t.id=new.carried_from_id and old_p.goal_id=p.goal_id and t.skill_id=new.skill_id
        and t.criteria=new.criteria and t.task_type=new.task_type
        and (new.status<>'COMPLETED' or t.status='COMPLETED')) then
        raise exception 'Carried progress criteria/ownership mismatch' using errcode='23514'; end if;
    return new;
end $$;

create function app_private.guard_source_child() returns trigger
language plpgsql security invoker set search_path='' as $$
declare source uuid; s text;
begin
    source:=case when tg_op='DELETE' then old.source_version_id else new.source_version_id end;
    select status into s from app_private.source_versions where id=source for update;
    if s in ('ACTIVE','RETIRED') then
        raise exception 'Published source content is frozen' using errcode='23514'; end if;
    if tg_op='DELETE' then return old; end if;
    return new;
end $$;

-- Defense in depth for admin lock/revoke operations and automatic audit in the same transaction.
create function app_private.guard_last_admin() returns trigger
language plpgsql security definer set search_path='' as $$
declare target uuid; removing boolean;
begin
    perform pg_advisory_xact_lock(247,2);
    if tg_table_name='profiles' then
        target:=old.id;
        removing:=old.account_status='ACTIVE' and new.account_status='LOCKED';
    else
        target:=old.user_id;
        removing:=old.role_code='admin';
    end if;
    -- Trigger-only function: a non-null user context must still have an active admin grant.
    if (select auth.uid()) is not null and not app_private.has_app_role('admin') then
        raise exception 'Admin action required' using errcode='42501'; end if;
    if removing and exists(select 1 from app_private.user_roles where user_id=target and role_code='admin')
        and not exists(select 1 from app_private.user_roles r join public.profiles p on p.id=r.user_id
            where r.role_code='admin' and r.user_id<>target and p.account_status='ACTIVE') then
        raise exception 'Cannot remove or lock the last active admin' using errcode='23514'; end if;
    if tg_op='DELETE' then return old; end if;
    return new;
end $$;
create function app_private.audit_identity_change() returns trigger
language plpgsql security definer set search_path='' as $$
declare target uuid; payload jsonb;
begin
    if tg_table_name='profiles' then
        target:=new.id;
        if old.account_status=new.account_status then return new; end if;
        payload:=jsonb_build_object('from',old.account_status,'to',new.account_status);
    else
        payload:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
        target:=(payload->>'user_id')::uuid;
        payload:=jsonb_build_object('role_code',payload->>'role_code','operation',tg_op);
    end if;
    insert into app_private.audit_events(actor_user_id,processor,action,entity_type,entity_id,details,outcome)
    values((select auth.uid()),case when (select auth.uid()) is null then 'identity_database' end,
        tg_table_name||'.'||lower(tg_op),tg_table_name,target,payload,'SUCCESS');
    if tg_op='DELETE' then return old; end if;
    return new;
end $$;

create function app_private.apply_question_review() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if not exists(select 1 from app_private.user_roles r join public.profiles p on p.id=r.user_id
        where p.id=new.reviewer_id and p.account_status='ACTIVE' and r.role_code='expert') then
        raise exception 'Review requires active expert grant' using errcode='23514'; end if;
    update app_private.question_versions set review_status=case new.decision
        when 'APPROVE' then 'APPROVED' when 'REJECT' then 'REJECTED' else 'REVISE' end
        where id=new.question_version_id;
    return new;
end $$;

create function app_private.audit_business_change() returns trigger
language plpgsql security definer set search_path='' as $$
declare row_data jsonb; entity uuid; event_details jsonb;
begin
    row_data:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
    entity:=coalesce((row_data->>'id')::uuid,(row_data->>'assessment_id')::uuid,(row_data->>'question_version_id')::uuid);
    event_details:=jsonb_strip_nulls(jsonb_build_object('operation',tg_op,
        'status',row_data->>'status','review_status',row_data->>'review_status','decision',row_data->>'decision'));
    -- Parent row's RLS/ownership has already run. Do not copy private content, JWTs, answer keys or prompts.
    if (select auth.uid()) is not null and not (
        app_private.has_app_role('learner') or app_private.has_app_role('expert') or app_private.has_app_role('admin')) then
        raise exception 'Active application identity required for audit' using errcode='42501'; end if;
    insert into app_private.audit_events(actor_user_id,processor,action,entity_type,entity_id,details,outcome)
    values((select auth.uid()),case when (select auth.uid()) is null then 'database_migration' end,
        tg_table_name||'.'||lower(tg_op),tg_table_name,entity,event_details,'SUCCESS');
    if tg_op='DELETE' then return old; end if;
    return new;
end $$;

create function app_private.validate_ai_transition() returns trigger
language plpgsql security invoker set search_path='' as $$
declare limits jsonb; per_user numeric; global_limit numeric; owner_id uuid; used numeric;
begin
    if tg_op='INSERT' then
        -- Serialize reservations globally, then charge both limits from the same transaction.
        if (select auth.uid()) is not null and not app_private.owns_goal(new.goal_id) then
            raise exception 'AI job ownership required' using errcode='42501'; end if;
        perform pg_advisory_xact_lock(247,3);
        select settings->'budgets' into limits from app_private.operation_configs where status='ACTIVE';
        if limits is null or not limits ?& array['per_user','global'] then
            raise exception 'AI budget policy has not been activated' using errcode='23514'; end if;
        per_user:=(limits->>'per_user')::numeric; global_limit:=(limits->>'global')::numeric;
        if per_user<=0 or global_limit<=0 then raise exception 'Invalid AI budget limits' using errcode='23514'; end if;
        select user_id into owner_id from app_private.learner_goals where id=new.goal_id;
        select coalesce(sum(reserved_budget),0) into used from app_private.ai_runs
            where status in ('QUEUED','RUNNING');
        if used+new.reserved_budget>global_limit then
            raise exception 'Global AI reservation budget exceeded' using errcode='23514'; end if;
        select coalesce(sum(r.reserved_budget),0) into used from app_private.ai_runs r
            join app_private.learner_goals g on g.id=r.goal_id
            where g.user_id=owner_id and r.status in ('QUEUED','RUNNING');
        if used+new.reserved_budget>per_user then
            raise exception 'User AI reservation budget exceeded' using errcode='23514'; end if;
    end if;
    if tg_op='INSERT' and new.status<>'QUEUED' then raise exception 'AI run starts queued' using errcode='23514'; end if;
    if tg_op='UPDATE' then
        if (new.id,new.goal_id,new.kind,new.request_data,new.model_config,new.reserved_budget,new.created_at,new.deadline_at)
            is distinct from (old.id,old.goal_id,old.kind,old.request_data,old.model_config,old.reserved_budget,old.created_at,old.deadline_at)
            or old.status in ('SUCCEEDED','FALLBACK','FAILED') then
            raise exception 'AI provenance/terminal run is frozen' using errcode='23514'; end if;
        if new.status<>old.status and not ((old.status='QUEUED' and new.status in ('RUNNING','FAILED'))
            or (old.status='RUNNING' and new.status in ('SUCCEEDED','FALLBACK','FAILED','QUEUED'))) then
            raise exception 'Illegal AI run transition' using errcode='23514'; end if;
        if old.status='RUNNING' and new.status in ('SUCCEEDED','FALLBACK') and
            (old.lease_until<=now() or old.deadline_at<=now() or old.lease_token is distinct from new.lease_token) then
            raise exception 'Stale AI lease/deadline' using errcode='23514'; end if;
    end if;
    return new;
end $$;

-- Aggregate budget reads must see every reservation, not only the calling learner's RLS slice.
-- Trigger-only definer; its insert/update row is still protected by the ai_runs RLS policy.
alter function app_private.validate_ai_transition() security definer;

do $$ declare t text; begin
    foreach t in array array['audit_events','question_reviews','skill_results','request_receipts','question_exposures','assessment_candidates','embedding_models'] loop
        execute format('create trigger immutable_row before update or delete on app_private.%I for each row execute function app_private.reject_mutation()',t);
    end loop;
    foreach t in array array['frameworks','assessment_configs','operation_configs','source_versions','question_versions','question_parameters'] loop
        execute format('create trigger a_freeze_version before update or delete on app_private.%I for each row execute function app_private.guard_version()',t);
    end loop;
    foreach t in array array['frameworks','assessment_configs','operation_configs'] loop
        execute format('create trigger validate_publication before insert or update on app_private.%I for each row execute function app_private.validate_publication()',t);
    end loop;
end $$;
create trigger validate_question before insert or update on app_private.question_versions for each row execute function app_private.validate_question();
create constraint trigger question_ready after insert or update on app_private.question_versions deferrable initially deferred for each row execute function app_private.check_question_ready();
create constraint trigger question_source_ready after insert or update or delete on app_private.question_sources deferrable initially deferred for each row execute function app_private.check_question_ready();
create trigger framework_skill_guard before insert or update or delete on app_private.framework_skills for each row execute function app_private.guard_framework_skills();
create trigger prerequisite_dag before insert or update on app_private.skill_prerequisites for each row execute function app_private.validate_prerequisite();
create trigger validate_chunk before insert or update on app_private.source_chunks for each row execute function app_private.validate_chunk();
create trigger source_chunks_delete before delete on app_private.source_chunks for each row execute function app_private.guard_source_child();
create trigger source_skills_guard before insert or update or delete on app_private.source_skills for each row execute function app_private.guard_source_child();
create trigger last_admin_status before update of account_status on public.profiles for each row execute function app_private.guard_last_admin();
create trigger last_admin_grant before delete on app_private.user_roles for each row execute function app_private.guard_last_admin();
create trigger identity_status_audit after update of account_status on public.profiles for each row execute function app_private.audit_identity_change();
create trigger identity_role_audit after insert or delete on app_private.user_roles for each row execute function app_private.audit_identity_change();
create trigger review_apply after insert on app_private.question_reviews for each row execute function app_private.apply_question_review();
create trigger validate_source before insert or update on app_private.source_versions for each row execute function app_private.validate_source();
create trigger validate_goal before insert or update on app_private.learner_goals for each row execute function app_private.validate_goal();
create trigger validate_assessment before insert or update on app_private.assessments for each row execute function app_private.validate_assessment();
create trigger validate_candidate before insert on app_private.assessment_candidates for each row execute function app_private.validate_candidate();
create trigger validate_skill_state before insert or update on app_private.assessment_skill_states for each row execute function app_private.validate_skill_state();
create constraint trigger validate_result after insert on app_private.skill_results deferrable initially deferred for each row execute function app_private.validate_result();
create constraint trigger completion_results after insert or update on app_private.assessments deferrable initially deferred for each row execute function app_private.check_completed_results();
create trigger validate_plan before insert or update on app_private.learning_plans for each row execute function app_private.validate_plan();
create trigger validate_task before insert or update on app_private.learning_tasks for each row execute function app_private.validate_task();
create trigger validate_ai before insert or update on app_private.ai_runs for each row execute function app_private.validate_ai_transition();
create trigger validate_exposure before insert on app_private.question_exposures for each row execute function app_private.validate_exposure();
do $$ declare t text; begin
    foreach t in array array['assessment_items','practice_items'] loop
        execute format('create trigger validate_item before insert or update on app_private.%I for each row execute function app_private.validate_item()',t);
        execute format('create trigger record_exposure after insert on app_private.%I for each row execute function app_private.record_exposure()',t);
    end loop;
end $$;
do $$ declare t text; begin
    foreach t in array array['frameworks','question_versions','question_parameters','question_reviews','source_versions',
        'assessment_configs','operation_configs','assessments','skill_results','learning_plans','ai_runs','question_reports'] loop
        execute format('create trigger business_audit after insert or update or delete on app_private.%I for each row execute function app_private.audit_business_change()',t);
    end loop;
end $$;
revoke execute on all functions in schema app_private from public,anon,authenticated,service_role;
commit;
