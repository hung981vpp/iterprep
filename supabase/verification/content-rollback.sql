-- Transaction-only hosted smoke. Never split this file or replace ROLLBACK with COMMIT.
begin;
grant tn_content,tn_learning to postgres with set true;
do $$ declare author_id uuid:=gen_random_uuid(); learner_id uuid:=gen_random_uuid(); begin
    perform set_config('tn247.content_author',author_id::text,true);
    perform set_config('tn247.content_learner',learner_id::text,true);
    perform set_config('tn247.content_skill',gen_random_uuid()::text,true);
    perform set_config('tn247.content_framework',gen_random_uuid()::text,true);
    perform set_config('tn247.content_code','rollback_'||replace(author_id::text,'-',''),true);
    insert into auth.users(id) values(author_id),(learner_id);
    insert into app_private.user_roles(user_id,role_code) values(author_id,'expert');
end $$;
select set_config('request.jwt.claim.sub',current_setting('tn247.content_author'),true) is not null as expert_context;
set local role tn_content;
do $$ declare f uuid:=current_setting('tn247.content_framework')::uuid;
    s uuid:=current_setting('tn247.content_skill')::uuid; v_code text:=current_setting('tn247.content_code'); begin
    if not app_private.has_app_role('expert') then raise exception 'Missing expert permission'; end if;
    insert into app_private.technologies(code,name) values(v_code,'Rollback fixture');
    insert into app_private.skills(id,code,name) values(s,v_code,'Rollback fixture');
    insert into app_private.frameworks(id,career_role_id,level,technology,version,created_by)
        select f,id,'INTERN',v_code,1,app_private.current_user_id() from app_private.career_roles
        where code='backend_developer';
    insert into app_private.framework_skills values(f,s,1,0,true);
    update app_private.frameworks set status='PUBLISHED',approved_by=app_private.current_user_id(),
        approval_note='Transaction-only fixture, never production content' where id=f;
    if not exists(select 1 from app_private.frameworks where id=f and revision=2 and published_at is not null
        and approved_by=app_private.current_user_id()) then raise exception 'Publication failed'; end if;
    begin
        update app_private.framework_skills set weight=2 where framework_id=f;
        raise exception 'Published skills were editable';
    exception when check_violation then null; end;
    begin
        update app_private.skills set name='Changed meaning' where id=s;
        raise exception 'Historical taxonomy was editable';
    exception when check_violation then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub',current_setting('tn247.content_learner'),true) is not null as learner_context;
set local role tn_learning;
insert into app_private.learner_goals(user_id,framework_id)
    values(app_private.current_user_id(),current_setting('tn247.content_framework')::uuid);
reset role;
select set_config('request.jwt.claim.sub','',true) is not null as clear_context;
update public.profiles set account_status='LOCKED' where id=current_setting('tn247.content_author')::uuid;
select set_config('request.jwt.claim.sub',current_setting('tn247.content_author'),true) is not null as locked_context;
set local role tn_content;
do $$ begin
    if app_private.has_app_role('expert') or exists(select 1 from app_private.frameworks) then
        raise exception 'Locked expert retained content access'; end if;
end $$;
reset role;
select 'content_authoring_publication_freeze_and_locked_rls_passed' as content_smoke;
rollback;
