begin;
create role tn_ai_maintenance nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
create role tn_ai_maintenance_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
grant connect on database postgres to tn_ai_maintenance_api;
grant tn_ai_maintenance to tn_ai_maintenance_api with inherit false,set true;
grant usage on schema app_private,auth to tn_ai_maintenance;
-- No table SELECT/UPDATE granted. Fixed definer transitions return only counts or owner IDs.
create function app_private.maintain_ai_jobs(batch_size integer) returns integer
language plpgsql security definer set search_path='' as $$
declare r record; changed integer:=0; reason text;
begin
    if batch_size is null or batch_size<1 or batch_size>100 then raise exception 'Invalid maintenance batch' using errcode='22023'; end if;
    perform pg_advisory_xact_lock_shared(247,9);
    perform pg_advisory_xact_lock(247,3);
    for r in select a.id,a.deadline_at,a.attempt_count,g.user_id,
        exists(select 1 from public.profiles p join app_private.user_roles ur on ur.user_id=p.id
            where p.id=g.user_id and p.account_status='ACTIVE' and ur.role_code='learner') as owner_active
        from app_private.ai_runs a join app_private.learner_goals g on g.id=a.goal_id
        where a.status in ('QUEUED','RUNNING') and (
            a.deadline_at<=clock_timestamp() or not g.is_current
            or not exists(select 1 from public.profiles p join app_private.user_roles ur on ur.user_id=p.id
                where p.id=g.user_id and p.account_status='ACTIVE' and ur.role_code='learner')
            or (a.model_config ? 'policy' and not exists(select 1 from app_private.operation_configs cfg where cfg.status='ACTIVE'
                and cfg.id::text=a.model_config->>'config_id'
                and cfg.version::text=a.model_config->>'config_version'
                and cfg.settings->'ai_agent'=a.model_config->'policy')))
        order by a.created_at,a.id limit batch_size for update of a skip locked
    loop
        reason:=case when r.deadline_at<=clock_timestamp() then 'job_expired'
            when not r.owner_active then 'owner_unavailable' else 'job_context_or_policy_revoked' end;
        update app_private.ai_runs set status='FAILED',error_code=reason,finished_at=clock_timestamp(),
            usage_data=coalesce(usage_data,'{}')||jsonb_build_object('prior_claim_usage_unknown',r.attempt_count>0,
                'actual_cost_known',false,'maintenance_cleanup',true) where id=r.id;
        insert into app_private.audit_events(processor,action,entity_type,entity_id,details,outcome)
            values('ai-maintenance-v1','ai.cleanup','ai_run',r.id,jsonb_build_object('reason',reason),'SUCCESS');
        changed:=changed+1;
    end loop;
    return changed;
end $$;
create function app_private.ai_worker_owners(batch_size integer) returns table(owner_id uuid)
language plpgsql security definer set search_path='' as $$
begin
    if batch_size is null or batch_size<1 or batch_size>100 then raise exception 'Invalid worker batch' using errcode='22023'; end if;
    return query select g.user_id from app_private.ai_runs a join app_private.learner_goals g on g.id=a.goal_id
        where a.model_config ? 'policy' and a.deadline_at>clock_timestamp() and g.is_current
        and (a.status='QUEUED' or a.status='RUNNING' and a.lease_until<=clock_timestamp())
        and exists(select 1 from public.profiles p join app_private.user_roles ur on ur.user_id=p.id
            where p.id=g.user_id and p.account_status='ACTIVE' and ur.role_code='learner')
        order by a.created_at,a.id limit batch_size for update of a skip locked;
end $$;
revoke all on function app_private.maintain_ai_jobs(integer),app_private.ai_worker_owners(integer)
    from public,anon,authenticated,service_role;
grant execute on function app_private.maintain_ai_jobs(integer),app_private.ai_worker_owners(integer) to tn_ai_maintenance;
create or replace function app_private.audit_business_change() returns trigger
language plpgsql security definer set search_path='' as $$
declare row_data jsonb; entity uuid; event_details jsonb;
begin
    row_data:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
    entity:=coalesce((row_data->>'id')::uuid,(row_data->>'assessment_id')::uuid,(row_data->>'question_version_id')::uuid);
    event_details:=jsonb_strip_nulls(jsonb_build_object('operation',tg_op,
        'status',row_data->>'status','review_status',row_data->>'review_status','decision',row_data->>'decision'));
    -- Parent row's RLS/ownership has already run. Do not copy private content, JWTs, answer keys or prompts.
    -- Built-in role setting is privilege checked by PostgreSQL, unlike a custom GUC.
    -- This capability has no table privileges and can reach only fixed cleanup functions.
    if current_setting('role',true)='tn_ai_maintenance' then
        if tg_op<>'UPDATE' or tg_table_name not in ('ai_runs','source_versions')
            or row_data->>'status'<>'FAILED' then
            raise exception 'Unsupported maintenance audit action' using errcode='42501'; end if;
        insert into app_private.audit_events(processor,action,entity_type,entity_id,details,outcome)
            values('ai-maintenance-v1',tg_table_name||'.'||lower(tg_op),tg_table_name,entity,event_details,'SUCCESS');
        return new;
    end if;
    if (select auth.uid()) is not null and not (
        app_private.has_app_role('learner') or app_private.has_app_role('expert') or app_private.has_app_role('admin')) then
        raise exception 'Active application identity required for audit' using errcode='42501'; end if;
    insert into app_private.audit_events(actor_user_id,processor,action,entity_type,entity_id,details,outcome)
    values((select auth.uid()),case when (select auth.uid()) is null then 'database_migration' end,
        tg_table_name||'.'||lower(tg_op),tg_table_name,entity,event_details,'SUCCESS');
    if tg_op='DELETE' then return old; end if;
    return new;
end $$;

create index ai_pending_scheduler on app_private.ai_runs(created_at,id) where status in ('QUEUED','RUNNING');
commit;
