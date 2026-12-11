begin;
alter table app_private.learning_tasks add column reassessment_evidence jsonb not null default '{}'
    check(jsonb_typeof(reassessment_evidence)='object');

-- No historical backfill. This is a learning-use contract, not a measurement publication gate.
create function app_private.learning_reassessment_pin(plan_uuid uuid, assessment_uuid uuid) returns jsonb
language sql stable security invoker set search_path='' as $$
    select jsonb_build_object('version','learning-reassessment-v1','plan_id',p.id,'task_id',m.id,
        'baseline_id',p.based_on_assessment_id,'assessment_id',a.id,
        'plan_policy_hash',p.policy_snapshot->>'hash','ready_after',r.ready_after,
        'assessment_started_at',a.created_at,'measurement_hash',a.scope_snapshot->>'measurement_hash',
        'required_tasks',r.evidence)
    from app_private.learning_plans p
    join app_private.learning_tasks m on m.plan_id=p.id and m.task_type='REASSESS'
    join app_private.assessments a on a.id=assessment_uuid and a.goal_id=p.goal_id
    join app_private.assessments baseline on baseline.id=p.based_on_assessment_id
    cross join lateral (
        select greatest(p.confirmed_at,max(t.completed_at)) as ready_after,
            coalesce(jsonb_agg(jsonb_build_object('task_id',t.id,'completed_at',t.completed_at)
                order by t.position),'[]') as evidence,
            count(*) filter(where t.status<>'COMPLETED' or t.completed_at is null) as missing,
            count(*) as required_count
        from app_private.learning_tasks t where t.plan_id=p.id and t.task_type in ('STUDY','PRACTICE')
    ) r
    where p.id=plan_uuid and p.status='ACTIVE' and p.confirmed_at is not null
        and a.mode='REASSESS' and a.baseline_id=p.based_on_assessment_id and a.status='COMPLETED'
        and r.missing=0 and r.required_count>0 and a.created_at>r.ready_after
        and (select count(*) from app_private.learning_tasks where plan_id=p.id and task_type='REASSESS')=1
        and app_private.ai_assessment_usable(a.id) and app_private.ai_assessment_usable(baseline.id)
        and a.scope_snapshot->>'scale_key'=baseline.scope_snapshot->>'scale_key'
        and a.scope_snapshot->'target_scale_link'=baseline.scope_snapshot->'target_scale_link'
        and a.scope_snapshot->'skills'=baseline.scope_snapshot->'skills'
        and a.scope_snapshot->'reassessment'->>'baseline_measurement_hash'=baseline.scope_snapshot->>'measurement_hash';
$$;
revoke all on function app_private.learning_reassessment_pin(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.learning_reassessment_pin(uuid,uuid) to tn_learning,tn_agents;

-- Preserve the approved freeze, with exactly one additional guarded evidence field.
create or replace function app_private.validate_task() returns trigger
language plpgsql security invoker set search_path='' as $$
declare p app_private.learning_plans;
begin
    select * into p from app_private.learning_plans where id=new.plan_id for update;
    if tg_op='UPDATE' and (p.status<>'DRAFT' and (to_jsonb(new)-array['status','completed_at','reassessment_evidence'])
        is distinct from (to_jsonb(old)-array['status','completed_at','reassessment_evidence'])) then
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
create function app_private.guard_learning_review_evidence() returns trigger
language plpgsql security invoker set search_path='' as $$
declare p app_private.learning_plans; pin jsonb;
begin
    select * into p from app_private.learning_plans where id=new.plan_id;
    if not p.policy_snapshot ? 'learning' then
        if new.reassessment_evidence<>'{}' then raise exception 'Unmanaged milestone evidence' using errcode='23514'; end if;
        return new;
    end if;
    if p.policy_snapshot ? 'recovery' and new.carried_from_id is not null then
        raise exception 'Recovery cannot carry stale progress' using errcode='23514'; end if;
    if tg_op='INSERT' then
        if new.reassessment_evidence<>'{}' or (new.status='COMPLETED' and
            (new.carried_from_id is null or new.task_type='REASSESS')) then
            raise exception 'New task cannot invent completed evidence' using errcode='23514'; end if;
        return new;
    end if;
    if old.status='COMPLETED' and (new.completed_at is distinct from old.completed_at
        or new.reassessment_evidence is distinct from old.reassessment_evidence) then
        raise exception 'Completed task evidence is immutable' using errcode='23514'; end if;
    if new.reassessment_evidence is distinct from old.reassessment_evidence and not (
        old.status in ('PENDING','IN_PROGRESS') and new.status='COMPLETED' and new.task_type='REASSESS') then
        raise exception 'Invalid milestone evidence transition' using errcode='23514'; end if;
    if new.status='COMPLETED' and old.status<>'COMPLETED' then
        new.completed_at:=clock_timestamp();
        if new.task_type='REASSESS' then
            pin:=app_private.learning_reassessment_pin(new.plan_id,(new.reassessment_evidence->>'assessment_id')::uuid);
            if pin is null or pin is distinct from new.reassessment_evidence or pin->>'task_id'<>new.id::text then
                raise exception 'Reassessment must start after required learning tasks' using errcode='23514'; end if;
        elsif new.reassessment_evidence<>'{}' then
            raise exception 'Evidence belongs only to reassessment milestone' using errcode='23514'; end if;
    elsif new.completed_at is distinct from old.completed_at then
        raise exception 'Completion timestamp needs a completion transition' using errcode='23514'; end if;
    return new;
end $$;
create trigger a1_learning_review_evidence before insert or update on app_private.learning_tasks
    for each row execute function app_private.guard_learning_review_evidence();
revoke all on function app_private.guard_learning_review_evidence() from public,anon,authenticated,service_role;

-- Direct capability updates take the same fences/owner lock before PostgreSQL row locks.
create function app_private.learning_task_write_fence() returns trigger
language plpgsql security invoker set search_path='' as $$
declare actor uuid:=app_private.current_user_id(); k integer;
begin
    if actor is not null then
        foreach k in array array[9,8,5,1] loop perform pg_advisory_xact_lock_shared(247,k); end loop;
        perform pg_advisory_xact_lock(hashtextextended('goal:'||actor::text,0));
        perform pg_advisory_xact_lock(hashtextextended('exposure:'||actor::text,0));
    end if;
    return null;
end $$;
create trigger a0_learning_task_write_fence before update on app_private.learning_tasks
    for each statement execute function app_private.learning_task_write_fence();
revoke all on function app_private.learning_task_write_fence() from public,anon,authenticated,service_role;
commit;
