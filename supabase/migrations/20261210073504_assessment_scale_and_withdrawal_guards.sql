begin;
-- No backfill: historical/DRAFT targets have no implied measurement scale.
-- Existing frozen config settings version the explicit attestation of target-scale compatibility.
create function app_private.validate_framework_scale_links() returns trigger
language plpgsql security invoker set search_path='' as $$
declare links jsonb; link jsonb; framework_row record; seen uuid[]:=array[]::uuid[]; fid uuid;
begin
    if new.status<>'PUBLISHED' or not (new.settings ? 'assessment_service'
        or new.settings ? 'framework_scale_links') then return new; end if;
    links:=new.settings->'framework_scale_links';
    if jsonb_typeof(links) is distinct from 'array' or jsonb_array_length(links)=0 then
        raise exception 'Explicit framework-scale links required' using errcode='23514'; end if;
    for link in select value from jsonb_array_elements(links) order by value->>'framework_id' loop
        if jsonb_typeof(link) is distinct from 'object'
            or not link ?& array['framework_id','framework_version','link_version','scale_key','evidence_ref']
            or jsonb_typeof(link->'framework_id') is distinct from 'string'
            or jsonb_typeof(link->'framework_version') is distinct from 'number'
            or (link->>'framework_version') !~ '^[1-9][0-9]*$'
            or jsonb_typeof(link->'link_version') is distinct from 'number'
            or (link->>'link_version') !~ '^[1-9][0-9]*$'
            or jsonb_typeof(link->'scale_key') is distinct from 'string'
            or link->>'scale_key' is distinct from new.scale_key
            or jsonb_typeof(link->'evidence_ref') is distinct from 'string'
            or nullif(btrim(link->>'evidence_ref'),'') is null then
            raise exception 'Invalid framework-scale attestation' using errcode='23514'; end if;
        begin fid:=(link->>'framework_id')::uuid;
        exception when invalid_text_representation then
            raise exception 'Invalid framework identity' using errcode='23514'; end;
        if fid=any(seen) then raise exception 'Duplicate framework link' using errcode='23514'; end if;
        seen:=array_append(seen,fid);
        select version,status into framework_row from app_private.frameworks where id=fid for share;
        if not found or framework_row.status<>'PUBLISHED'
            or framework_row.version::text<>link->>'framework_version' then
            raise exception 'Link requires exact published framework version' using errcode='23514'; end if;
    end loop;
    return new;
end $$;
revoke all on function app_private.validate_framework_scale_links() from public,anon,authenticated,service_role;
create trigger validate_framework_scale_links before insert or update on app_private.assessment_configs
    for each row execute function app_private.validate_framework_scale_links();

-- Reject NEW ability conclusions without an exact frozen target-scale attestation.
-- Historical results are untouched; INSUFFICIENT remains possible without a scale claim.
create function app_private.guard_result_target_scale() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if new.status in ('MET','BELOW') and not exists(
        select 1 from app_private.assessments a
        join app_private.learner_goals g on g.id=a.goal_id
        join app_private.frameworks f on f.id=g.framework_id
        join app_private.assessment_configs cfg on cfg.id=a.config_id
        cross join lateral jsonb_array_elements(coalesce(cfg.settings->'framework_scale_links','[]')) link
        where a.id=new.assessment_id and link->>'framework_id'=f.id::text
            and link->>'framework_version'=f.version::text and link->>'scale_key'=cfg.scale_key
            and new.scale_key=cfg.scale_key and a.scope_snapshot->'target_scale_link'=link
    ) then raise exception 'Ability result requires frozen target-scale compatibility'
        using errcode='23514'; end if;
    return new;
end $$;
revoke all on function app_private.guard_result_target_scale() from public,anon,authenticated,service_role;
create trigger result_target_scale_guard before insert on app_private.skill_results
    for each row execute function app_private.guard_result_target_scale();

-- Statement-level BEFORE triggers acquire the fence before row/key locks.
-- Mutating assessment commands hold the shared side (247,5) until commit.
-- All updates/deletes are fenced, including review/validation revocation and activation.
create function app_private.lock_evidence_withdrawal() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    perform pg_advisory_xact_lock(247,5);
    return null;
end $$;
revoke all on function app_private.lock_evidence_withdrawal() from public,anon,authenticated,service_role;
create trigger evidence_withdrawal_fence before update or delete on app_private.question_versions
    for each statement execute function app_private.lock_evidence_withdrawal();
create trigger evidence_withdrawal_fence before update or delete on app_private.question_parameters
    for each statement execute function app_private.lock_evidence_withdrawal();
commit;
