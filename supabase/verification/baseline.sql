-- Read-only checks after applying the baseline. Run as a project database administrator.
-- One JSON result so SQL Editor displays every check together. No personal data returned.
select jsonb_build_object(
    'tables', (
        select jsonb_agg(jsonb_build_object(
            'schema_name', n.nspname,
            'table_name', c.relname,
            'rls_enabled', c.relrowsecurity
        ) order by n.nspname, c.relname)
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
        where c.relkind = 'r'
            and ((n.nspname = 'public' and c.relname = 'profiles')
                or (n.nspname = 'app_private'
                    and c.relname in ('user_roles', 'career_roles', 'skills')))
    ),
    'auth_users_missing_profile', (
        select count(*) from auth.users u
        left join public.profiles p on p.id = u.id
        where p.id is null
    ),
    'profiles_missing_learner_grant', (
        select count(*) from public.profiles p
        left join app_private.user_roles r on r.user_id = p.id and r.role_code = 'learner'
        where r.user_id is null
    ),
    'permissions', jsonb_build_object(
        'anon_private_access', has_schema_privilege('anon', 'app_private', 'USAGE'),
        'user_private_access', has_schema_privilege('authenticated', 'app_private', 'USAGE'),
        'service_private_access', has_schema_privilege('service_role', 'app_private', 'USAGE'),
        'user_profile_write',
            has_table_privilege('authenticated', 'public.profiles', 'INSERT,UPDATE,DELETE,TRUNCATE'),
        'user_bootstrap_execute',
            has_function_privilege('authenticated', 'app_private.bootstrap_auth_user()', 'EXECUTE')
    ),
    'career_roles', (
        select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'is_active', is_active)
            order by code) from app_private.career_roles
    )
) as baseline;
