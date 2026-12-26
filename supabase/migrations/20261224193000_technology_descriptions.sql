begin;

alter table app_private.technologies add column description text
    check (description is null or char_length(description)<=4000);

-- Match skills: descriptions cannot change the meaning of published historical taxonomy.
-- CREATE OR REPLACE retains this existing trigger function's owner and ACL.
create or replace function app_private.guard_published_taxonomy() returns trigger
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
        changed:=(new.code,new.name,new.description) is distinct from (old.code,old.name,old.description);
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

commit;
