-- Read-only structural checks. Run with the linked CLI's migration/admin role.
select jsonb_build_object(
    'tables', (select jsonb_agg(jsonb_build_object('name',tablename,'rls',rowsecurity) order by tablename)
        from pg_tables where schemaname='app_private'),
    'public_profiles_rls', (select relrowsecurity from pg_class where oid='public.profiles'::regclass),
    'vector_extension', (select extversion from pg_extension where extname='vector'),
    'runtime_roles', (select jsonb_agg(jsonb_build_object('name',rolname,'login',rolcanlogin,'bypassrls',rolbypassrls,'superuser',rolsuper))
        from pg_roles where rolname in ('tn_identity','tn_content','tn_assessment','tn_learning','tn_agents','tn_rag','tn_operations')),
    'public_private_schema_access', has_schema_privilege('anon','app_private','USAGE')
        or has_schema_privilege('authenticated','app_private','USAGE')
        or has_schema_privilege('service_role','app_private','USAGE'),
    'forbidden_result_writers', has_table_privilege('tn_learning','app_private.skill_results','INSERT,UPDATE,DELETE')
        or has_table_privilege('tn_agents','app_private.skill_results','INSERT,UPDATE,DELETE')
        or has_table_privilege('tn_content','app_private.skill_results','INSERT,UPDATE,DELETE')
        or has_table_privilege('tn_assessment','app_private.skill_results','UPDATE,DELETE'),
    'unprotected_private_tables', (select count(*) from pg_tables where schemaname='app_private' and not rowsecurity),
    'unindexed_foreign_keys', (select count(*) from pg_constraint c
        join pg_class t on t.oid=c.conrelid join pg_namespace n on n.oid=t.relnamespace
        where c.contype='f' and n.nspname='app_private' and not exists(
            select 1 from pg_index i where i.indrelid=c.conrelid and i.indpred is null and i.indisvalid
                and array(select a from unnest(i.indkey) with ordinality x(a,pos)
                    where pos<=cardinality(c.conkey) order by pos)=c.conkey)),
    'client_callable_private_functions', (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='app_private' and (has_function_privilege('anon',p.oid,'EXECUTE')
            or has_function_privilege('authenticated',p.oid,'EXECUTE') or has_function_privilege('service_role',p.oid,'EXECUTE'))),
    'published_frameworks', (select count(*) from app_private.frameworks where status='PUBLISHED'),
    'published_measurement_configs', (select count(*) from app_private.assessment_configs where status='PUBLISHED'),
    'source_chunks', (select count(*) from app_private.source_chunks),
    'question_versions', (select count(*) from app_private.question_versions)
) as database_check;
