-- PROPOSED supplemental READ ONLY preflight; NOT executed on Cloud.
-- Dashboard operator: select exact project yfckoueypahwxajjhqmb / postgres.
begin isolation level repeatable read read only;
set local statement_timeout='10s';
select current_database(),current_user,current_setting('transaction_read_only');
select rolcanlogin,rolsuper,rolcreaterole,rolbypassrls from pg_roles where rolname=current_user;
-- Every new role name must be absent before the corresponding CREATE ROLE. Never auto-create.
with planned(role_name) as (values
 ('tn_ai_config_owner'),
 ('tn_ai_registry_owner'),
 ('tn_ai_policy_operator'),
 ('tn_operations_api'),
 ('tn_ai_policy_operator_api'),
 ('tn_provider_runtime_owner'),
 ('tn_provider_admin_worker'),
 ('tn_provider_admin_worker_api'),
 ('tn_rag_index_owner')
)
select p.role_name,r.oid is not null as already_exists,r.rolcanlogin
 from planned p left join pg_roles r on r.rolname=p.role_name order by role_name;
-- Full pending table set, including three auxiliary tables absent from the old 25-table inventory.
with planned(name) as (values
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
select p.name,c.oid is not null as already_exists,c.relrowsecurity,pg_get_userbyid(c.relowner) as owner
 from planned p left join pg_class c on c.oid=to_regclass(p.name) order by name;
-- Any pre-existing pending function name needs overload/owner/ACL comparison; some replacements are intended.
with planned(name) as (values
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
select n.nspname,p.proname,pg_get_function_identity_arguments(p.oid) as identity_arguments,
 pg_get_userbyid(p.proowner) as owner,p.prosecdef,
 md5(pg_get_functiondef(p.oid)) as definition_fingerprint,p.proacl
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='app_private' and p.proname in (select name from planned)
 order by p.proname,identity_arguments;
-- Nullable/additive targets: stop if pending columns already exist or baseline differs.
select table_name,column_name,data_type,is_nullable
 from information_schema.columns where table_schema='app_private' and
 ((table_name='request_receipts' and column_name='integrity_key_version')
 or (table_name='operation_configs' and column_name like 'ai_%')
 or (table_name='ai_runs' and column_name in
 ('provider_execution_pins','generation_provider_id','embedding_provider_id','provider_budget_id',
 'generation_check_id','embedding_check_id','rag_index_id','embedding_equivalence_id')))
 order by table_name,ordinal_position;
select conrelid::regclass as relation,conname,pg_get_constraintdef(oid) as definition
 from pg_constraint where connamespace='app_private'::regnamespace
 and conrelid in ('app_private.operation_configs'::regclass,'app_private.ai_runs'::regclass,
 'app_private.request_receipts'::regclass,'app_private.source_versions'::regclass)
 order by conrelid::regclass::text,conname;
-- New unique index scans legacy audit metadata, without reading arbitrary details.
select count(*) as duplicate_operator_replay_groups from (
 select processor,details->>'operation_id' from app_private.audit_events
 where action='ai_operator_command'
 group by processor,details->>'operation_id' having count(*)>1
 and details->>'operation_id' is not null
) t;
select status,count(*) as active_queue_counts from app_private.ai_runs group by status order by status;
-- Baseline function required for A4 rename/wrapper; no body or private content returned.
select to_regprocedure('app_private.persist_ai_candidate(uuid)') is not null as legacy_sink_exists,
 to_regprocedure('app_private.persist_ai_candidate_legacy(uuid)') is not null as unexpected_renamed_sink;
rollback;
