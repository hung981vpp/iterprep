-- PREPARATION ONLY. Target yfckoueypahwxajjhqmb requires explicit owner approval.
-- Use an existing operator inspection connection; never CLI login/provision as a check.
begin isolation level repeatable read read only;
set local statement_timeout = '10s';
select current_database() as database_name, current_user as inspector,
 current_setting('transaction_read_only') as read_only, version() as database_version;
-- First verify metadata tables exist. If any following statement fails, ROLLBACK and stop.
select to_regclass('supabase_migrations.schema_migrations') is not null as migration_registry;
with expected(version) as (values
 ('20261208091409'),
 ('20261208095400'),
 ('20261208095401'),
 ('20261208095416'),
 ('20261208101120'),
 ('20261208102414'),
 ('20261208103839'),
 ('20261208113054'),
 ('20261210032224'),
 ('20261210044136'),
 ('20261210064940'),
 ('20261210073504'),
 ('20261210114932'),
 ('20261210131313'),
 ('20261210140405'),
 ('20261210140450'),
 ('20261210141346'),
 ('20261211013933'),
 ('20261211142752'),
 ('20261215021153'),
 ('20261215041037'),
 ('20261215053458'),
 ('20261215101000'),
 ('20261216040000'),
 ('20261221090000'),
 ('20261224082019'),
 ('20261224130000'),
 ('20261224193000'),
 ('20261226033723'),
 ('20261226160000'),
 ('20261227000000'),
 ('20261228052736'),
 ('20261228054750'),
 ('20261228055724')
), actual as (select version::text from supabase_migrations.schema_migrations)
select coalesce(e.version,a.version) as version,
 case when e.version is null then 'UNEXPECTED_REMOTE'
      when a.version is null then 'MISSING_REMOTE' else 'RECORDED_REMOTE' end as reconciliation
from expected e full join actual a using(version) order by version;
-- Do not select statements: migration history is not an authoritative original-byte hash.
with expected(login,capability) as (values
 ('tn_identity_api','tn_identity'),('tn_learning_api','tn_learning'),
 ('tn_content_api','tn_content'),('tn_assessment_api','tn_assessment'),
 ('tn_agents_api','tn_agents'),('tn_rag_api','tn_rag'),
 ('tn_operations_api','tn_operations'),('tn_ai_maintenance_api','tn_ai_maintenance'),
 ('tn_provider_admin_worker_api','tn_provider_admin_worker'),
 ('tn_ai_policy_operator_api','tn_ai_policy_operator')
)
select e.login,e.capability,r.oid is not null as exists,
 r.rolcanlogin,r.rolsuper,r.rolbypassrls,r.rolcreatedb,r.rolcreaterole,r.rolinherit,r.rolvaliduntil,
 array(select c.rolname from pg_auth_members m join pg_roles c on c.oid=m.roleid
       where m.member=r.oid order by c.rolname) as memberships
from expected e left join pg_roles r on r.rolname=e.login order by e.login;
select member.rolname as login,capability.rolname as capability,
 m.admin_option,m.inherit_option,m.set_option
 from pg_auth_members m join pg_roles member on member.oid=m.member
 join pg_roles capability on capability.oid=m.roleid
 where member.rolname in ('tn_identity_api','tn_learning_api','tn_content_api','tn_assessment_api',
 'tn_agents_api','tn_rag_api','tn_operations_api','tn_ai_maintenance_api',
 'tn_provider_admin_worker_api','tn_ai_policy_operator_api')
 order by member.rolname,capability.rolname;
-- Public role metadata only; never pg_authid/passwords.
select rolname,rolcanlogin,rolvaliduntil,
 case when rolvaliduntil is null then 'NO_EXPIRY_RECORDED'
 when rolvaliduntil>now() then 'NOT_EXPIRED' else 'EXPIRED' end as validity
from pg_roles where rolname='cli_login_postgres';
with expected(name) as (values
 ('public.profiles'),('app_private.user_roles'),('app_private.learner_goals'),
 ('app_private.mobile_login_receipts'),
 ('app_private.frameworks'),('app_private.framework_skills'),('app_private.assessment_configs'),
 ('app_private.question_versions'),('app_private.question_parameters'),
 ('app_private.request_receipts'),('app_private.audit_events'),('app_private.operation_configs'),
 ('app_private.source_versions'),('app_private.source_chunks'),('app_private.embedding_models'),
 ('app_private.ai_runs'),('app_private.source_ingestion_reservations'),
 ('app_private.ai_provider_versions'),('app_private.ai_provider_credentials'),
 ('app_private.ai_security_policies'),('app_private.ai_budget_policies'),
 ('app_private.ai_admin_jobs'),('app_private.ai_runtime_calls'),
 ('app_private.ai_connection_setups'),
 ('app_private.assistant_chat_requests'),
 ('app_private.rag_indexes'),('app_private.rag_chunk_embeddings'),
 ('app_private.ai_provider_verifications')
)
select e.name,c.oid is not null as exists,c.relrowsecurity as rls
from expected e left join pg_class c on c.oid=to_regclass(e.name) order by e.name;
select extname,extversion from pg_extension where extname in ('vector','pgcrypto');
select n.nspname,c.relname,t.tgname,t.tgenabled
 from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
 where not t.tgisinternal and
 ((n.nspname='public' and c.relname='profiles') or
  (n.nspname='app_private' and c.relname in
 ('user_roles','source_versions','question_versions','question_parameters','assessment_configs',
 'skill_results','learning_plans','question_reviews','ai_runs')))
 order by n.nspname,c.relname,t.tgname;
select schemaname,tablename,policyname,permissive,roles,cmd from pg_policies
 where schemaname in ('app_private','public') and tablename in
 ('profiles','user_roles','learner_goals','question_versions','source_versions','ai_runs',
 'assessment_skill_states','ai_provider_credentials','audit_events','request_receipts')
 order by schemaname,tablename,policyname;
select table_schema,table_name,grantee,privilege_type
 from information_schema.table_privileges
 where table_schema in ('public','app_private') and grantee in
 ('tn_identity','tn_learning','tn_content','tn_assessment','tn_agents','tn_rag',
 'tn_operations','tn_ai_maintenance','tn_provider_admin_worker','tn_ai_policy_operator')
 order by grantee,table_schema,table_name,privilege_type;
select routine_schema,routine_name,grantee,privilege_type from information_schema.routine_privileges
 where routine_schema='app_private' and routine_name in
 ('console_read','console_command','rag_history_config','ai_activate_operation','ai_verify_provider',
 'ai_authorize_runtime_call','rag_ai','rag_worker','rag_ingestion','maintain_ai_jobs','maintain_ingestion')
 order by routine_name,grantee;
rollback;
