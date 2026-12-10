begin;
-- Dedicated NOLOGIN capability entrypoint; credentials are provisioned separately, never here.
create role tn_assessment_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
grant connect on database postgres to tn_assessment_api;
grant tn_assessment to tn_assessment_api with inherit false, set true;
comment on role tn_assessment_api is 'Assessment API only; LOGIN/password provisioned outside migrations.';

-- Existing results/states/receipts/exposures already cover this service; no new table/column.
-- Seal common family exposure races across Assessment and Learning issuers, then validate.
create function app_private.lock_item_exposure_owner() returns trigger
language plpgsql security invoker set search_path='' as $$
declare owner_id uuid;
begin
    if tg_table_name='assessment_items' then
        select g.user_id into owner_id from app_private.assessments a
        join app_private.learner_goals g on g.id=a.goal_id where a.id=new.assessment_id;
    else
        select user_id into owner_id from app_private.learner_goals where id=new.goal_id;
    end if;
    perform pg_advisory_xact_lock(hashtextextended('exposure:'||owner_id::text,0));
    return new;
end $$;
revoke all on function app_private.lock_item_exposure_owner() from public,anon,authenticated,service_role;
create trigger a_exposure_owner_lock before insert on app_private.assessment_items
    for each row execute function app_private.lock_item_exposure_owner();
create trigger a_exposure_owner_lock before insert on app_private.practice_items
    for each row execute function app_private.lock_item_exposure_owner();
commit;
