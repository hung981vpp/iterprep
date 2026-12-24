begin;

-- Draft authoring must not invent a numeric measurement target to save content.
alter table app_private.framework_skills alter column target_theta drop not null;
alter table app_private.frameworks add column review_content jsonb not null default '{}'
    check (jsonb_typeof(review_content)='object' and octet_length(review_content::text)<=200000);
comment on column app_private.frameworks.review_content is
    'Editorial criteria, research provenance and pinned coverage notes; never scoring configuration.';

create function app_private.require_framework_targets() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
    if new.status='PUBLISHED' and exists(
        select 1 from app_private.framework_skills
        where framework_id=new.id and target_theta is null
    ) then
        raise exception 'Publication requires an explicit target for every skill' using errcode='23514';
    end if;
    return new;
end $$;
create trigger framework_targets_required before insert or update on app_private.frameworks
    for each row execute function app_private.require_framework_targets();
revoke all on function app_private.require_framework_targets() from public,anon,authenticated,service_role;

commit;
