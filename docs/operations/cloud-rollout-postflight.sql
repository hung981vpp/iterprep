-- PROPOSED POST-MIGRATION READ ONLY verification; NOT execution authorization.
-- First repeat staging-readonly-inventory.sql: all 24 versions must be recorded.
begin isolation level repeatable read read only;
set local statement_timeout='10s';
select current_database(),current_user,current_setting('transaction_read_only');
with expected(name) as (values
 ('app_private.ai_admin_jobs'),
 ('app_private.ai_budget_policies'),
 ('app_private.ai_operator_policy_heads'),
 ('app_private.ai_provider_credentials'),
 ('app_private.ai_provider_verifications'),
 ('app_private.ai_provider_versions'),
 ('app_private.ai_runtime_calls'),
 ('app_private.ai_security_policies'),
 ('app_private.embedding_space_equivalences'),
 ('app_private.rag_chunk_embeddings'),
 ('app_private.rag_index_sources'),
 ('app_private.rag_indexes')
)
select e.name,c.oid is not null as exists,c.relrowsecurity,pg_get_userbyid(c.relowner) as owner
 from expected e left join pg_class c on c.oid=to_regclass(e.name) order by e.name;
select n.nspname,c.relname,a.attname,pg_catalog.format_type(a.atttypid,a.atttypmod) as type,
 not a.attnotnull as nullable from pg_attribute a join pg_class c on c.oid=a.attrelid
 join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='app_private' and a.attnum>0 and not a.attisdropped and
 ((c.relname='request_receipts' and a.attname='integrity_key_version')
 or (c.relname='operation_configs' and a.attname like 'ai_%')
 or (c.relname='ai_runs' and a.attname in
 ('provider_execution_pins','generation_provider_id','embedding_provider_id','provider_budget_id',
 'generation_check_id','embedding_check_id','rag_index_id','embedding_equivalence_id')))
 order by c.relname,a.attnum;
with expected(name) as (values
 ('ai_acceptance_evidence'),
 ('ai_acceptance_read'),
 ('ai_activate_operation'),
 ('ai_activation_read'),
 ('ai_activation_scope'),
 ('ai_cancel_provider_test'),
 ('ai_complete_draft_guard'),
 ('ai_config_verifications'),
 ('ai_configuration_audit_ref'),
 ('ai_configuration_command'),
 ('ai_configuration_immutable'),
 ('ai_configuration_impact'),
 ('ai_credential_metadata'),
 ('ai_expire_admin_jobs'),
 ('ai_index_verification_policies'),
 ('ai_lease_guard'),
 ('ai_operation_epochs'),
 ('ai_operator_command'),
 ('ai_operator_read'),
 ('ai_permit_revision_guard'),
 ('ai_provider_job_reason'),
 ('ai_provider_runtime_audit'),
 ('ai_provider_worker'),
 ('ai_queue_provider_test'),
 ('ai_run_provider_pin_guard'),
 ('ai_runtime_call_immutable'),
 ('ai_v2_activation_guard'),
 ('ai_validate_rollback_source'),
 ('ai_validate_test_admission'),
 ('ai_verification'),
 ('ai_verification_read'),
 ('ai_verify_provider'),
 ('ai_window_quota'),
 ('console_command'),
 ('console_read'),
 ('persist_ai_candidate'),
 ('rag_ai'),
 ('rag_ai_context'),
 ('rag_audit'),
 ('rag_authorize_call'),
 ('rag_binding'),
 ('rag_build_context'),
 ('rag_build_invalid'),
 ('rag_catalog'),
 ('rag_catalog_internal'),
 ('rag_config'),
 ('rag_config_core'),
 ('rag_copyable'),
 ('rag_draft'),
 ('rag_equivalent'),
 ('rag_fail_ingestion'),
 ('rag_guards'),
 ('rag_history_config'),
 ('rag_immutable'),
 ('rag_index_usable'),
 ('rag_ingest'),
 ('rag_ingestion'),
 ('rag_lineage'),
 ('rag_lock_run'),
 ('rag_manifest'),
 ('rag_operator'),
 ('rag_original_lineage'),
 ('rag_pin_valid'),
 ('rag_policy'),
 ('rag_provider'),
 ('rag_provider_history'),
 ('rag_quota'),
 ('rag_retrieve'),
 ('rag_run_scope'),
 ('rag_sha'),
 ('rag_space'),
 ('rag_space_ref'),
 ('rag_usage'),
 ('rag_vector_sha'),
 ('rag_worker')
)
select e.name,p.oid is not null as exists,
 pg_get_function_identity_arguments(p.oid) as identity_arguments,
 pg_get_userbyid(p.proowner) as owner,p.prosecdef,p.proconfig,p.proacl
 from expected e left join pg_proc p on p.proname=e.name and p.pronamespace='app_private'::regnamespace
 order by e.name,identity_arguments;
select to_regprocedure('app_private.persist_ai_candidate_legacy(uuid)') is not null as legacy_sink_preserved,
 to_regprocedure('app_private.persist_ai_candidate(uuid)') is not null as sink_wrapper_exists,
 to_regprocedure('app_private.rag_config_core(uuid,boolean)') is not null as config_core_preserved;
select table_schema,table_name,column_name,grantee,privilege_type
 from information_schema.column_privileges
 where table_schema='app_private' and grantee in
 ('tn_operations','tn_content','tn_agents','tn_rag','tn_learning','tn_assessment',
 'tn_provider_admin_worker','tn_ai_policy_operator')
 order by table_name,column_name,grantee,privilege_type;
select schemaname,tablename,policyname,roles,cmd,
 md5(coalesce(qual,'')) as using_fingerprint,
 md5(coalesce(with_check,'')) as check_fingerprint
 from pg_policies where schemaname='app_private'
 order by tablename,policyname;
select n.nspname,c.relname,t.tgname,t.tgenabled from pg_trigger t
 join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
 where not t.tgisinternal and n.nspname in ('app_private','public')
 order by n.nspname,c.relname,t.tgname;
-- No bodies/configs/ciphertexts: migration must not fabricate operational setup.
select state,count(*) as provider_count from app_private.ai_provider_versions group by state;
select count(*) as verification_count from app_private.ai_provider_verifications;
select state,count(*) as index_count from app_private.rag_indexes group by state;
select status,count(*) as operation_count from app_private.operation_configs group by status;
rollback;
