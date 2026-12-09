begin;

create role tn_content_api nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
grant connect on database postgres to tn_content_api;
grant tn_content to tn_content_api with inherit false, set true;
comment on role tn_content_api is 'Content authoring API; password provisioned outside migrations.';

-- Admins may manage this taxonomy and drafts; publication still requires expert approval.
do $$ declare t text; begin
    foreach t in array array['career_roles','technologies','skills','frameworks','framework_skills'] loop
        execute format('alter policy content_write on app_private.%I using
            (app_private.has_app_role(''expert'') or app_private.has_app_role(''admin'')) with check
            (app_private.has_app_role(''expert'') or app_private.has_app_role(''admin''))',t);
    end loop;
end $$;

alter table app_private.frameworks
    add column revision integer not null default 1 check (revision > 0),
    add column approved_by uuid references public.profiles(id),
    add column approval_note text,
    add constraint framework_approval_required check (
        (status='DRAFT' and approved_by is null and approval_note is null)
        or (status<>'DRAFT' and approved_by is not null
            and approval_note is not null and char_length(btrim(approval_note)) between 1 and 2000)
    );
create index frameworks_approved_by_idx on app_private.frameworks(approved_by);

create function app_private.guard_framework_authoring() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if tg_op='UPDATE' then
        if old.status='DRAFT' and new.status not in ('DRAFT','PUBLISHED') then
            raise exception 'Draft must be published before retirement' using errcode='23514'; end if;
        if (new.id,new.career_role_id,new.level,new.technology,new.version,new.created_by,new.created_at)
            is distinct from
            (old.id,old.career_role_id,old.level,old.technology,old.version,old.created_by,old.created_at)
        then raise exception 'Framework identity is immutable; create a new version'
            using errcode='23514'; end if;
        new.revision:=case when old.status='DRAFT' then old.revision+1 else old.revision end;
    else
        if new.status<>'DRAFT' then
            raise exception 'Framework must start as a draft' using errcode='23514'; end if;
        new.revision:=1;
        if app_private.current_user_id() is not null and new.created_by<>app_private.current_user_id()
        then raise exception 'Framework author must match runtime identity' using errcode='42501'; end if;
    end if;
    if new.status='PUBLISHED' and (tg_op='INSERT' or old.status='DRAFT') then
        if not exists(select 1 from public.profiles p join app_private.user_roles r on r.user_id=p.id
            where p.id=new.approved_by and p.account_status='ACTIVE' and r.role_code='expert')
            or (app_private.current_user_id() is not null and
                (new.approved_by<>app_private.current_user_id() or not app_private.has_app_role('expert')))
        then raise exception 'Publication requires current expert approval' using errcode='23514'; end if;
        if not exists(select 1 from app_private.career_roles where id=new.career_role_id and is_active)
            or not exists(select 1 from app_private.technologies where code=new.technology and is_active)
            or exists(select 1 from app_private.framework_skills fs join app_private.skills s on s.id=fs.skill_id
                where fs.framework_id=new.id and not s.is_active)
        then raise exception 'Publication requires active taxonomy' using errcode='23514'; end if;
        new.published_at:=clock_timestamp();
    end if;
    return new;
end $$;
create trigger framework_authoring_guard before insert or update on app_private.frameworks
    for each row execute function app_private.guard_framework_authoring();

-- Historical published projections keep their meaning even after retirement.
create function app_private.guard_published_taxonomy() returns trigger
language plpgsql security invoker set search_path='' as $$
declare referenced boolean; live boolean; changed boolean;
begin
    if tg_table_name='skills' then
        select coalesce(bool_or(f.published_at is not null),false),coalesce(bool_or(f.status='PUBLISHED'),false)
            into referenced,live from app_private.framework_skills fs join app_private.frameworks f on f.id=fs.framework_id
            where fs.skill_id=old.id;
        changed:=(new.id,new.code,new.name,new.description,new.misconceptions)
            is distinct from (old.id,old.code,old.name,old.description,old.misconceptions);
    elsif tg_table_name='technologies' then
        select coalesce(bool_or(published_at is not null),false),coalesce(bool_or(status='PUBLISHED'),false)
            into referenced,live from app_private.frameworks where technology=old.code;
        changed:=(new.code,new.name) is distinct from (old.code,old.name);
    else
        select coalesce(bool_or(published_at is not null),false),coalesce(bool_or(status='PUBLISHED'),false)
            into referenced,live from app_private.frameworks where career_role_id=old.id;
        changed:=(new.id,new.code,new.name,new.description) is distinct from (old.id,old.code,old.name,old.description);
    end if;
    if (referenced and changed) or (live and not new.is_active) then
        raise exception 'Published taxonomy is in use; retire or create a new code' using errcode='23514';
    end if;
    return new;
end $$;
create trigger published_taxonomy_guard before update on app_private.skills
    for each row execute function app_private.guard_published_taxonomy();
create trigger published_taxonomy_guard before update on app_private.technologies
    for each row execute function app_private.guard_published_taxonomy();
create trigger published_taxonomy_guard before update on app_private.career_roles
    for each row execute function app_private.guard_published_taxonomy();
revoke execute on function app_private.guard_framework_authoring(),app_private.guard_published_taxonomy()
    from public,anon,authenticated,service_role;
commit;
