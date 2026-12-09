begin;
-- Supabase owns auth schema; postgres cannot grant its USAGE to custom capability roles.
-- Runtime context remains server-only, transaction-local and derived from a verified JWT.
create function app_private.current_user_id() returns uuid
language sql stable security invoker set search_path='' as $$
    select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid;
$$;
revoke execute on function app_private.current_user_id() from public,anon,authenticated,service_role;
grant execute on function app_private.current_user_id() to
    tn_identity,tn_content,tn_assessment,tn_learning,tn_agents,tn_rag,tn_operations;

-- Keep the client profiles_read_own_active policy on Supabase auth.uid().
-- Only backend policies/helpers switch to the private context reader.
do $$ declare f record; p record; definition text; command text; begin
    for f in select proc.oid from pg_proc proc join pg_namespace n on n.oid=proc.pronamespace
        where n.nspname='app_private' and proc.prosrc like '%auth.uid()%' loop
        definition:=replace(pg_get_functiondef(f.oid),'auth.uid()','app_private.current_user_id()');
        execute definition;
    end loop;
    for p in select * from pg_policies
        where (schemaname='app_private' or (schemaname='public' and tablename='profiles'))
            and policyname<>'profiles_read_own_active'
            and (qual like '%auth.uid()%' or with_check like '%auth.uid()%') loop
        command:=format('alter policy %I on %I.%I',p.policyname,p.schemaname,p.tablename);
        if p.qual is not null then command:=command||' using ('||replace(p.qual,'auth.uid()','app_private.current_user_id()')||')'; end if;
        if p.with_check is not null then command:=command||' with check ('||replace(p.with_check,'auth.uid()','app_private.current_user_id()')||')'; end if;
        execute command;
    end loop;
end $$;
-- Content already has expert-only SELECT through content_write (ALL).
-- Remove overlapping catalog_read for tn_content while keeping every module's access boundary.
do $$ declare t text; begin
    foreach t in array array['technologies','career_roles','skills','skill_prerequisites','frameworks','framework_skills',
        'assessment_configs','embedding_models'] loop
        execute format('alter policy catalog_read on app_private.%I to tn_assessment,tn_learning,tn_agents,tn_rag',t);
    end loop;
end $$;
commit;