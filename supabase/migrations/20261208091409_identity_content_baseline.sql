-- Identity + reference catalogs only. No assessment thresholds, results or sample questions.
begin;

create schema app_private;
revoke all on schema app_private from public, anon, authenticated, service_role;

alter default privileges in schema app_private
    revoke all on tables from public, anon, authenticated, service_role;
alter default privileges in schema app_private
    revoke all on sequences from public, anon, authenticated, service_role;
alter default privileges in schema app_private
    revoke execute on functions from public, anon, authenticated, service_role;

create table public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    display_name text not null default 'Người học',
    account_status text not null default 'ACTIVE'
        check (account_status in ('ACTIVE', 'LOCKED')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    constraint profiles_display_name_valid
        check (char_length(btrim(display_name)) between 1 and 120)
);

create table app_private.user_roles (
    user_id uuid not null references public.profiles(id) on delete cascade,
    role_code text not null check (role_code in ('learner', 'expert', 'admin')),
    granted_by uuid references public.profiles(id),
    granted_at timestamptz not null default now(),
    primary key (user_id, role_code)
);
create index user_roles_granted_by_idx on app_private.user_roles(granted_by)
    where granted_by is not null;

create table app_private.career_roles (
    id uuid primary key default gen_random_uuid(),
    code text not null unique check (code ~ '^[a-z][a-z0-9_]*$'),
    name text not null check (char_length(btrim(name)) between 1 and 120),
    description text,
    is_active boolean not null default true
);

create table app_private.skills (
    id uuid primary key default gen_random_uuid(),
    code text not null unique check (code ~ '^[a-z][a-z0-9_]*$'),
    name text not null check (char_length(btrim(name)) between 1 and 160),
    description text,
    misconceptions jsonb not null default '[]'::jsonb
        check (jsonb_typeof(misconceptions) = 'array'),
    is_active boolean not null default true
);

alter table public.profiles enable row level security;
alter table app_private.user_roles enable row level security;
alter table app_private.career_roles enable row level security;
alter table app_private.skills enable row level security;

-- Explicitly remove inherited/default grants, including privileges RLS does not cover.
revoke all on public.profiles from public, anon, authenticated, service_role;
revoke all on all tables in schema app_private from public, anon, authenticated, service_role;
revoke all on all sequences in schema app_private from public, anon, authenticated, service_role;

-- Clients may only read their own active profile. Edits go through FastAPI later.
grant select (id, display_name, account_status, created_at, updated_at)
    on public.profiles to authenticated;
create policy profiles_read_own_active on public.profiles
    for select to authenticated
    using ((select auth.uid()) = id and account_status = 'ACTIVE');

-- No client/private-schema policies or backend runtime grants yet: deny by default.
-- Runtime database roles and their policies will be added with the DB adapter.

create function app_private.set_profile_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
    new.updated_at := now();
    return new;
end;
$$;
revoke execute on function app_private.set_profile_updated_at()
    from public, anon, authenticated, service_role;

create trigger profiles_updated_at
    before update on public.profiles
    for each row execute function app_private.set_profile_updated_at();

-- Auth owns account creation. Never copy role/account_status from editable metadata.
-- SECURITY DEFINER is restricted to this Auth trigger; the function is not a public RPC.
create function app_private.bootstrap_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if tg_table_schema <> 'auth' or tg_table_name <> 'users' or tg_op <> 'INSERT' then
        raise exception 'Unexpected identity bootstrap context';
    end if;
    if (select auth.uid()) is not null and (select auth.uid()) <> new.id then
        raise exception 'Identity bootstrap user mismatch';
    end if;

    insert into public.profiles(id, display_name)
    values (
        new.id,
        left(coalesce(
            nullif(btrim(new.raw_user_meta_data ->> 'full_name'), ''),
            nullif(btrim(new.raw_user_meta_data ->> 'name'), ''),
            'Người học'
        ), 120)
    );
    insert into app_private.user_roles(user_id, role_code)
    values (new.id, 'learner');
    return new;
end;
$$;
revoke execute on function app_private.bootstrap_auth_user()
    from public, anon, authenticated, service_role;

create trigger tn247_auth_user_created
    after insert on auth.users
    for each row execute function app_private.bootstrap_auth_user();

-- Existing Google/GitHub users already in Auth also receive an application identity.
insert into public.profiles(id, display_name)
select id, left(coalesce(
    nullif(btrim(raw_user_meta_data ->> 'full_name'), ''),
    nullif(btrim(raw_user_meta_data ->> 'name'), ''),
    'Người học'
), 120)
from auth.users
on conflict (id) do nothing;

insert into app_private.user_roles(user_id, role_code)
select id, 'learner' from public.profiles
on conflict (user_id, role_code) do nothing;

-- Agreed role catalog only. No published frameworks, weights or readiness are implied.
insert into app_private.career_roles(code, name) values
    ('backend_developer', 'Backend Developer'),
    ('frontend_developer', 'Frontend Developer'),
    ('fullstack_developer', 'Fullstack Developer'),
    ('mobile_developer', 'Mobile Developer'),
    ('qa_tester', 'QA / Tester');

comment on table public.profiles is 'Application identity; client reads own ACTIVE profile only.';
comment on table app_private.user_roles is 'Server-controlled grants; never populated from user_metadata.';
comment on table app_private.career_roles is 'Reference catalog; a role alone does not enable assessment.';
comment on table app_private.skills is 'Skill taxonomy; measurement changes require versioned framework snapshots.';

commit;
