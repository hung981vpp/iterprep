begin;
-- Capability roles, not human application roles. Credentials/membership are provisioned separately.
do $$ declare r text; begin
    foreach r in array array['tn_identity','tn_content','tn_assessment','tn_learning','tn_agents','tn_rag','tn_operations'] loop
        if exists(select 1 from pg_roles where rolname=r) then
            raise exception 'Runtime role % already exists; review existing privileges first',r;
        end if;
        execute format('create role %I nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls',r);
        execute format('grant usage on schema app_private,auth,extensions to %I',r);
        execute format('grant usage on type app_private.finite_float,app_private.nonempty_text to %I',r);
    end loop;
end $$;

-- The backend sets request.jwt.claim.sub transaction-locally ONLY after JWT verification.
-- These non-public helpers answer permission questions for that exact identity; no arbitrary user IDs.
create function app_private.has_app_role(required_role text) returns boolean
language sql stable security definer set search_path='' as $$
    select auth.uid() is not null and exists(
        select 1 from public.profiles p join app_private.user_roles r on r.user_id=p.id
        where p.id=(select auth.uid()) and p.account_status='ACTIVE' and r.role_code=required_role
    );
$$;
create function app_private.owns_goal(goal uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select auth.uid() is not null and app_private.has_app_role('learner') and exists(
        select 1 from app_private.learner_goals where id=goal and user_id=(select auth.uid())
    );
$$;
create function app_private.owns_assessment(assessment uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select auth.uid() is not null and exists(select 1 from app_private.assessments
        where id=assessment and app_private.owns_goal(goal_id));
$$;
create function app_private.owns_plan(plan uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select auth.uid() is not null and exists(select 1 from app_private.learning_plans
        where id=plan and app_private.owns_goal(goal_id));
$$;
create function app_private.owns_task(task uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select auth.uid() is not null and exists(select 1 from app_private.learning_tasks
        where id=task and app_private.owns_plan(plan_id));
$$;
create function app_private.can_practice_question(question uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select auth.uid() is not null and app_private.has_app_role('learner') and exists(
        select 1 from app_private.question_versions q where q.id=question
            and q.retired_at is null and q.validation_status in ('VALID','PRACTICE_READY')
            and not exists(select 1 from app_private.assessment_items i
                join app_private.assessments a on a.id=i.assessment_id
                join app_private.learner_goals g on g.id=a.goal_id
                join app_private.question_versions assessed on assessed.id=i.question_version_id
                where g.user_id=(select auth.uid()) and a.status in ('ACTIVE','PAUSED')
                    and i.state='ISSUED' and assessed.family_key=q.family_key)
    );
$$;
create function app_private.question_is_used(question uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select ((select auth.uid()) is null or app_private.has_app_role('expert')) and
        (exists(select 1 from app_private.assessment_candidates where question_version_id=question)
         or exists(select 1 from app_private.practice_items where question_version_id=question));
$$;
create function app_private.parameter_is_used(parameter uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select ((select auth.uid()) is null or app_private.has_app_role('expert')) and
        exists(select 1 from app_private.assessment_candidates where parameter_id=parameter);
$$;
revoke execute on all functions in schema app_private from public,anon,authenticated,service_role;
grant execute on function app_private.has_app_role(text),app_private.owns_goal(uuid),
    app_private.owns_assessment(uuid),app_private.owns_plan(uuid),app_private.owns_task(uuid),
    app_private.can_practice_question(uuid)
to tn_identity,tn_content,tn_assessment,tn_learning,tn_agents,tn_rag,tn_operations;
grant execute on function app_private.question_is_used(uuid),app_private.parameter_is_used(uuid) to tn_content;
grant select on public.profiles,app_private.user_roles to tn_content;
create policy expert_approval_profiles on public.profiles for select to tn_content
    using(app_private.has_app_role('expert'));
create policy expert_approval_grants on app_private.user_roles for select to tn_content
    using(app_private.has_app_role('expert'));

grant select on public.profiles,app_private.user_roles to tn_identity;
grant update(display_name) on public.profiles to tn_identity;
create policy identity_read_self on public.profiles for select to tn_identity
    using (id=(select auth.uid()) and account_status='ACTIVE');
create policy identity_update_name on public.profiles for update to tn_identity
    using (id=(select auth.uid()) and account_status='ACTIVE')
    with check (id=(select auth.uid()) and account_status='ACTIVE');
create policy identity_read_grants on app_private.user_roles for select to tn_identity
    using (user_id=(select auth.uid()) and (app_private.has_app_role('learner')
        or app_private.has_app_role('expert') or app_private.has_app_role('admin')));

-- Reference data is read within trusted backend modules; private schema is never exposed to clients.
do $$ declare t text; begin
    foreach t in array array['technologies','career_roles','skills','skill_prerequisites','frameworks','framework_skills',
        'assessment_configs','embedding_models'] loop
        execute format('grant select on app_private.%I to tn_content,tn_assessment,tn_learning,tn_agents,tn_rag',t);
        execute format('create policy catalog_read on app_private.%I for select to tn_content,tn_assessment,tn_learning,tn_agents,tn_rag using
            (app_private.has_app_role(''learner'') or app_private.has_app_role(''expert''))',t);
    end loop;
    foreach t in array array['technologies','career_roles','skills','skill_prerequisites','frameworks','framework_skills',
        'assessment_configs','question_versions','question_parameters','question_sources','source_versions','source_skills','source_chunks','embedding_models'] loop
        execute format('grant insert,update,delete on app_private.%I to tn_content',t);
        execute format('create policy content_write on app_private.%I for all to tn_content using
            (app_private.has_app_role(''expert'')) with check (app_private.has_app_role(''expert''))',t);
    end loop;
    foreach t in array array['question_versions','question_parameters','question_sources','source_versions','source_skills','source_chunks'] loop
        execute format('grant select on app_private.%I to tn_content',t);
    end loop;
end $$;
grant select,insert on app_private.question_reviews to tn_content;
create policy expert_reviews on app_private.question_reviews for select to tn_content using (app_private.has_app_role('expert'));
create policy expert_review_insert on app_private.question_reviews for insert to tn_content
    with check (reviewer_id=(select auth.uid()) and app_private.has_app_role('expert'));

grant select,insert,update(is_current) on app_private.learner_goals to tn_learning;
create policy learner_goals_read on app_private.learner_goals for select to tn_assessment,tn_learning,tn_agents
    using (user_id=(select auth.uid()) and app_private.has_app_role('learner'));
create policy learner_goals_insert on app_private.learner_goals for insert to tn_learning
    with check(user_id=(select auth.uid()) and app_private.has_app_role('learner'));
create policy learner_goals_update on app_private.learner_goals for update to tn_learning
    using(app_private.owns_goal(id)) with check(user_id=(select auth.uid()) and app_private.has_app_role('learner'));
grant select on app_private.learner_goals to tn_assessment,tn_agents;

grant select on app_private.question_versions,app_private.question_parameters to tn_assessment;
create policy assessment_question_read on app_private.question_versions for select to tn_assessment
    using(app_private.has_app_role('learner'));
create policy assessment_parameter_read on app_private.question_parameters for select to tn_assessment
    using(app_private.has_app_role('learner'));
grant select on app_private.question_versions to tn_learning;
create policy practice_question_read on app_private.question_versions for select to tn_learning
    using(app_private.can_practice_question(id));

grant select,insert on app_private.assessments to tn_assessment;
grant update(status,finished_at,stop_reason) on app_private.assessments to tn_assessment;
create policy assessment_read on app_private.assessments for select to tn_assessment,tn_learning,tn_agents
    using(app_private.owns_goal(goal_id));
create policy assessment_insert on app_private.assessments for insert to tn_assessment
    with check(app_private.owns_goal(goal_id));
create policy assessment_update on app_private.assessments for update to tn_assessment
    using(app_private.owns_goal(goal_id)) with check(app_private.owns_goal(goal_id));
grant select on app_private.assessments to tn_learning,tn_agents;

do $$ declare t text; begin
    foreach t in array array['assessment_candidates','assessment_items','assessment_skill_states','skill_results'] loop
        execute format('grant select,insert on app_private.%I to tn_assessment',t);
        execute format('create policy assessment_rows_select on app_private.%I for select to tn_assessment using(app_private.owns_assessment(assessment_id))',t);
        execute format('create policy assessment_rows_insert on app_private.%I for insert to tn_assessment with check(app_private.owns_assessment(assessment_id))',t);
    end loop;
    foreach t in array array['assessment_items','assessment_skill_states'] loop
        execute format('grant update on app_private.%I to tn_assessment',t);
        execute format('create policy assessment_rows_update on app_private.%I for update to tn_assessment using(app_private.owns_assessment(assessment_id)) with check(app_private.owns_assessment(assessment_id))',t);
    end loop;
end $$;
-- Learning/AI read results after publication, never mutable posterior state or answer keys.
grant select on app_private.skill_results to tn_learning,tn_agents;
create policy completed_result_read on app_private.skill_results for select to tn_learning,tn_agents
    using(app_private.owns_assessment(assessment_id) and exists(select 1 from app_private.assessments a
        where a.id=assessment_id and a.status='COMPLETED'));

do $$ declare t text; begin
    foreach t in array array['learning_plans','practice_items'] loop
        execute format('grant select,insert,update on app_private.%I to tn_learning',t);
        execute format('create policy learning_owner on app_private.%I for all to tn_learning using(app_private.owns_goal(goal_id)) with check(app_private.owns_goal(goal_id))',t);
    end loop;
end $$;
grant select,insert,update on app_private.learning_tasks to tn_learning;
create policy task_owner on app_private.learning_tasks for all to tn_learning
    using(app_private.owns_plan(plan_id)) with check(app_private.owns_plan(plan_id));
grant select on app_private.learning_plans,app_private.learning_tasks,app_private.practice_items to tn_agents;
create policy ai_plan_read on app_private.learning_plans for select to tn_agents using(app_private.owns_goal(goal_id));
create policy ai_task_read on app_private.learning_tasks for select to tn_agents using(app_private.owns_plan(plan_id));
create policy ai_practice_read on app_private.practice_items for select to tn_agents using(app_private.owns_goal(goal_id));

grant select,insert,update on app_private.ai_runs to tn_agents;
create policy ai_run_owner on app_private.ai_runs for all to tn_agents
    using(app_private.owns_goal(goal_id)) with check(app_private.owns_goal(goal_id));
grant select on app_private.ai_runs to tn_content,tn_learning;
create policy ai_run_reference on app_private.ai_runs for select to tn_content,tn_learning
    using(app_private.owns_goal(goal_id) or app_private.has_app_role('expert'));

grant select,insert on app_private.question_exposures to tn_assessment,tn_learning;
create policy exposure_read on app_private.question_exposures for select to tn_assessment,tn_learning
    using(user_id=(select auth.uid()) and app_private.has_app_role('learner'));
create policy exposure_insert on app_private.question_exposures for insert to tn_assessment,tn_learning
    with check(user_id=(select auth.uid()) and app_private.has_app_role('learner'));
-- Needed by exposure validation and assessment completion; ownership remains enforced.
grant select on app_private.assessment_items to tn_learning;
create policy learning_item_context on app_private.assessment_items for select to tn_learning
    using(app_private.owns_assessment(assessment_id));

grant select,insert on app_private.question_reports to tn_learning;
create policy report_owner on app_private.question_reports for select to tn_learning using(user_id=(select auth.uid()));
create policy report_insert on app_private.question_reports for insert to tn_learning
    with check(user_id=(select auth.uid()) and app_private.has_app_role('learner') and status='OPEN');
grant select,update on app_private.question_reports to tn_content;
create policy expert_report on app_private.question_reports for all to tn_content
    using(app_private.has_app_role('expert')) with check(app_private.has_app_role('expert'));

grant select,insert,update on app_private.media_objects to tn_content,tn_rag,tn_identity;
create policy media_owner on app_private.media_objects for all to tn_identity
    using(owner_id=(select auth.uid()) and purpose='AVATAR' and app_private.has_app_role('learner'))
    with check(owner_id=(select auth.uid()) and purpose='AVATAR' and app_private.has_app_role('learner'));
create policy media_expert on app_private.media_objects for all to tn_content,tn_rag
    using(app_private.has_app_role('expert')) with check(owner_id=(select auth.uid()) and app_private.has_app_role('expert'));
grant select on app_private.source_versions,app_private.source_skills,app_private.source_chunks to tn_learning,tn_agents,tn_rag;
create policy source_rag on app_private.source_versions for all to tn_rag
    using(app_private.has_app_role('expert')) with check(app_private.has_app_role('expert'));
grant update(status,processing_meta,activated_at) on app_private.source_versions to tn_rag;
grant insert on app_private.source_chunks to tn_rag;
create policy source_chunk_worker on app_private.source_chunks for all to tn_rag
    using(app_private.has_app_role('expert')) with check(app_private.has_app_role('expert'));
create policy source_skills_worker on app_private.source_skills for select to tn_rag using(app_private.has_app_role('expert'));
create policy source_active_read on app_private.source_versions for select to tn_learning,tn_agents
    using(status='ACTIVE' and app_private.has_app_role('learner'));
create policy source_skill_active_read on app_private.source_skills for select to tn_learning,tn_agents
    using(exists(select 1 from app_private.source_versions s where s.id=source_version_id and s.status='ACTIVE'));
create policy chunk_active_read on app_private.source_chunks for select to tn_learning,tn_agents
    using(exists(select 1 from app_private.source_versions s where s.id=source_version_id and s.status='ACTIVE'));

grant select on public.profiles,app_private.user_roles,app_private.operation_configs,app_private.audit_events to tn_operations;
grant update(account_status) on public.profiles to tn_operations;
grant insert,delete on app_private.user_roles to tn_operations;
grant insert,update on app_private.operation_configs to tn_operations;
create policy admin_profiles_read on public.profiles for select to tn_operations using(app_private.has_app_role('admin'));
create policy admin_profiles_update on public.profiles for update to tn_operations
    using(app_private.has_app_role('admin')) with check(app_private.has_app_role('admin'));
do $$ declare t text; begin
    foreach t in array array['user_roles','operation_configs'] loop
        execute format('create policy operations_admin on app_private.%I for all to tn_operations using(app_private.has_app_role(''admin'')) with check(app_private.has_app_role(''admin''))',t);
    end loop;
end $$;
create policy operations_audit_read on app_private.audit_events for select to tn_operations using(app_private.has_app_role('admin'));
do $$ declare r text; begin
    foreach r in array array['tn_identity','tn_content','tn_assessment','tn_learning','tn_agents','tn_rag','tn_operations'] loop
        execute format('grant insert on app_private.audit_events to %I',r);
        execute format('create policy %I on app_private.audit_events for insert to %I with check
            (actor_user_id=(select auth.uid()) and (app_private.has_app_role(''learner'') or app_private.has_app_role(''expert'') or app_private.has_app_role(''admin'')))',r||'_audit',r);
        execute format('grant select,insert on app_private.request_receipts to %I',r);
        execute format('create policy %I on app_private.request_receipts for all to %I using
            (user_id=(select auth.uid())) with check(user_id=(select auth.uid()))',r||'_receipt',r);
    end loop;
end $$;
-- No role memberships, passwords, LOGIN, DDL, BYPASSRLS, TRUNCATE or result UPDATE/DELETE are granted.
revoke all on schema app_private from public,anon,authenticated,service_role;
revoke all on all tables in schema app_private from public,anon,authenticated,service_role;
commit;
