-- Hosted behavior smoke test. All fixture identity/data changes are rolled back.
-- Run as migration/admin via CLI; never split the transaction or change ROLLBACK to COMMIT.
begin;
-- PostgreSQL 17 creates admin membership with SET disabled on Supabase.
-- Enable SET only for this transaction's smoke test; ROLLBACK restores original memberships.
grant tn_identity,tn_learning to postgres with set true;
do $$
declare test_user uuid:=gen_random_uuid();
begin
    perform set_config('tn247.test_user',test_user::text,true);
    insert into auth.users(id,raw_user_meta_data) values(test_user,'{"name":"Database rollback test","role":"admin"}');
    if not exists(select 1 from public.profiles where id=test_user and account_status='ACTIVE')
        or not exists(select 1 from app_private.user_roles where user_id=test_user and role_code='learner')
        or exists(select 1 from app_private.user_roles where user_id=test_user and role_code='admin') then
        raise exception 'Hosted Auth bootstrap failed'; end if;
end $$;
select set_config('request.jwt.claim.sub',current_setting('tn247.test_user'),true) is not null as context_set;
set local role tn_identity;
do $$ begin
    if (select count(*) from public.profiles)<>1 then raise exception 'Identity RLS isolation failed'; end if;
    update public.profiles set display_name='Rollback test updated' where id=app_private.current_user_id();
    if not found then raise exception 'Identity display-name update failed'; end if;
end $$;
reset role;
set local role tn_learning;
do $$ begin
    if not app_private.has_app_role('learner') or app_private.has_app_role('admin') then
        raise exception 'Role resolution failed'; end if;
    if exists(select 1 from app_private.learner_goals) then raise exception 'Goal ownership isolation failed'; end if;
    begin
        update app_private.skill_results set theta_hat=100;
        raise exception 'Learning unexpectedly allowed result writes';
    exception when insufficient_privilege then null;
    end;
end $$;
reset role;
set local role authenticated;
do $$ begin
    if (select count(*) from public.profiles)<>1 then raise exception 'Client profile RLS failed'; end if;
    begin
        perform 1 from app_private.question_versions;
        raise exception 'Client unexpectedly allowed question access';
    exception when insufficient_privilege then null;
    end;
end $$;
reset role;
-- Metadata-only success marker. No user IDs, answers or credentials are returned.
-- The backend must detect LOCKED while the direct client can no longer see the profile.
select set_config('request.jwt.claim.sub','',true) is not null as admin_context_cleared;
update public.profiles set account_status='LOCKED' where id=current_setting('tn247.test_user')::uuid;
select set_config('request.jwt.claim.sub',current_setting('tn247.test_user'),true) is not null as locked_context_set;
set local role tn_identity;
do $$ begin
    if not exists(select 1 from public.profiles where account_status='LOCKED') then
        raise exception 'Backend cannot detect locked identity'; end if;
end $$;
reset role;
set local role authenticated;
do $$ begin
    if exists(select 1 from public.profiles) then raise exception 'Client can see locked profile'; end if;
end $$;
reset role;
select 'hosted_auth_trigger_identity_update_rls_and_result_permissions_passed' as runtime_smoke;
rollback;
