begin;

-- Content remains RESEARCH/AI with its original import provenance. Only a pinned
-- EXPLORATORY session and explicit PROVISIONAL parameter may use reviewed content.
-- No grants, RLS, approvals, parameters, configs or historical migrations change.
create or replace function app_private.validate_candidate() returns trigger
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
        or p.scale_key<>c.scale_key or (q.origin='AI' and p.kind<>'CALIBRATED'
            and not (c.measurement_mode='EXPLORATORY' and p.kind='PROVISIONAL'))
        or (c.measurement_mode='CALIBRATED' and p.kind<>'CALIBRATED')
        or not exists(select 1 from app_private.learner_goals g join app_private.framework_skills fs on fs.framework_id=g.framework_id
            where g.id=a.goal_id and fs.skill_id=q.skill_id) then
        raise exception 'Question/parameter not eligible for assessment' using errcode='23514'; end if;
    return new;
end $$;

create or replace function app_private.guard_research_assessment() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if exists(select 1 from app_private.question_versions
        where id=new.question_version_id and data_scope<>'OPERATIONAL')
        and not exists(
            select 1 from app_private.assessments a
            join app_private.assessment_configs c on c.id=a.config_id
            join app_private.question_versions q on q.id=new.question_version_id
            join app_private.question_parameters p on p.id=new.parameter_id
                and p.question_version_id=q.id
            where a.id=new.assessment_id and c.measurement_mode='EXPLORATORY'
                and p.kind='PROVISIONAL' and q.data_scope='RESEARCH'
                and q.review_status='APPROVED' and q.validation_status='VALID'
                and q.retired_at is null) then
        raise exception 'Research questions cannot enter formal assessment' using errcode='23514';
    end if;
    return new;
end $$;

commit;
