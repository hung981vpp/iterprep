begin;

-- Raw exploratory observations are kept outside the IRT candidate/result tables.
create table app_private.exploratory_releases (
 id uuid primary key default gen_random_uuid(),
 framework_id uuid not null references app_private.frameworks(id),
 framework_revision integer not null check(framework_revision>0),
 question_ids uuid[] not null check(cardinality(question_ids) between 6 and 200),
 per_skill integer not null default 2 check(per_skill between 1 and 10),
 session_seconds integer not null default 3600 check(session_seconds between 300 and 86400),
 status text not null default 'DRAFT' check(status in ('DRAFT','ACTIVE','RETIRED')),
 created_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now()
);
create unique index one_active_exploratory_release on app_private.exploratory_releases(framework_id) where status='ACTIVE';
create index exploratory_release_framework on app_private.exploratory_releases(framework_id);
create index exploratory_release_creator on app_private.exploratory_releases(created_by);
alter table app_private.exploratory_releases enable row level security;
revoke all on app_private.exploratory_releases from public,anon,authenticated,service_role;
grant select on app_private.exploratory_releases to tn_learning,tn_assessment,tn_content;
grant insert,update on app_private.exploratory_releases to tn_content;
create policy exploratory_release_read on app_private.exploratory_releases for select to tn_learning,tn_assessment,tn_content
 using(app_private.has_app_role('learner') or app_private.has_app_role('expert'));
create policy exploratory_release_write on app_private.exploratory_releases for all to tn_content
 using(app_private.has_app_role('expert')) with check(app_private.has_app_role('expert'));

create function app_private.guard_exploratory_release() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if tg_op='UPDATE' and old.status<>'DRAFT' and
  ((to_jsonb(new)-'status') is distinct from (to_jsonb(old)-'status') or new.status<>'RETIRED') then
  raise exception 'Released exploratory scope is immutable' using errcode='23514';
 end if;
 if new.status='ACTIVE' and (tg_op='INSERT' or old.status='DRAFT') then
  if new.created_by is distinct from app_private.current_user_id() or not app_private.has_app_role('expert') then
   raise exception 'Explicit expert release required' using errcode='23514'; end if;
  if not exists(select 1 from app_private.frameworks f join app_private.career_roles r on r.id=f.career_role_id
    where f.id=new.framework_id and f.revision=new.framework_revision and f.status='DRAFT'
    and f.level='FRESHER' and f.technology='python' and r.code='backend_developer'
    and (select count(*) from app_private.framework_skills fs where fs.framework_id=f.id)=6) then
   raise exception 'Backend Python Fresher reviewed scope required' using errcode='23514'; end if;
  if cardinality(new.question_ids)<>(select count(distinct x) from unnest(new.question_ids) x) or
    exists(select 1 from unnest(new.question_ids) candidate(question_id)
     left join app_private.question_versions q on q.id=candidate.question_id
     where q.id is null or q.retired_at is not null or q.review_status<>'APPROVED' or q.validation_status<>'VALID'
      or q.data_scope<>'RESEARCH' or q.level<>'FRESHER' or not 'python'=any(q.technologies)
      or not exists(select 1 from app_private.framework_skills fs where fs.framework_id=new.framework_id and fs.skill_id=q.skill_id)) or
    exists(select 1 from app_private.framework_skills fs where fs.framework_id=new.framework_id and
      (select count(distinct q.family_key) from app_private.question_versions q where q.id=any(new.question_ids) and q.skill_id=fs.skill_id)<new.per_skill) then
   raise exception 'Approved independent research questions required for every skill' using errcode='23514'; end if;
 end if;
 return new;
end $$;
create trigger exploratory_release_guard before insert or update on app_private.exploratory_releases
 for each row execute function app_private.guard_exploratory_release();

-- Reuse Assessment's existing evidence-withdrawal lock, without granting runtime UPDATE
-- on expert content. Scope changes serialize with start/answer/restore.
create function app_private.lock_exploratory_scope() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 perform pg_advisory_xact_lock(247,5);
 return new;
end $$;
revoke all on function app_private.lock_exploratory_scope() from public,anon,authenticated,service_role;
create trigger exploratory_scope_lock before insert or update on app_private.exploratory_releases
 for each row execute function app_private.lock_exploratory_scope();
create trigger exploratory_framework_lock before update on app_private.frameworks
 for each row execute function app_private.lock_exploratory_scope();

create function app_private.exploratory_framework_available(identifier uuid) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select 1 from app_private.exploratory_releases e join app_private.frameworks f on f.id=e.framework_id
  where f.id=identifier and f.status='DRAFT' and e.status='ACTIVE' and f.revision=e.framework_revision)
$$;
revoke all on function app_private.exploratory_framework_available(uuid),app_private.guard_exploratory_release() from public,anon,authenticated,service_role;
grant execute on function app_private.exploratory_framework_available(uuid) to tn_learning,tn_assessment,tn_content;

create or replace function app_private.validate_goal() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if tg_op='UPDATE' then
  if (new.id,new.user_id,new.framework_id,new.created_at) is distinct from (old.id,old.user_id,old.framework_id,old.created_at) then
   raise exception 'Goal identity/framework is immutable' using errcode='23514'; end if;
 elsif not exists(select 1 from app_private.frameworks where id=new.framework_id and status='PUBLISHED')
   and not app_private.exploratory_framework_available(new.framework_id) then
  raise exception 'Goal requires published or explicitly released exploratory framework' using errcode='23514';
 end if;
 return new;
end $$;

create table app_private.exploratory_sessions (
 id uuid primary key default gen_random_uuid(),
 goal_id uuid not null references app_private.learner_goals(id),
 release_id uuid not null references app_private.exploratory_releases(id),
 status text not null default 'ACTIVE' check(status in ('ACTIVE','PAUSED','COMPLETED','CANCELLED')),
 scope jsonb not null check(jsonb_typeof(scope)='object' and octet_length(scope::text)<=200000),
 progress jsonb not null check(jsonb_typeof(progress)='object' and octet_length(progress::text)<=200000),
 created_at timestamptz not null default now(),
 expires_at timestamptz not null,
 finished_at timestamptz,
 stop_reason text,
 check(expires_at>created_at),
 check((status in ('ACTIVE','PAUSED') and finished_at is null) or
  (status in ('COMPLETED','CANCELLED') and finished_at is not null and stop_reason is not null))
);
create unique index one_open_exploratory_per_goal on app_private.exploratory_sessions(goal_id) where status in ('ACTIVE','PAUSED');
create index exploratory_session_goal on app_private.exploratory_sessions(goal_id);
create index exploratory_session_release on app_private.exploratory_sessions(release_id);
alter table app_private.exploratory_sessions enable row level security;
revoke all on app_private.exploratory_sessions from public,anon,authenticated,service_role;
grant select,insert on app_private.exploratory_sessions to tn_assessment;
grant update(status,progress,finished_at,stop_reason) on app_private.exploratory_sessions to tn_assessment;
create policy exploratory_session_owner on app_private.exploratory_sessions for all to tn_assessment
 using(app_private.owns_goal(goal_id)) with check(app_private.owns_goal(goal_id));

-- Practice needs only the caller's reserved families, never raw answers or pinned keys.
create function app_private.exploratory_exposed_families() returns table(family_key uuid)
language sql stable security definer set search_path='' as $$
 select distinct (pin->>'family_key')::uuid
 from app_private.exploratory_sessions e
 cross join lateral jsonb_array_elements(e.scope->'questions') pin
 where current_setting('role') in ('tn_assessment','tn_learning')
  and app_private.owns_goal(e.goal_id)
$$;
revoke all on function app_private.exploratory_exposed_families() from public,anon,authenticated,service_role;
grant execute on function app_private.exploratory_exposed_families() to tn_assessment,tn_learning;

commit;
