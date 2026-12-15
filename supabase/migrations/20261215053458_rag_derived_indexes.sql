begin;
-- A4: derived indexes preserve source chunks, citations and legacy vectors.
-- Activation/verification remain A6-gated by the existing operation/provider guards.
create role tn_rag_index_owner nologin nosuperuser nocreatedb nocreaterole noinherit nobypassrls;
grant usage on schema app_private,auth,extensions to tn_rag_index_owner;
grant execute on function app_private.has_app_role(text),app_private.owns_goal(uuid) to tn_rag_index_owner;

create function app_private.rag_sha(v jsonb) returns text language sql immutable strict set search_path='' as $$
 select encode(pg_catalog.sha256(convert_to(v::text,'UTF8')),'hex');
$$;
revoke all on function app_private.rag_sha(jsonb) from public,anon,authenticated,service_role;

create function app_private.rag_space(sid text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare m app_private.embedding_models;s jsonb;
begin
 select * into m from app_private.embedding_models where id=sid;s:=m.config->'semantic_space';
 if m.id is null or jsonb_typeof(s) is distinct from 'object' or not(s ?& array['version','upstream_route','model_revision',
  'tokenizer_revision','document_preprocessing','query_preprocessing','task_pairing','dimensions','normalization','representation','distance','evidence_ref'])
  or s->>'version' is distinct from 'semantic-space-v1' or (s->>'dimensions')::integer is distinct from m.dimensions
  or s->>'representation' is distinct from 'VECTOR_FP32_LE_V1' or s->>'distance' is distinct from 'COSINE'
  or s->>'normalization' not in ('NONE','L2') then raise exception 'Unproven semantic space' using errcode='23514';end if;
 return jsonb_build_object('id',m.id,'dimensions',m.dimensions,'contract',s,'sha256',app_private.rag_sha(to_jsonb(m)-'created_at'));
end $$;
alter function app_private.rag_space(text) owner to tn_rag_index_owner;
revoke all on function app_private.rag_space(text) from public,anon,authenticated,service_role;

create function app_private.rag_vector_sha(v extensions.vector) returns text language plpgsql immutable strict set search_path='' as $$
declare a real[]:=v::real[];out_bytes bytea;part bytea;x real;n integer; k integer;
begin
 n:=array_length(a,1);if n is null or n not between 1 and 16000 or extensions.vector_norm(v)=0 then
  raise exception 'Invalid vector' using errcode='23514';end if;
 part:=pg_catalog.int4send(n);out_bytes:=decode('','hex');
 for k in reverse 3..0 loop out_bytes:=out_bytes||substring(part from k+1 for 1);end loop;
 foreach x in array a loop
  if x in ('Infinity'::real,'-Infinity'::real,'NaN'::real) then raise exception 'Nonfinite vector' using errcode='23514';end if;
  part:=pg_catalog.float4send(x);
  for k in reverse 3..0 loop out_bytes:=out_bytes||substring(part from k+1 for 1);end loop;
 end loop;
 return encode(pg_catalog.sha256(out_bytes),'hex');
end $$;
revoke all on function app_private.rag_vector_sha(extensions.vector) from public,anon,authenticated,service_role;

create table app_private.embedding_space_equivalences (
 id uuid primary key,version integer not null default 1 check(version=1),environment text not null,
 source_space_id text not null references app_private.embedding_models(id),target_space_id text not null references app_private.embedding_models(id),
 source_sha256 text not null,target_sha256 text not null,body jsonb not null,sha256 text not null,
 state text not null default 'PROPOSED' check(state in ('PROPOSED','ACCEPTED','REVOKED')),
 operator_ref uuid not null,created_at timestamptz not null default clock_timestamp(),accepted_by uuid references public.profiles(id),accepted_at timestamptz,
 check(source_space_id<>target_space_id),check(sha256=app_private.rag_sha(body)),
 check(body->>'transformation'='IDENTITY'),check((body->>'valid_until')::bigint>(body->>'valid_from')::bigint),
 check(source_sha256 ~ '^[a-f0-9]{64}$' and target_sha256 ~ '^[a-f0-9]{64}$')
);
create index rag_equiv_source on app_private.embedding_space_equivalences(source_space_id);
create index rag_equiv_target on app_private.embedding_space_equivalences(target_space_id);
create index rag_equiv_acceptor on app_private.embedding_space_equivalences(accepted_by);

create table app_private.rag_indexes (
 id uuid primary key,index_key uuid not null,version integer not null,environment text not null,
 embedding_space_id text not null references app_private.embedding_models(id),space_sha256 text not null,dimensions integer not null,
 provider_id uuid not null references app_private.ai_provider_versions(id),check_id uuid not null references app_private.ai_admin_jobs(id),
 manifest jsonb not null,corpus_sha256 text not null,sha256 text not null,build_sha256 text not null,content_sha256 text,
 evidence_class text check(evidence_class in ('LIVE_COMPATIBILITY','SYNTHETIC_CONTRACT')),expected_count integer not null check(expected_count between 1 and 4096),
 state text not null default 'BUILDING' check(state in ('BUILDING','READY','AVAILABLE','FAILED','REVOKED')),
 created_by uuid not null references public.profiles(id),created_at timestamptz not null default clock_timestamp(),
 validation jsonb,accepted_by uuid references public.profiles(id),accepted_at timestamptz,
 unique(index_key,version),check(corpus_sha256=app_private.rag_sha(manifest)),check(dimensions between 1 and 16000)
);
create index rag_index_space on app_private.rag_indexes(embedding_space_id);
create index rag_index_provider on app_private.rag_indexes(provider_id);
create index rag_index_check on app_private.rag_indexes(check_id);
create index rag_index_creator on app_private.rag_indexes(created_by);
create index rag_index_acceptor on app_private.rag_indexes(accepted_by);
create table app_private.rag_index_sources (
 index_id uuid not null references app_private.rag_indexes(id),source_version_id uuid not null references app_private.source_versions(id),
 source_checksum text not null,chunk_manifest_sha256 text not null,expected_count integer not null check(expected_count>0),
 primary key(index_id,source_version_id)
);
create index rag_index_source on app_private.rag_index_sources(source_version_id);
create table app_private.rag_chunk_embeddings (
 index_id uuid not null references app_private.rag_indexes(id),chunk_id uuid not null references app_private.source_chunks(id),
 text_hash text not null,embedding extensions.vector not null,vector_sha256 text not null,
 producer_id uuid not null references app_private.ai_provider_versions(id),producer_check_id uuid not null references app_private.ai_admin_jobs(id),
 produced_at timestamptz not null,security_id uuid not null references app_private.ai_security_policies(id),budget_id uuid not null references app_private.ai_budget_policies(id),
 call_id uuid references app_private.ai_runtime_calls(id),origin_index_id uuid references app_private.rag_indexes(id),
 equivalence_id uuid references app_private.embedding_space_equivalences(id),copy_job_id uuid references app_private.ai_admin_jobs(id),
 primary key(index_id,chunk_id),check(vector_sha256=app_private.rag_vector_sha(embedding)),
 check(extensions.vector_norm(embedding)>0)
);
create index rag_vector_chunk on app_private.rag_chunk_embeddings(chunk_id);
create index rag_vector_producer on app_private.rag_chunk_embeddings(producer_id);
create index rag_vector_check on app_private.rag_chunk_embeddings(producer_check_id);
create index rag_vector_security on app_private.rag_chunk_embeddings(security_id);
create index rag_vector_budget on app_private.rag_chunk_embeddings(budget_id);
create index rag_vector_call on app_private.rag_chunk_embeddings(call_id);
create index rag_vector_origin on app_private.rag_chunk_embeddings(origin_index_id);
create index rag_vector_equiv on app_private.rag_chunk_embeddings(equivalence_id);
create index rag_vector_copy_job on app_private.rag_chunk_embeddings(copy_job_id);

do $$ declare t text;begin
 foreach t in array array['embedding_space_equivalences','rag_indexes','rag_index_sources','rag_chunk_embeddings'] loop
  execute format('alter table app_private.%I enable row level security',t);
  execute format('revoke all on app_private.%I from public,anon,authenticated,service_role',t);
  execute format('grant select,insert,update on app_private.%I to tn_rag_index_owner',t);
  execute format('create policy index_owner on app_private.%I to tn_rag_index_owner using(true) with check(true)',t);
 end loop;
 foreach t in array array['embedding_models','ai_provider_versions','ai_provider_credentials','ai_security_policies','ai_budget_policies',
  'ai_operator_policy_heads','ai_admin_jobs','ai_runtime_calls','source_versions','source_chunks','source_skills','media_objects',
  'operation_configs','ai_runs','learner_goals','frameworks','framework_skills','user_roles','request_receipts'] loop
  execute format('grant select on app_private.%I to tn_rag_index_owner',t);
  execute format('create policy index_owner_read on app_private.%I for select to tn_rag_index_owner using(true)',t);
 end loop;
end $$;
grant select(id,account_status) on public.profiles to tn_rag_index_owner;
create policy index_profile_read on public.profiles for select to tn_rag_index_owner using(true);
grant insert on app_private.audit_events to tn_rag_index_owner;
create policy index_audit on app_private.audit_events for insert to tn_rag_index_owner with check(processor='rag-index-v1');
grant insert on app_private.embedding_models,app_private.source_chunks,app_private.source_versions,app_private.source_skills,app_private.media_objects to tn_rag_index_owner;
create policy index_model_insert on app_private.embedding_models for insert to tn_rag_index_owner with check(true);
create policy index_chunk_insert on app_private.source_chunks for insert to tn_rag_index_owner with check(true);
create policy index_source_insert on app_private.source_versions for insert to tn_rag_index_owner with check(true);
create policy index_skill_insert on app_private.source_skills for insert to tn_rag_index_owner with check(true);
create policy index_media_insert on app_private.media_objects for insert to tn_rag_index_owner with check(true);
grant update(status,processing_meta,media_object_id) on app_private.source_versions to tn_rag_index_owner;
grant update(status) on app_private.media_objects to tn_rag_index_owner;
create policy index_media_update on app_private.media_objects for update to tn_rag_index_owner using(true) with check(true);
create policy index_source_update on app_private.source_versions for update to tn_rag_index_owner using(true) with check(true);
-- Retain legacy Expert source behavior, but managed ingestion is owner-scoped
-- even through direct SQL; definer worker mutations use their separate capability.
create policy managed_source_owner on app_private.source_versions as restrictive for all to tn_rag
 using(not(processing_meta ? 'private_media_id') or created_by=auth.uid())
 with check(not(processing_meta ? 'private_media_id') or created_by=auth.uid());
create policy managed_chunk_owner on app_private.source_chunks as restrictive for all to tn_rag
 using(exists(select 1 from app_private.source_versions s where s.id=source_version_id))
 with check(exists(select 1 from app_private.source_versions s where s.id=source_version_id));
create policy managed_skill_owner on app_private.source_skills as restrictive for all to tn_rag
 using(exists(select 1 from app_private.source_versions s where s.id=source_version_id))
 with check(exists(select 1 from app_private.source_versions s where s.id=source_version_id));
grant insert on app_private.ai_admin_jobs,app_private.ai_runtime_calls,app_private.request_receipts to tn_rag_index_owner;
grant update(status,finished_at,result_code,lease_token,lease_until,attempt_count,provider_calls,usage_known,result_report,usage_data) on app_private.ai_admin_jobs to tn_rag_index_owner;
grant update(status,finished_at,usage_known,usage_data) on app_private.ai_runtime_calls to tn_rag_index_owner;
create policy index_job_insert on app_private.ai_admin_jobs for insert to tn_rag_index_owner with check(kind='REINDEX');
create policy index_job_update on app_private.ai_admin_jobs for update to tn_rag_index_owner using(kind='REINDEX') with check(kind='REINDEX');
create policy index_call_insert on app_private.ai_runtime_calls for insert to tn_rag_index_owner with check(budget_class in ('INGESTION','AI_EXECUTION'));
create policy index_call_update on app_private.ai_runtime_calls for update to tn_rag_index_owner using(budget_class in ('INGESTION','AI_EXECUTION')) with check(true);
create policy index_receipt_insert on app_private.request_receipts for insert to tn_rag_index_owner with check(user_id=auth.uid());

alter table app_private.ai_admin_jobs drop constraint ai_admin_jobs_kind_check,drop constraint ai_admin_calls,
 drop constraint ai_admin_jobs_reserved_units_check,drop constraint ai_admin_result_code,
 add column upload_verified_at timestamptz,add column upload_checksum text,
 add column rag_index_id uuid references app_private.rag_indexes(id),add column build_request jsonb,
 add constraint ai_admin_kind check(kind in ('PROVIDER_TEST','REINDEX')),
 add constraint ai_admin_calls check(provider_calls between 0 and case kind when 'PROVIDER_TEST' then 1 else 4096 end),
 add constraint ai_admin_reserved check(reserved_units>=case kind when 'PROVIDER_TEST' then 1 else 0 end),
 add constraint ai_admin_result_code check(result_code is null or result_code in
  ('cancelled','deadline_expired','policy_revoked','owner_unavailable','provider_unavailable','budget_unavailable','pins_mismatch',
   'attempt_limit','outcome_unknown','execution_not_authorized','probe_succeeded','synthetic_contract_only','provider_failed',
   'key_unavailable','source_config_unavailable','build_ready','source_withdrawn','index_invalid')),
 add constraint ai_admin_build_shape check((kind='REINDEX')=(rag_index_id is not null and build_request is not null));
create index ai_admin_rag_index on app_private.ai_admin_jobs(rag_index_id);
grant update(upload_verified_at,upload_checksum) on app_private.ai_admin_jobs to tn_rag_index_owner;

alter table app_private.ai_runtime_calls drop constraint ai_runtime_calls_budget_class_check,
 drop constraint ai_runtime_calls_check1,drop constraint ai_runtime_calls_admin_job_id_key,
 add column ordinal integer not null default 0 check(ordinal>=0),add column permit_id uuid,
 add column evidence_class text check(evidence_class in ('LIVE_COMPATIBILITY','SYNTHETIC_CONTRACT')),
 add constraint runtime_class check(budget_class in ('PROVIDER_TEST','AI_EXECUTION','INGESTION')),
 add constraint runtime_job_class check((admin_job_id is not null)=(budget_class in ('PROVIDER_TEST','INGESTION'))),
 add constraint runtime_admin_batch unique(admin_job_id,ordinal);
create unique index runtime_ai_batch on app_private.ai_runtime_calls(ai_run_id,ordinal) where ai_run_id is not null;
create index runtime_permit on app_private.ai_runtime_calls(permit_id);
alter table app_private.ai_runs add column rag_index_id uuid references app_private.rag_indexes(id),
 add column embedding_equivalence_id uuid references app_private.embedding_space_equivalences(id),
 add column provider_reservation jsonb;
alter table app_private.operation_configs add column ai_rag_index_id uuid references app_private.rag_indexes(id),
 add column ai_embedding_equivalence_id uuid references app_private.embedding_space_equivalences(id),
 add column ai_generation_check_id uuid references app_private.ai_admin_jobs(id),add column ai_embedding_check_id uuid references app_private.ai_admin_jobs(id);
create index ai_run_index on app_private.ai_runs(rag_index_id);
create index ai_run_equivalence on app_private.ai_runs(embedding_equivalence_id);
create index operation_rag_index on app_private.operation_configs(ai_rag_index_id);
create index operation_equivalence on app_private.operation_configs(ai_embedding_equivalence_id);
create index operation_generation_check on app_private.operation_configs(ai_generation_check_id);
create index operation_embedding_check on app_private.operation_configs(ai_embedding_check_id);

create function app_private.rag_audit(id uuid,action text,detail jsonb) returns void language sql set search_path='' as $$
 insert into app_private.audit_events(actor_user_id,processor,action,entity_type,entity_id,details,outcome)
 values(auth.uid(),'rag-index-v1',action,'rag_index',id,detail,'SUCCEEDED');
$$;
alter function app_private.rag_audit(uuid,text,jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_audit(uuid,text,jsonb) from public,anon,authenticated,service_role;

create function app_private.rag_equivalent(source_id text,target_id text,proof_id uuid,env text) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare a jsonb:=app_private.rag_space(source_id);b jsonb:=app_private.rag_space(target_id);e app_private.embedding_space_equivalences;
begin
 if source_id=target_id then return proof_id is null and a->>'sha256'=b->>'sha256';end if;
 select * into e from app_private.embedding_space_equivalences where id=proof_id;
 return coalesce(e.state='ACCEPTED' and e.environment=env and e.source_space_id=source_id and e.target_space_id=target_id
  and e.source_sha256=a->>'sha256' and e.target_sha256=b->>'sha256' and a->>'dimensions'=b->>'dimensions'
  and (e.body->>'valid_from')::numeric<=extract(epoch from clock_timestamp())
  and (e.body->>'valid_until')::numeric>extract(epoch from clock_timestamp()),false);
end $$;
alter function app_private.rag_equivalent(text,text,uuid,text) owner to tn_rag_index_owner;
revoke all on function app_private.rag_equivalent(text,text,uuid,text) from public,anon,authenticated,service_role;

create function app_private.rag_immutable() returns trigger language plpgsql set search_path='' as $$
declare i app_private.rag_indexes;c app_private.source_chunks;
begin
 if tg_op='DELETE' then raise exception 'Immutable index history' using errcode='23514';end if;
 if tg_table_name='embedding_space_equivalences' then
  if tg_op='UPDATE' and (to_jsonb(new)-array['state','accepted_by','accepted_at'] is distinct from to_jsonb(old)-array['state','accepted_by','accepted_at']
   or not(old.state='PROPOSED' and new.state in ('ACCEPTED','REVOKED') or old.state='ACCEPTED' and new.state='REVOKED')) then
   raise exception 'Immutable equivalence' using errcode='23514';end if;
 elsif tg_table_name='rag_indexes' then
  if tg_op='UPDATE' and (to_jsonb(new)-array['state','validation','accepted_by','accepted_at','sha256','content_sha256','evidence_class'] is distinct from to_jsonb(old)-array['state','validation','accepted_by','accepted_at','sha256','content_sha256','evidence_class']
   or (old.state<>'BUILDING' and (new.sha256,new.content_sha256,new.evidence_class) is distinct from (old.sha256,old.content_sha256,old.evidence_class))
   or not(old.state='BUILDING' and new.state in ('READY','FAILED','REVOKED') or old.state='READY' and new.state in ('AVAILABLE','REVOKED')
    or old.state='AVAILABLE' and new.state='REVOKED')) then raise exception 'Immutable index' using errcode='23514';end if;
 else
  if tg_op='UPDATE' then raise exception 'Immutable vector membership' using errcode='23514';end if;
  select * into i from app_private.rag_indexes where id=new.index_id;
  if i.state<>'BUILDING' then raise exception 'Frozen index' using errcode='23514';end if;
  if tg_table_name='rag_chunk_embeddings' then
   select * into c from app_private.source_chunks where id=new.chunk_id;
   if c.id is null or c.text_hash<>new.text_hash or encode(pg_catalog.sha256(convert_to(c.text_body,'UTF8')),'hex')<>new.text_hash
    or extensions.vector_dims(new.embedding)<>i.dimensions or not exists(select 1 from app_private.rag_index_sources s
     where s.index_id=i.id and s.source_version_id=c.source_version_id) or not exists(select 1 from jsonb_array_elements(i.manifest) x
      where x->>'id'=c.id::text and x->>'text_hash'=c.text_hash and x->>'locator'=c.locator) then
    raise exception 'Vector or corpus mismatch' using errcode='23514';end if;
  end if;
 end if;
 return new;
end $$;
revoke all on function app_private.rag_immutable() from public,anon,authenticated,service_role;
create trigger immutable_rag_index before update or delete on app_private.rag_indexes for each row execute function app_private.rag_immutable();
create trigger immutable_rag_sources before insert or update or delete on app_private.rag_index_sources for each row execute function app_private.rag_immutable();
create trigger immutable_rag_vectors before insert or update or delete on app_private.rag_chunk_embeddings for each row execute function app_private.rag_immutable();
create trigger immutable_rag_equivalence before update or delete on app_private.embedding_space_equivalences for each row execute function app_private.rag_immutable();

grant execute on function app_private.rag_sha(jsonb),app_private.rag_vector_sha(extensions.vector) to tn_rag_index_owner;
grant select on app_private.technologies to tn_rag_index_owner;
create policy index_technology_read on app_private.technologies for select to tn_rag_index_owner using(true);

create function app_private.rag_manifest(sources jsonb,pending boolean default false,actor uuid default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;sid uuid;source_row app_private.source_versions;n integer;
begin
 if jsonb_typeof(sources) is distinct from 'array' or jsonb_array_length(sources) not between 1 and 32 or
  (select count(distinct value) from jsonb_array_elements_text(sources))<>jsonb_array_length(sources) then
  raise exception 'Invalid corpus scope' using errcode='23514';end if;
 for sid in select value::uuid from jsonb_array_elements_text(sources) loop
  select * into source_row from app_private.source_versions where id=sid;
  if source_row.id is null or not(source_row.status='ACTIVE' or pending and source_row.status='PROCESSING' and source_row.created_by=coalesce(actor,auth.uid())) then
   raise exception 'Source withdrawn' using errcode='23514';end if;
 end loop;
 select jsonb_agg(x.item order by x.sid,x.ordinal,x.id) into result from (
  select c.source_version_id as sid,c.ordinal,c.id,jsonb_build_object('id',c.id,'source_version_id',c.source_version_id,
   'ordinal',c.ordinal,'text_hash',c.text_hash,'locator',c.locator,'source_checksum',s.checksum,
   'chunking_sha256',app_private.rag_sha(coalesce(s.processing_meta->'chunking','null'::jsonb)),
   'scope_sha256',app_private.rag_sha(jsonb_build_object('scope',s.processing_meta->'scope','technologies',s.technologies,
    'skills',(select jsonb_agg(skill_id order by skill_id) from app_private.source_skills where source_version_id=s.id)))) as item
  from app_private.source_chunks c join app_private.source_versions s on s.id=c.source_version_id
  where sources ? s.id::text and s.status='ACTIVE' and c.text_hash=encode(pg_catalog.sha256(convert_to(c.text_body,'UTF8')),'hex')
  union all
  select s.id,(x->>'ordinal')::integer,(x->>'id')::uuid,x||jsonb_build_object('source_version_id',s.id,'source_checksum',s.checksum,
   'chunking_sha256',app_private.rag_sha(s.processing_meta->'chunking'),
   'scope_sha256',app_private.rag_sha(jsonb_build_object('scope',s.processing_meta->'scope','technologies',s.technologies,
    'skills',(select jsonb_agg(skill_id order by skill_id) from app_private.source_skills where source_version_id=s.id))))
  from app_private.source_versions s,lateral jsonb_array_elements(s.processing_meta->'pending_chunks') x
  where pending and sources ? s.id::text and s.status='PROCESSING' and s.created_by=coalesce(actor,auth.uid())
 ) x;
 if result is null or jsonb_array_length(result) not between 1 and 4096 or
  exists(select 1 from jsonb_array_elements_text(sources) ss(value) where not exists(select 1 from jsonb_array_elements(result) x where x->>'source_version_id'=ss.value)) then
  raise exception 'Corpus incomplete' using errcode='23514';end if;
 return result;
end $$;
alter function app_private.rag_manifest(jsonb,boolean,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_manifest(jsonb,boolean,uuid) from public,anon,authenticated,service_role;

create function app_private.rag_original_lineage(index_id uuid,chunk_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((select p.state in ('VERIFIED','RETIRED') and cr.state<>'REVOKED' and q.status='SUCCEEDED'
  and q.evidence_class='LIVE_COMPATIBILITY' and q.result_report->>'evidence_class'='LIVE_COMPATIBILITY'
  and q.provider_id=p.id and q.pins->>'provider_hash'=p.config_sha256 and q.probe_schema_sha256 is not null
  and sp.state='AVAILABLE' and bp.state='AVAILABLE'
  and extract(epoch from e.produced_at) between (sp.body->>'valid_from')::numeric and (sp.body->>'valid_until')::numeric
  and extract(epoch from e.produced_at) between (bp.body->>'valid_from')::numeric and (bp.body->>'valid_until')::numeric
  and e.vector_sha256=app_private.rag_vector_sha(e.embedding)
  and rc.status='FINISHED' and rc.provider_id=e.producer_id and rc.security_id=e.security_id and rc.budget_id=e.budget_id
  and rc.budget_class='INGESTION' and e.produced_at between rc.authorized_at and rc.deadline_at
  and rc.environment=p.environment and rc.lease_token is not null
  from app_private.rag_chunk_embeddings e join app_private.ai_provider_versions p on p.id=e.producer_id
  join app_private.ai_provider_credentials cr on cr.id=p.credential_id
  join app_private.ai_admin_jobs q on q.id=e.producer_check_id
  join app_private.ai_runtime_calls rc on rc.id=e.call_id
  join app_private.ai_security_policies sp on sp.id=e.security_id join app_private.ai_budget_policies bp on bp.id=e.budget_id
  where e.index_id=$1 and e.chunk_id=$2),false);
$$;
alter function app_private.rag_original_lineage(uuid,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_original_lineage(uuid,uuid) from public,anon,authenticated,service_role;

create function app_private.rag_lineage(index_id uuid,chunk_id uuid) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare e app_private.rag_chunk_embeddings;o app_private.rag_chunk_embeddings;i app_private.rag_indexes;
 origin app_private.rag_indexes;copy_job app_private.ai_admin_jobs;
begin
 select * into e from app_private.rag_chunk_embeddings where rag_chunk_embeddings.index_id=$1 and rag_chunk_embeddings.chunk_id=$2;
 if e.chunk_id is null or not app_private.rag_original_lineage($1,$2) then return false;end if;
 if e.origin_index_id is null then return e.equivalence_id is null and e.copy_job_id is null;end if;
 select * into o from app_private.rag_chunk_embeddings where rag_chunk_embeddings.index_id=e.origin_index_id and rag_chunk_embeddings.chunk_id=e.chunk_id;
 select * into origin from app_private.rag_indexes where id=e.origin_index_id;
 select * into i from app_private.rag_indexes where id=e.index_id;
 select * into copy_job from app_private.ai_admin_jobs where id=e.copy_job_id;
 -- One verified copy edge only: no unbounded/partial ancestry or discarded proof.
 if o.chunk_id is null or o.origin_index_id is not null or o.equivalence_id is not null or origin.state<>'AVAILABLE'
  or origin.space_sha256 is distinct from app_private.rag_space(origin.embedding_space_id)->>'sha256'
  or not app_private.rag_original_lineage(o.index_id,o.chunk_id)
  or (e.producer_id,e.producer_check_id,e.produced_at,e.security_id,e.budget_id,e.call_id,e.text_hash,e.vector_sha256,e.embedding::text)
   is distinct from (o.producer_id,o.producer_check_id,o.produced_at,o.security_id,o.budget_id,o.call_id,o.text_hash,o.vector_sha256,o.embedding::text)
  or copy_job.id is null or copy_job.status<>'SUCCEEDED' or copy_job.rag_index_id<>e.index_id or copy_job.kind<>'REINDEX'
  or copy_job.build_request->>'reuse_index_id' is distinct from origin.id::text
  or (copy_job.build_request->>'equivalence_id')::uuid is distinct from e.equivalence_id then return false;end if;
 return app_private.rag_equivalent(origin.embedding_space_id,i.embedding_space_id,e.equivalence_id,i.environment);
end $$;
alter function app_private.rag_lineage(uuid,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_lineage(uuid,uuid) from public,anon,authenticated,service_role;

create function app_private.rag_index_usable(iid uuid) returns boolean language plpgsql stable security definer set search_path='' as $$
declare i app_private.rag_indexes;sources jsonb;
begin
 select * into i from app_private.rag_indexes where id=iid;
 if i.id is null or i.state<>'AVAILABLE' or i.space_sha256<>(app_private.rag_space(i.embedding_space_id)->>'sha256') then return false;end if;
 select jsonb_agg(source_version_id::text order by source_version_id) into sources from app_private.rag_index_sources where index_id=i.id;
 if exists(select 1 from app_private.rag_index_sources x join app_private.source_versions s on s.id=x.source_version_id
   where x.index_id=i.id and (s.status<>'ACTIVE' or x.source_checksum<>s.checksum)) then return false;end if;
 return i.manifest=app_private.rag_manifest(sources) and
  (select count(*)=i.expected_count from app_private.rag_chunk_embeddings e where e.index_id=i.id) and
  not exists(select 1 from app_private.rag_chunk_embeddings e where e.index_id=i.id and not app_private.rag_lineage(e.index_id,e.chunk_id)) and
  not exists(select 1 from app_private.rag_chunk_embeddings e where e.index_id=i.id and e.equivalence_id is not null and not
   app_private.rag_equivalent((select embedding_space_id from app_private.rag_indexes where id=e.origin_index_id),i.embedding_space_id,e.equivalence_id,i.environment));
end $$;
alter function app_private.rag_index_usable(uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_index_usable(uuid) from public,anon,authenticated,service_role;

create function app_private.rag_provider(pid uuid,qid uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v app_private.ai_provider_versions;c app_private.ai_provider_credentials;q app_private.ai_admin_jobs;
begin
 select * into v from app_private.ai_provider_versions where id=pid;
 select * into c from app_private.ai_provider_credentials where id=v.credential_id;
 select * into q from app_private.ai_admin_jobs where id=qid;
 if v.id is null or v.state<>'VERIFIED' or c.state is distinct from 'USABLE' or q.status is distinct from 'SUCCEEDED'
  or q.kind<>'PROVIDER_TEST' or q.provider_id<>v.id or q.pins->>'provider_hash' is distinct from v.config_sha256
  or q.credential_id<>v.credential_id or q.probe_schema_sha256 is null or q.result_report->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY'
  or v.purpose='EMBEDDING' and q.probe_kind not in ('AUTO_V1','EMBEDDING_SINGLE','EMBEDDING_BATCH') then
  raise exception 'Provider not verified for execution' using errcode='23514';end if;
 if not exists(select 1 from app_private.ai_security_policies sp where sp.id=v.security_id and sp.state='AVAILABLE') then
  raise exception 'Execution security withdrawn' using errcode='23514';end if;
 if v.purpose='EMBEDDING' then perform app_private.rag_space(v.embedding_space_id);end if;
 return to_jsonb(v);
end $$;
alter function app_private.rag_provider(uuid,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_provider(uuid,uuid) from public,anon,authenticated,service_role;

create function app_private.rag_provider_history(pid uuid,qid uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v app_private.ai_provider_versions;c app_private.ai_provider_credentials;q app_private.ai_admin_jobs;
begin
 select * into v from app_private.ai_provider_versions where id=pid;
 select * into c from app_private.ai_provider_credentials where id=v.credential_id;
 select * into q from app_private.ai_admin_jobs where id=qid;
 if v.id is null or v.state not in ('VERIFIED','RETIRED') or c.state='REVOKED' or q.status is distinct from 'SUCCEEDED'
  or q.kind<>'PROVIDER_TEST' or q.provider_id<>v.id or q.pins->>'provider_hash' is distinct from v.config_sha256
  or q.credential_id<>v.credential_id or q.probe_schema_sha256 is null or q.result_report->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY'
  or v.purpose='EMBEDDING' and q.probe_kind not in ('AUTO_V1','EMBEDDING_SINGLE','EMBEDDING_BATCH') then
  raise exception 'Provider not verified for execution' using errcode='23514';end if;
 if not exists(select 1 from app_private.ai_security_policies sp where sp.id=v.security_id and sp.state='AVAILABLE'
   and extract(epoch from q.finished_at) between (sp.body->>'valid_from')::numeric and (sp.body->>'valid_until')::numeric) then
  raise exception 'Historical provider integrity withdrawn' using errcode='23514';end if;
 if v.purpose='EMBEDDING' then perform app_private.rag_space(v.embedding_space_id);end if;
 return to_jsonb(v);
end $$;
alter function app_private.rag_provider_history(uuid,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_provider_history(uuid,uuid) from public,anon,authenticated,service_role;

create function app_private.rag_guards(pid uuid,actor uuid,bid uuid,gbid uuid,gsid uuid,permit_id uuid,
 start_at timestamptz,end_at timestamptz,units bigint,cls text) returns jsonb language plpgsql security definer set search_path='' as $$
declare v app_private.ai_provider_versions;h app_private.ai_operator_policy_heads;s app_private.ai_security_policies;
 b app_private.ai_budget_policies;permit jsonb;original_permit jsonb;security_rows jsonb:='[]';budget_rows jsonb:='[]';now_at timestamptz:=clock_timestamp();
begin
 select * into v from app_private.ai_provider_versions where id=pid;
 select * into h from app_private.ai_operator_policy_heads where environment=v.environment;
 if end_at<=now_at or start_at>end_at or h.security_id is null or cls not in ('INGESTION','AI_EXECUTION') then
  raise exception 'Execution policy unavailable' using errcode='23514';end if;
 if (select count(distinct id) from app_private.ai_security_policies where id in(v.security_id,gsid,h.security_id))<>
  (select count(distinct x) from unnest(array[v.security_id,gsid,h.security_id]) x) then raise exception 'Missing guard' using errcode='23514';end if;
 for s in select * from app_private.ai_security_policies where id in(v.security_id,gsid,h.security_id) loop
  if s.state<>'AVAILABLE' or s.environment<>v.environment or (s.body->>'valid_from')::numeric>extract(epoch from now_at)
   or (s.body->>'valid_until')::numeric<extract(epoch from end_at) or not(s.body->'allowed_base_urls' ? (v.config->>'base_url'))
   or not(s.body->'allowed_profiles' ? (v.config->>'profile')) then raise exception 'Security guard withdrawn' using errcode='23514';end if;
  security_rows:=security_rows||jsonb_build_array(to_jsonb(s));
 end loop;
 if bid is null or gbid is null or (case cls when 'INGESTION' then h.ingestion_budget_id else h.execution_budget_id end) is null then
  raise exception 'Budget guard unavailable' using errcode='23514';end if;
 for b in select * from app_private.ai_budget_policies where id in(bid,gbid,case cls when 'INGESTION' then h.ingestion_budget_id else h.execution_budget_id end) loop
  if b.state<>'AVAILABLE' or b.environment<>v.environment or b.body->>'schema_version' is distinct from '2' or b.body->>'budget_class' is distinct from cls
   or b.body->>'unit_definition_id' is distinct from (case cls when 'INGESTION' then 'BOUNDED_EMBED_BATCH_V1' else 'BOUNDED_MANAGED_CALL_V1' end)
   or (b.body->>'valid_from')::numeric>extract(epoch from now_at) or (b.body->>'valid_until')::numeric<extract(epoch from end_at)
   or b.body->>'deadline_seconds' is null or end_at>start_at+make_interval(secs=>(b.body->>'deadline_seconds')::integer)
   or units>(b.body->>'max_reservation_units')::bigint then raise exception 'Budget deadline or units unavailable' using errcode='23514';end if;
  select value into permit from jsonb_array_elements(b.body->'permits') where value->>'id'=permit_id::text;
  if permit is null or permit->>'provider_id' is distinct from v.id::text or permit->>'candidate_sha256' is distinct from v.config_sha256
   or permit->>'environment' is distinct from v.environment or permit->>'model' is distinct from v.config->>'model'
   or permit->>'purpose' is distinct from v.purpose or permit->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY'
   or not(permit->'actor_scope'->'actor_ids' ? actor::text) or cls='AI_EXECUTION' and permit->'actor_scope'->>'kind'<>'SUBJECT_ALLOWLIST_V1'
   or (permit->>'valid_from')::numeric>extract(epoch from now_at) or (permit->>'expires_at')::numeric<extract(epoch from end_at)
   or units>(permit->>'max_units')::bigint then raise exception 'Exact scoped permit unavailable' using errcode='23514';end if;
  if original_permit is not null and original_permit<>permit then raise exception 'Permit conflict' using errcode='23514';end if;
  original_permit:=permit;budget_rows:=budget_rows||jsonb_build_array(to_jsonb(b));
 end loop;
 if jsonb_array_length(budget_rows)=0 then raise exception 'Missing budget' using errcode='23514';end if;
 return jsonb_build_object('security',security_rows,'budgets',budget_rows,'heads',to_jsonb(h),'permit',original_permit);
end $$;
alter function app_private.rag_guards(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,bigint,text) owner to tn_rag_index_owner;
revoke all on function app_private.rag_guards(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,bigint,text) from public,anon,authenticated,service_role;

create function app_private.rag_quota(guards jsonb,actor uuid,units bigint,cls text,admission boolean) returns void
language plpgsql security definer set search_path='' as $$
declare b jsonb;window_start timestamptz;used bigint;subject_used bigint;active_n bigint;subject_n bigint;
 extra bigint;env text:=guards->'heads'->>'environment';pid uuid:=(guards->'permit'->>'id')::uuid;calls bigint;
begin
 -- Caller holds shared policy/source fences then the common quota (247,10).
 extra:=case when admission then coalesce((guards->>'admission_total')::bigint,units) else 0 end;
 for b in select value->'body' from jsonb_array_elements(guards->'budgets') loop
  window_start:=clock_timestamp()-make_interval(secs=>(b->>'window_seconds')::integer);
  if cls='INGESTION' then
   select coalesce(sum(reserved_units),0),coalesce(sum(reserved_units) filter(where actor_id=actor),0),
    count(*) filter(where status in ('QUEUED','RUNNING') and deadline_at>clock_timestamp()),
    count(*) filter(where actor_id=actor and status in ('QUEUED','RUNNING') and deadline_at>clock_timestamp())
   into used,subject_used,active_n,subject_n from app_private.ai_admin_jobs where kind='REINDEX' and environment=env and created_at>window_start;
  else
   select coalesce(sum((provider_reservation->>'total_units')::bigint),0),
    coalesce(sum((provider_reservation->>'total_units')::bigint) filter(where app_private.owns_goal(goal_id)),0),
    count(*) filter(where status in ('QUEUED','RUNNING') and deadline_at>clock_timestamp()),
    count(*) filter(where app_private.owns_goal(goal_id) and status in ('QUEUED','RUNNING') and deadline_at>clock_timestamp())
   into used,subject_used,active_n,subject_n from app_private.ai_runs where provider_reservation->>'environment'=env and created_at>window_start;
  end if;
  if extra>(b->>'max_reservation_units')::bigint or used+extra>(b->>'global_units')::bigint or
   subject_used+extra>(b->>'subject_units')::bigint or
   admission and (active_n>=(b->>'global_concurrent')::integer or subject_n>=(b->>'subject_concurrent')::integer) then
   raise exception 'Managed quota exhausted' using errcode='PT429';end if;
 end loop;
 if cls='INGESTION' then select coalesce(sum(reserved_units),0) into calls from app_private.ai_admin_jobs where kind='REINDEX' and permit_id=pid;
 else select coalesce(sum(case when provider_reservation->>'generation_permit_id'=pid::text then (provider_reservation->>'generation_units')::bigint else 0 end
  +case when provider_reservation->>'embedding_permit_id'=pid::text then (provider_reservation->>'embedding_units')::bigint else 0 end),0)
  into calls from app_private.ai_runs where provider_reservation->>'environment'=env;end if;
 if calls+(case when admission then units else 0 end)>least((guards->'permit'->>'max_calls')::bigint,(guards->'permit'->>'max_units')::bigint) then
  raise exception 'Cumulative permit exhausted' using errcode='PT429';end if;
end $$;
alter function app_private.rag_quota(jsonb,uuid,bigint,text,boolean) owner to tn_rag_index_owner;
revoke all on function app_private.rag_quota(jsonb,uuid,bigint,text,boolean) from public,anon,authenticated,service_role;

create function app_private.rag_copyable(origin uuid,target_space text,proof uuid,item jsonb,env text) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare i app_private.rag_indexes;e app_private.rag_chunk_embeddings;
begin
 select * into i from app_private.rag_indexes where id=origin;
 if i.id is null or i.state<>'AVAILABLE' or i.environment<>env or i.space_sha256<>(app_private.rag_space(i.embedding_space_id)->>'sha256')
  or not app_private.rag_equivalent(i.embedding_space_id,target_space,proof,env) or not(i.manifest @> jsonb_build_array(item)) then return false;end if;
 select * into e from app_private.rag_chunk_embeddings where index_id=origin and chunk_id=(item->>'id')::uuid;
 return e.chunk_id is not null and e.origin_index_id is null and e.equivalence_id is null and e.text_hash=item->>'text_hash' and app_private.rag_lineage(origin,e.chunk_id);
end $$;
alter function app_private.rag_copyable(uuid,text,uuid,jsonb,text) owner to tn_rag_index_owner;
revoke all on function app_private.rag_copyable(uuid,text,uuid,jsonb,text) from public,anon,authenticated,service_role;

create function app_private.rag_operator(command text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare op_id uuid:=(p->>'operation_id')::uuid;prior jsonb;a jsonb;b jsonb;e app_private.embedding_space_equivalences;epoch bigint;
begin
 if current_setting('role',true)<>'tn_ai_policy_operator' or op_id is null or p->>'request_hash' is null then
  raise exception 'Operator required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(247,9);perform pg_advisory_xact_lock_shared(247,8);perform pg_advisory_xact_lock(247,10);
 select details into prior from app_private.audit_events where processor='rag-index-v1' and action='rag.operator' and details->>'operation_id'=op_id::text;
 if prior is not null then if prior->>'request_hash'<>p->>'request_hash' then raise exception 'Operator replay conflict' using errcode='23505';end if;
  return prior->'result';end if;
 select policy_epoch into epoch from app_private.ai_operator_policy_heads where environment=p->>'environment';
 if epoch is distinct from (p->>'expected_epoch')::bigint then raise exception 'Policy epoch conflict' using errcode='23505';end if;
 if command='REGISTER_SPACE' then
  insert into app_private.embedding_models(id,provider,model_name,dimensions,config)
   values(p->>'id',p->>'provider',p->>'model',(p->'contract'->>'dimensions')::integer,jsonb_build_object('semantic_space',p->'contract'));
  a:=app_private.rag_space(p->>'id');
 elsif command='ATTEST_EQUIVALENCE' then
  a:=app_private.rag_space(p->'body'->>'source_space_id');b:=app_private.rag_space(p->'body'->>'target_space_id');
  if p->'body'->>'environment' is distinct from p->>'environment' or p->'body'->>'transformation' is distinct from 'IDENTITY'
   or p->'body'->>'source_sha256' is distinct from a->>'sha256' or p->'body'->>'target_sha256' is distinct from b->>'sha256'
   or a->>'dimensions'<>b->>'dimensions' or a->'contract'->>'representation'<>b->'contract'->>'representation'
   or a->'contract'->>'normalization'<>b->'contract'->>'normalization' or a->'contract'->>'distance'<>b->'contract'->>'distance'
   or (p->'body'->>'valid_until')::numeric<=extract(epoch from clock_timestamp()) then raise exception 'Invalid equivalence evidence' using errcode='23514';end if;
  insert into app_private.embedding_space_equivalences(id,environment,source_space_id,target_space_id,source_sha256,target_sha256,body,sha256,operator_ref)
   values((p->'body'->>'id')::uuid,p->>'environment',a->>'id',b->>'id',a->>'sha256',b->>'sha256',p->'body',app_private.rag_sha(p->'body'),op_id)
   returning to_jsonb(embedding_space_equivalences) into a;
 elsif command='REVOKE_EQUIVALENCE' then
  update app_private.embedding_space_equivalences set state='REVOKED' where id=(p->>'id')::uuid and environment=p->>'environment' and state<>'REVOKED'
   returning to_jsonb(embedding_space_equivalences) into a;
  if a is null then raise exception 'Equivalence unavailable' using errcode='23514';end if;
 else raise exception 'Invalid operator action' using errcode='22023';end if;
 update app_private.ai_operator_policy_heads set policy_epoch=policy_epoch+1,catalog_epoch=catalog_epoch+1 where environment in(p->>'environment','_catalog');
 insert into app_private.audit_events(processor,action,entity_type,entity_id,details,outcome)
  values('rag-index-v1','rag.operator','embedding_space',op_id,jsonb_build_object('operation_id',op_id,'request_hash',p->>'request_hash',
   'reason_code',command,'epoch_before',epoch,'epoch_after',epoch+1,'result',a),'SUCCEEDED');
 return a;
end $$;
alter function app_private.rag_operator(text,jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_operator(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_operator(text,jsonb) to tn_ai_policy_operator;
grant select on app_private.audit_events to tn_rag_index_owner;
create policy index_audit_read on app_private.audit_events for select to tn_rag_index_owner using(processor='rag-index-v1');
grant update(policy_epoch,catalog_epoch) on app_private.ai_operator_policy_heads to tn_rag_index_owner;
create policy index_head_update on app_private.ai_operator_policy_heads for update to tn_rag_index_owner using(true) with check(true);

create function app_private.rag_catalog_internal(command text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare manifest jsonb;v jsonb;space jsonb;item jsonb;plan jsonb:='[]';origin uuid:=(p->>'reuse_index_id')::uuid;proof uuid:=(p->>'equivalence_id')::uuid;
 i app_private.rag_indexes;h app_private.ai_operator_policy_heads;sid uuid;n integer;missing integer:=0;batch integer;guard jsonb;now_at timestamptz;
 job_id uuid;index_id uuid;result jsonb;receipt app_private.request_receipts;prior jsonb;ver integer;end_at timestamptz;
begin
 if current_setting('role',true) not in ('tn_operations','tn_rag') or not(app_private.has_app_role('admin') or app_private.has_app_role('expert')) then
  raise exception 'Forbidden' using errcode='42501';end if;
 if command in ('LIST','GET','SOURCES','JOB') then
  if command='LIST' then
   n:=(p->>'limit')::integer;if n is null or n not between 1 and 100 then raise exception 'Bounded page required' using errcode='22023';end if;
   select coalesce(jsonb_agg(x),'[]') into result from (select id,index_key,version,environment,embedding_space_id,space_sha256,dimensions,
    corpus_sha256,sha256,expected_count,state,created_at,validation,(select count(*) from app_private.rag_chunk_embeddings where index_id=i2.id) as stored_count
    from app_private.rag_indexes i2 where environment=p->>'environment' and (p->>'after' is null or id>(p->>'after')::uuid)
    order by id limit n) x;return result;
  elsif command='JOB' then
   select jsonb_build_object('id',id,'index_id',rag_index_id,'status',status,'result_code',result_code,'provider_calls',provider_calls,
    'usage_known',usage_known,'deadline_at',deadline_at) into result from app_private.ai_admin_jobs where id=(p->>'id')::uuid and kind='REINDEX'
     and environment=p->>'environment' and (actor_id=auth.uid() or app_private.has_app_role('admin'));return result;
  elsif command='SOURCES' then
   select coalesce(jsonb_agg(to_jsonb(s)),'[]') into result from app_private.rag_index_sources s
    join app_private.rag_indexes i2 on i2.id=s.index_id where s.index_id=(p->>'id')::uuid and i2.environment=p->>'environment';return result;
  else
   select to_jsonb(i2)-'manifest' ||jsonb_build_object('usable',app_private.rag_index_usable(i2.id)) into result
    from app_private.rag_indexes i2 where id=(p->>'id')::uuid and environment=p->>'environment';return result;
  end if;
 end if;
 perform pg_advisory_xact_lock(247,9);perform pg_advisory_xact_lock_shared(247,8);perform pg_advisory_xact_lock(247,10);
 if command in ('ACCEPT_EQUIVALENCE','VALIDATE','REVOKE') then
  if not app_private.has_app_role('admin') then raise exception 'Admin required' using errcode='42501';end if;
  if command='ACCEPT_EQUIVALENCE' then
   update app_private.embedding_space_equivalences set state='ACCEPTED',accepted_by=auth.uid(),accepted_at=clock_timestamp()
    where id=(p->>'id')::uuid and state='PROPOSED' and environment=p->>'environment' and sha256=p->>'expected_sha256'
    and (body->>'valid_until')::numeric>extract(epoch from clock_timestamp()) returning to_jsonb(embedding_space_equivalences) into result;
   if result is null then raise exception 'Equivalence changed' using errcode='23514';end if;
  else
   select * into i from app_private.rag_indexes where id=(p->>'id')::uuid and environment=p->>'environment' for update;
   if i.id is null or i.sha256 is distinct from p->>'expected_sha256' then raise exception 'Index changed' using errcode='23514';end if;
   if command='REVOKE' then update app_private.rag_indexes set state='REVOKED' where id=i.id;
   else
    if i.state<>'READY' or p->>'quality_evidence_ref' is null or p->>'retrieval_policy_sha256' !~ '^[a-f0-9]{64}$' then
     raise exception 'Explicit retrieval review required' using errcode='23514';end if;
    select jsonb_agg(source_version_id::text order by source_version_id) into prior from app_private.rag_index_sources ris where ris.index_id=i.id;
    if app_private.rag_manifest(prior)<>i.manifest or (select count(*) from app_private.rag_chunk_embeddings rce where rce.index_id=i.id)<>i.expected_count
     or exists(select 1 from app_private.rag_chunk_embeddings e where e.index_id=i.id and not app_private.rag_lineage(e.index_id,e.chunk_id)) then
     raise exception 'Index coverage or provenance invalid' using errcode='23514';end if;
    update app_private.rag_indexes set state='AVAILABLE',accepted_by=auth.uid(),accepted_at=clock_timestamp(),
     validation=jsonb_build_object('quality_evidence_ref',p->>'quality_evidence_ref','retrieval_policy_sha256',p->>'retrieval_policy_sha256') where id=i.id;
    if not app_private.rag_index_usable(i.id) then raise exception 'Index no longer usable' using errcode='23514';end if;
   end if;
   select to_jsonb(x)-'manifest' into result from app_private.rag_indexes x where id=i.id;
  end if;
  perform app_private.rag_audit((p->>'id')::uuid,'rag.'||lower(command),jsonb_build_object('sha256',p->>'expected_sha256','reason_code',command));return result;
 end if;
 if command not in ('PREVIEW','CREATE') then raise exception 'Invalid index action' using errcode='22023';end if;
 -- Replay is checked under current authorization before mutable eligibility.
 if command='CREATE' then
  if p->>'idempotency_key' is null or p->>'request_hash' is null then raise exception 'Receipt required' using errcode='23514';end if;
  select * into receipt from app_private.request_receipts where user_id=auth.uid() and operation='rag.index.create' and idempotency_key=(p->>'idempotency_key')::uuid;
  if receipt.idempotency_key is not null then
   if receipt.request_hash<>p->>'request_hash' then raise exception 'Idempotency conflict' using errcode='23505';end if;return receipt.response_meta;end if;
 end if;
 manifest:=app_private.rag_manifest(p->'source_ids',coalesce((p->>'new_source')::boolean,false));
 v:=app_private.rag_provider((p->>'provider_id')::uuid,(p->>'check_id')::uuid);
 if v->>'purpose'<>'EMBEDDING' or v->>'environment' is distinct from p->>'environment' then raise exception 'Embedding provider required' using errcode='23514';end if;
 space:=app_private.rag_space(v->>'embedding_space_id');
 batch:=least(128,(v->'config'->'limits'->>'max_embedding_batch')::integer);
 if batch is null or batch<1 then raise exception 'Invalid embedding batch' using errcode='23514';end if;
 for item in select value from jsonb_array_elements(manifest) loop
  if p->>'mode'<>'EMBED_ALL' and app_private.rag_copyable(origin,space->>'id',proof,item,p->>'environment') then
   plan:=plan||jsonb_build_array(item||jsonb_build_object('action','COPY_VERIFIED'));
  else missing:=missing+1;plan:=plan||jsonb_build_array(item||jsonb_build_object('action','EMBED_REQUIRED'));end if;
 end loop;
 n:=(missing+batch-1)/batch;
 if p->>'mode' not in ('COPY_ONLY','MIXED','EMBED_ALL') or p->>'mode'='COPY_ONLY' and missing>0 then
  raise exception 'Copy lacks verified lineage' using errcode='23514';end if;
 result:=jsonb_build_object('corpus_sha256',app_private.rag_sha(manifest),'expected_count',jsonb_array_length(manifest),'embed_count',missing,
  'copy_count',jsonb_array_length(manifest)-missing,'planned_calls',n,'batch_size',batch,'plan',plan,'space',space);
 if command='PREVIEW' then return result;end if;
 if p->>'expected_corpus_sha256' is distinct from result->>'corpus_sha256' then raise exception 'Corpus changed' using errcode='23514';end if;
 select * into h from app_private.ai_operator_policy_heads where environment=p->>'environment';
 now_at:=clock_timestamp();if (p->>'deadline_seconds')::integer is null or (p->>'deadline_seconds')::integer not between 1 and 300 then raise exception 'Deadline required' using errcode='23514';end if;
 end_at:=now_at+make_interval(secs=>(p->>'deadline_seconds')::integer);
 guard:=app_private.rag_guards((v->>'id')::uuid,auth.uid(),(p->>'budget_id')::uuid,h.ingestion_budget_id,h.security_id,(p->>'permit_id')::uuid,now_at,end_at,n,'INGESTION');
 perform app_private.rag_quota(guard,auth.uid(),n,'INGESTION',true);
 select coalesce(max(version),0)+1 into ver from app_private.rag_indexes where index_key=(p->>'index_key')::uuid;
 index_id:=gen_random_uuid();job_id:=gen_random_uuid();
 prior:=jsonb_build_object('id',index_id,'index_key',p->>'index_key','version',ver,'environment',p->>'environment','space_sha256',space->>'sha256',
  'provider_id',v->>'id','check_id',p->>'check_id','corpus_sha256',result->>'corpus_sha256','expected_count',jsonb_array_length(manifest));
 insert into app_private.rag_indexes(id,index_key,version,environment,embedding_space_id,space_sha256,dimensions,provider_id,check_id,manifest,corpus_sha256,sha256,build_sha256,expected_count,created_by)
 values(index_id,(p->>'index_key')::uuid,ver,p->>'environment',space->>'id',space->>'sha256',(space->>'dimensions')::integer,(v->>'id')::uuid,(p->>'check_id')::uuid,
  manifest,result->>'corpus_sha256',app_private.rag_sha(prior),app_private.rag_sha(prior),jsonb_array_length(manifest),auth.uid());
 for sid in select distinct (x->>'source_version_id')::uuid from jsonb_array_elements(manifest) x loop
  insert into app_private.rag_index_sources(index_id,source_version_id,source_checksum,chunk_manifest_sha256,expected_count)
   select index_id,sid,min(x->>'source_checksum'),app_private.rag_sha(jsonb_agg(x order by (x->>'ordinal')::integer,x->>'id')),count(*)
   from jsonb_array_elements(manifest) x where x->>'source_version_id'=sid::text;
 end loop;
 insert into app_private.ai_admin_jobs(id,kind,actor_id,environment,provider_id,credential_id,security_id,guard_security_id,budget_id,guard_budget_id,
  pins,request_hash,permit_id,reserved_units,unit_definition_id,deadline_at,created_at,rag_index_id,build_request,evidence_class)
 values(job_id,'REINDEX',auth.uid(),p->>'environment',(v->>'id')::uuid,(v->>'credential_id')::uuid,(v->>'security_id')::uuid,h.security_id,(p->>'budget_id')::uuid,h.ingestion_budget_id,
  jsonb_build_object('provider_hash',v->>'config_sha256','space_sha256',space->>'sha256','index_sha256',app_private.rag_sha(prior),
   'guard_security',h.security_id,'guard_budget',h.ingestion_budget_id,'security',guard->'security','budgets',guard->'budgets'),p->>'request_hash',
  (p->>'permit_id')::uuid,n,'BOUNDED_EMBED_BATCH_V1',end_at,now_at,index_id,
  result||jsonb_build_object('reuse_index_id',origin,'equivalence_id',proof,'source_ids',p->'source_ids','new_source',coalesce((p->>'new_source')::boolean,false)),'LIVE_COMPATIBILITY');
 result:=jsonb_build_object('id',job_id,'index_id',index_id,'status','QUEUED','planned_calls',n,'copy_count',jsonb_array_length(manifest)-missing);
 insert into app_private.request_receipts(user_id,operation,idempotency_key,request_hash,resource_id,response_meta)
  values(auth.uid(),'rag.index.create',(p->>'idempotency_key')::uuid,p->>'request_hash',job_id,result);
 perform app_private.rag_audit(index_id,'rag.create',jsonb_build_object('job_id',job_id,'corpus_sha256',result->>'corpus_sha256','planned_calls',n));
 return result;
end $$;
alter function app_private.rag_catalog_internal(text,jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_catalog_internal(text,jsonb) from public,anon,authenticated,service_role;

create function app_private.rag_catalog(command text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if current_setting('role',true)<>'tn_operations' or not app_private.has_app_role('admin') then
  raise exception 'Admin corpus management required' using errcode='42501';end if;
 return app_private.rag_catalog_internal(command,p);
end $$;
alter function app_private.rag_catalog(text,jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_catalog(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_catalog(text,jsonb) to tn_operations;

create function app_private.rag_build_context(j app_private.ai_admin_jobs) returns jsonb language plpgsql security definer set search_path='' as $$
declare i app_private.rag_indexes;v jsonb;g jsonb;
begin
 if j.kind<>'REINDEX' or not exists(select 1 from public.profiles p join app_private.user_roles r on r.user_id=p.id
   where p.id=j.actor_id and p.account_status='ACTIVE' and r.role_code=case when (j.build_request->>'new_source')::boolean then 'expert' else 'admin' end) then raise exception 'Owner unavailable' using errcode='42501';end if;
 select * into i from app_private.rag_indexes where id=j.rag_index_id;
 if i.state<>'BUILDING' or i.build_sha256<>j.pins->>'index_sha256' or i.space_sha256<>j.pins->>'space_sha256' or
  i.manifest<>app_private.rag_manifest(j.build_request->'source_ids',(j.build_request->>'new_source')::boolean,j.actor_id) then
  raise exception 'Index source or snapshot changed' using errcode='23514';end if;
 v:=app_private.rag_provider(j.provider_id,i.check_id);
 if v->>'config_sha256'<>j.pins->>'provider_hash' or v->>'credential_id'<>j.credential_id::text or
  i.space_sha256<>(app_private.rag_space(i.embedding_space_id)->>'sha256') then raise exception 'Provider binding changed' using errcode='23514';end if;
 g:=app_private.rag_guards(j.provider_id,j.actor_id,j.budget_id,j.guard_budget_id,j.guard_security_id,j.permit_id,j.created_at,j.deadline_at,j.reserved_units,'INGESTION');
 perform app_private.rag_quota(g,j.actor_id,0,'INGESTION',false);
 return jsonb_build_object('provider',v,'guards',g,'index',to_jsonb(i),'job',to_jsonb(j),'actor',j.actor_id,'class','INGESTION',
  'now',clock_timestamp(),'permit_id',j.permit_id,'budget_id',j.budget_id,'security_id',j.security_id,
  'embedding_registry',(select to_jsonb(m) from app_private.embedding_models m where id=i.embedding_space_id),
  'space',app_private.rag_space(i.embedding_space_id),'space_ref',app_private.rag_space_ref(i.embedding_space_id,i.environment));
end $$;
alter function app_private.rag_build_context(app_private.ai_admin_jobs) owner to tn_rag_index_owner;
revoke all on function app_private.rag_build_context(app_private.ai_admin_jobs) from public,anon,authenticated,service_role;

create function app_private.rag_build_invalid(j app_private.ai_admin_jobs) returns boolean language plpgsql security definer set search_path='' as $$
begin
 perform app_private.rag_build_context(j);return false;
exception when check_violation or insufficient_privilege or sqlstate 'PT429' then return true;
end $$;
alter function app_private.rag_build_invalid(app_private.ai_admin_jobs) owner to tn_rag_index_owner;
revoke all on function app_private.rag_build_invalid(app_private.ai_admin_jobs) from public,anon,authenticated,service_role;

create function app_private.rag_authorize_call(ctx jsonb,ordinal integer,run_id uuid,admin_id uuid,token uuid,end_at timestamptz) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v jsonb:=ctx->'provider';g jsonb:=ctx->'guards';b jsonb;s jsonb;ceiling integer;active_n bigint;subject_n bigint;
 actor uuid:=(ctx->>'actor')::uuid;cls text:=ctx->>'class';c app_private.ai_runtime_calls;h jsonb:=g->'heads';
begin
 select min((x->'body'->'limits'->>'max_concurrency')::integer) into ceiling from jsonb_array_elements(g->'security') x;
 select count(*) into active_n from app_private.ai_runtime_calls where environment=v->>'environment'
  and status in ('AUTHORIZED','UNKNOWN') and deadline_at>clock_timestamp();
 if ceiling is null or active_n>=ceiling then raise exception 'Shared outbound concurrency exhausted' using errcode='PT429';end if;
 select count(*) into active_n from app_private.ai_runtime_calls c2 join app_private.ai_provider_versions p2 on p2.id=c2.provider_id
  where c2.environment=v->>'environment' and p2.provider_key=(v->>'provider_key')::uuid
   and c2.status in ('AUTHORIZED','UNKNOWN') and c2.deadline_at>clock_timestamp();
 if active_n>=least(ceiling,(v->'config'->'limits'->>'max_concurrency')::integer) then raise exception 'Provider busy' using errcode='PT429';end if;
 for b in select value->'body' from jsonb_array_elements(g->'budgets') loop
  select count(*),count(*) filter(where actor_id=actor) into active_n,subject_n from app_private.ai_runtime_calls
   where environment=v->>'environment' and budget_class=cls and status in ('AUTHORIZED','UNKNOWN') and deadline_at>clock_timestamp();
  if active_n>=(b->>'global_concurrent')::integer or subject_n>=(b->>'subject_concurrent')::integer then raise exception 'Class concurrency exhausted' using errcode='PT429';end if;
 end loop;
 insert into app_private.ai_runtime_calls(id,admin_job_id,ai_run_id,provider_id,actor_id,environment,budget_class,budget_id,guard_budget_id,
  security_id,guard_security_id,lease_token,deadline_at,reserved_units,unit_definition_id,policy_epoch,ordinal,permit_id,evidence_class)
 values(gen_random_uuid(),admin_id,run_id,(v->>'id')::uuid,actor,v->>'environment',cls,(ctx->>'budget_id')::uuid,
  (case cls when 'INGESTION' then h->>'ingestion_budget_id' else h->>'execution_budget_id' end)::uuid,
  (ctx->>'security_id')::uuid,(h->>'security_id')::uuid,token,end_at,1,
  case cls when 'INGESTION' then 'BOUNDED_EMBED_BATCH_V1' else 'BOUNDED_MANAGED_CALL_V1' end,
  (h->>'policy_epoch')::bigint,ordinal,(ctx->>'permit_id')::uuid,ctx->>'evidence_class') returning * into c;
 perform app_private.rag_audit(coalesce(admin_id,run_id),'rag.authorize',jsonb_build_object('call_id',c.id,'class',cls,'ordinal',ordinal,
  'provider_hash',v->>'config_sha256','budget_id',ctx->>'budget_id','policy_epoch',h->'policy_epoch'));
 return ctx||jsonb_build_object('call',to_jsonb(c),'credential',(select to_jsonb(cr) from app_private.ai_provider_credentials cr where id=(v->>'credential_id')::uuid));
end $$;
alter function app_private.rag_authorize_call(jsonb,integer,uuid,uuid,uuid,timestamptz) owner to tn_rag_index_owner;
revoke all on function app_private.rag_authorize_call(jsonb,integer,uuid,uuid,uuid,timestamptz) from public,anon,authenticated,service_role;

create function app_private.rag_usage(usage jsonb) returns jsonb language plpgsql immutable set search_path='' as $$
begin
 if jsonb_typeof(usage) is distinct from 'object' or octet_length(usage::text)>1024 or exists(select 1 from jsonb_each(usage) u
  where u.key not in ('input_tokens','output_tokens','embedding_tokens','usage_known') or case when u.key='usage_known' then
   jsonb_typeof(u.value)<>'boolean' else jsonb_typeof(u.value)<>'number' or u.value::text !~ '^[0-9]{1,18}$' end) then
  raise exception 'Invalid safe usage' using errcode='23514';end if;
 return usage;
end $$;
revoke all on function app_private.rag_usage(jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_usage(jsonb) to tn_rag_index_owner;

create function app_private.rag_fail_ingestion(j app_private.ai_admin_jobs) returns void language plpgsql security definer set search_path='' as $$
declare sid uuid;mid uuid;
begin
 if not coalesce((j.build_request->>'new_source')::boolean,false) then return;end if;
 sid:=(j.build_request->'source_ids'->>0)::uuid;
 select (processing_meta->>'private_media_id')::uuid into mid from app_private.source_versions where id=sid and created_by=j.actor_id and status in ('PROCESSING','FAILED','RETIRED');
 if mid is null then return;end if;
 update app_private.source_versions set status='FAILED' where id=sid and created_by=j.actor_id and status='PROCESSING';
 update app_private.media_objects set status='REJECTED' where id=mid and owner_id=j.actor_id and status in ('PENDING','READY');
end $$;
alter function app_private.rag_fail_ingestion(app_private.ai_admin_jobs) owner to tn_rag_index_owner;
revoke all on function app_private.rag_fail_ingestion(app_private.ai_admin_jobs) from public,anon,authenticated,service_role;

create function app_private.rag_worker(command text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare j app_private.ai_admin_jobs;i app_private.rag_indexes;ctx jsonb;batch jsonb;item jsonb;vector_result jsonb;copied app_private.rag_chunk_embeddings;
 c app_private.ai_runtime_calls;ordinal integer;limit_n integer;n integer:=0;known boolean;now_at timestamptz;source_id uuid;manifest jsonb;ref jsonb;evidence_kind text;
begin
 if current_setting('role',true)<>'tn_provider_admin_worker' then raise exception 'Worker required' using errcode='42501';end if;
 perform pg_advisory_xact_lock_shared(247,9);perform pg_advisory_xact_lock_shared(247,8);perform pg_advisory_xact_lock(247,10);
 now_at:=clock_timestamp();
 if command in ('OWNERS','MAINTAIN') then
  limit_n:=(p->>'limit')::integer;if limit_n is null or limit_n not between 1 and 100 or p->>'environment' is null then raise exception 'Bounded batch required' using errcode='22023';end if;
  if command='OWNERS' then return (select coalesce(jsonb_agg(actor_id),'[]') from (select distinct actor_id from app_private.ai_admin_jobs
   where kind='REINDEX' and environment=p->>'environment' and (not coalesce((build_request->>'new_source')::boolean,false) or upload_verified_at is not null) and (status='QUEUED' or status='RUNNING' and lease_until<=now_at)
   order by actor_id limit limit_n) x);end if;
  for j in select * from app_private.ai_admin_jobs where kind='REINDEX' and environment=p->>'environment' and status in ('QUEUED','RUNNING')
   and (app_private.rag_build_invalid(ai_admin_jobs) or deadline_at<=now_at or status='RUNNING' and lease_until<=now_at and (provider_calls>0 or attempt_count>=3))
   order by created_at,id limit limit_n for update skip locked loop
   known:=false;
   begin perform app_private.rag_build_context(j);
   exception when check_violation or insufficient_privilege or sqlstate 'PT429' then known:=true;end;
   if known or j.deadline_at<=now_at or j.status='RUNNING' and j.lease_until<=now_at and (j.provider_calls>0 or j.attempt_count>=3) then
    update app_private.ai_admin_jobs set status=case when j.deadline_at<=now_at then 'EXPIRED' else 'FAILED' end,finished_at=now_at,
     result_code=case when j.provider_calls>0 then 'outcome_unknown' else 'index_invalid' end where id=j.id;
    update app_private.rag_indexes set state='FAILED' where id=j.rag_index_id and state='BUILDING';
    perform app_private.rag_fail_ingestion(j);
    perform app_private.rag_audit(j.rag_index_id,'rag.cleanup',jsonb_build_object('job_id',j.id,'reason_code','INVALID_OR_EXPIRED'));n:=n+1;
   end if;
  end loop;
  update app_private.ai_runtime_calls set status='UNKNOWN' where id in(select id from app_private.ai_runtime_calls
   where environment=p->>'environment' and budget_class='INGESTION' and status='AUTHORIZED' and deadline_at<=now_at order by deadline_at,id limit limit_n for update skip locked);
  return to_jsonb(n);
 end if;
 if command='CLAIM' then
  select * into j from app_private.ai_admin_jobs where kind='REINDEX' and actor_id=auth.uid() and environment=p->>'environment'
   and (not coalesce((build_request->>'new_source')::boolean,false) or upload_verified_at is not null)
   and (status='QUEUED' or status='RUNNING' and lease_until<=now_at) order by created_at,id limit 1 for update skip locked;
  if j.id is null then return null;end if;
  if j.deadline_at<=now_at or j.attempt_count>=3 or j.status='RUNNING' and j.provider_calls>0 or app_private.rag_build_invalid(j) then
   update app_private.ai_admin_jobs set status='FAILED',finished_at=now_at,result_code='outcome_unknown' where id=j.id;
   update app_private.rag_indexes set state='FAILED' where id=j.rag_index_id and state='BUILDING';
   perform app_private.rag_fail_ingestion(j);
   perform app_private.rag_audit(j.rag_index_id,'rag.claim_rejected',jsonb_build_object('job_id',j.id));return null;
  end if;
  ctx:=app_private.rag_build_context(j);
  limit_n:=(p->>'lease_seconds')::integer;if limit_n is null or limit_n not between 1 and 300 then raise exception 'Invalid lease' using errcode='22023';end if;
  update app_private.ai_admin_jobs set status='RUNNING',lease_token=gen_random_uuid(),lease_until=least(deadline_at,now_at+make_interval(secs=>limit_n)),
   attempt_count=attempt_count+1 where id=j.id returning * into j;
  perform app_private.rag_audit(j.rag_index_id,'rag.claim',jsonb_build_object('job_id',j.id,'attempt',j.attempt_count));return to_jsonb(j)-array['pins','result_report','usage_data'];
 end if;
 select * into j from app_private.ai_admin_jobs where id=(p->>'id')::uuid and kind='REINDEX' and actor_id=auth.uid() and environment=p->>'environment' for update;
 if j.id is null or j.status<>'RUNNING' or j.lease_token is distinct from (p->>'lease_token')::uuid or j.lease_until<=now_at or j.deadline_at<=now_at then
  raise exception 'Stale index lease' using errcode='PT409';end if;
 if (j.build_request->>'new_source')::boolean and j.upload_verified_at is null then raise exception 'Upload not verified' using errcode='PT409';end if;
 select * into i from app_private.rag_indexes where id=j.rag_index_id;
 if command='ABORT' then
  update app_private.ai_admin_jobs set status='FAILED',finished_at=now_at,result_code='index_invalid',usage_known=coalesce((p->'usage'->>'usage_known')::boolean,false),
   usage_data=app_private.rag_usage(coalesce(p->'usage','{"usage_known":false}')) where id=j.id;
  if p->>'call_id' is not null then update app_private.ai_runtime_calls set status='FINISHED',finished_at=now_at,
   usage_data=app_private.rag_usage(coalesce(p->'usage','{"usage_known":false}')),usage_known=coalesce((p->'usage'->>'usage_known')::boolean,false)
   where id=(p->>'call_id')::uuid and admin_job_id=j.id and actor_id=j.actor_id and lease_token=j.lease_token and status='AUTHORIZED';end if;
  update app_private.rag_indexes set state='FAILED' where id=i.id and state='BUILDING';
  perform app_private.rag_fail_ingestion(j);
  perform app_private.rag_audit(i.id,'rag.failed',jsonb_build_object('job_id',j.id,'reason_code','INDEX_EXECUTION_FAILED'));
  return jsonb_build_object('id',j.id,'status','FAILED');
 end if;
 ctx:=app_private.rag_build_context(j);
 if command='CONTEXT' then return ctx;
 elsif command='INSPECT' then
  select * into c from app_private.ai_runtime_calls where id=(p->>'call_id')::uuid and admin_job_id=j.id and actor_id=j.actor_id
   and environment=j.environment and lease_token=j.lease_token and provider_id=j.provider_id and budget_id=j.budget_id
   and security_id=j.security_id and status='AUTHORIZED' and finished_at is null and deadline_at=least(j.lease_until,j.deadline_at) and deadline_at>now_at;
  if c.id is null then raise exception 'Authorized call required' using errcode='PT409';end if;
  return ctx||jsonb_build_object('call',to_jsonb(c),'credential',(select to_jsonb(cr) from app_private.ai_provider_credentials cr where id=j.credential_id));
 elsif command='COPY' then
  for item in select value from jsonb_array_elements(j.build_request->'plan') where value->>'action'='COPY_VERIFIED' loop
   ref:=item-'action';
   if not app_private.rag_copyable((j.build_request->>'reuse_index_id')::uuid,i.embedding_space_id,(j.build_request->>'equivalence_id')::uuid,ref,j.environment) then
    raise exception 'Copy evidence withdrawn' using errcode='23514';end if;
   select * into copied from app_private.rag_chunk_embeddings where index_id=(j.build_request->>'reuse_index_id')::uuid and chunk_id=(item->>'id')::uuid;
   insert into app_private.rag_chunk_embeddings(index_id,chunk_id,text_hash,embedding,vector_sha256,producer_id,producer_check_id,produced_at,security_id,budget_id,
    call_id,origin_index_id,equivalence_id,copy_job_id)
   values(i.id,copied.chunk_id,copied.text_hash,copied.embedding,copied.vector_sha256,copied.producer_id,copied.producer_check_id,copied.produced_at,copied.security_id,copied.budget_id,
    copied.call_id,copied.index_id,(j.build_request->>'equivalence_id')::uuid,j.id) on conflict(index_id,chunk_id) do nothing;n:=n+1;
  end loop;
  perform app_private.rag_audit(i.id,'rag.copy',jsonb_build_object('job_id',j.id,'copied_count',n,'new_provider_calls',0));return to_jsonb(n);
 elsif command in ('READ_BATCH','AUTHORIZE') then
  ordinal:=(p->>'ordinal')::integer;
  if ordinal is null or ordinal<0 or ordinal>=j.reserved_units then raise exception 'Invalid batch ordinal' using errcode='23514';end if;
  select jsonb_agg(x.item order by x.position) into batch from (select value as item,row_number() over(order by ord) as position
   from jsonb_array_elements(j.build_request->'plan') with ordinality el(value,ord) where value->>'action'='EMBED_REQUIRED') x
   where position>ordinal*(j.build_request->>'batch_size')::integer and position<=(ordinal+1)*(j.build_request->>'batch_size')::integer;
  if command='READ_BATCH' then
   if coalesce((j.build_request->>'new_source')::boolean,false) then
    return jsonb_build_object('batch',batch,'source',(select to_jsonb(s) from app_private.source_versions s where id=(batch->0->>'source_version_id')::uuid),
      'media',(select to_jsonb(m) from app_private.media_objects m join app_private.source_versions s on m.id=(s.processing_meta->>'private_media_id')::uuid where s.id=(batch->0->>'source_version_id')::uuid));
   end if;
   return jsonb_build_object('batch',batch,'texts',(select jsonb_agg(sc.text_body order by b.n) from jsonb_array_elements(batch) with ordinality b(item,n)
    join app_private.source_chunks sc on sc.id=(b.item->>'id')::uuid));
  end if;
  if p->>'evidence_class' is null or p->>'evidence_class' not in ('LIVE_COMPATIBILITY','SYNTHETIC_CONTRACT') then raise exception 'Execution evidence class required' using errcode='23514';end if;
  ctx:=app_private.rag_authorize_call(ctx||jsonb_build_object('evidence_class',p->>'evidence_class'),ordinal,null,j.id,j.lease_token,least(j.lease_until,j.deadline_at));
  update app_private.ai_admin_jobs set provider_calls=provider_calls+1,usage_known=false where id=j.id;
  return ctx||jsonb_build_object('batch',batch);
 elsif command='PERSIST' then
  select * into c from app_private.ai_runtime_calls where id=(p->>'call_id')::uuid and admin_job_id=j.id and actor_id=j.actor_id and environment=j.environment
   and lease_token=j.lease_token and status='AUTHORIZED' and deadline_at>now_at;
  if c.id is null or jsonb_typeof(p->'vectors') is distinct from 'array' then raise exception 'Authorized batch required' using errcode='PT409';end if;
  select jsonb_agg(x.item order by x.position) into batch from (select value as item,row_number() over(order by ord) as position from jsonb_array_elements(j.build_request->'plan') with ordinality el(value,ord)
   where value->>'action'='EMBED_REQUIRED') x where position>c.ordinal*(j.build_request->>'batch_size')::integer and position<=(c.ordinal+1)*(j.build_request->>'batch_size')::integer;
  if jsonb_array_length(batch)<>jsonb_array_length(p->'vectors') then raise exception 'Incomplete batch' using errcode='23514';end if;
  n:=0;
  for item in select value from jsonb_array_elements(batch) loop
   vector_result:=p->'vectors'->n;
   if vector_result->>'chunk_id' is distinct from item->>'id' then raise exception 'Wrong chunk result' using errcode='23514';end if;
   if (j.build_request->>'new_source')::boolean then
    if vector_result->>'text_body' is null or encode(pg_catalog.sha256(convert_to(vector_result->>'text_body','UTF8')),'hex')<>item->>'text_hash' then raise exception 'Changed ingest text' using errcode='23514';end if;
    insert into app_private.source_chunks(id,source_version_id,ordinal,text_body,locator,text_hash,embedding_model,embedding)
    values((item->>'id')::uuid,(item->>'source_version_id')::uuid,(item->>'ordinal')::integer,vector_result->>'text_body',item->>'locator',item->>'text_hash',i.embedding_space_id,(vector_result->>'vector')::extensions.vector);
   end if;
   insert into app_private.rag_chunk_embeddings(index_id,chunk_id,text_hash,embedding,vector_sha256,producer_id,producer_check_id,produced_at,security_id,budget_id,call_id)
   values(i.id,(item->>'id')::uuid,item->>'text_hash',(vector_result->>'vector')::extensions.vector,vector_result->>'vector_sha256',j.provider_id,i.check_id,now_at,j.security_id,j.budget_id,c.id);n:=n+1;
  end loop;
  update app_private.ai_runtime_calls set status='FINISHED',finished_at=now_at,usage_data=app_private.rag_usage(p->'usage'),
   usage_known=coalesce((p->'usage'->>'usage_known')::boolean,false) where id=c.id;
  perform app_private.rag_audit(i.id,'rag.persist_batch',jsonb_build_object('job_id',j.id,'call_id',c.id,'ordinal',c.ordinal,'count',n));return to_jsonb(n);
 elsif command='COMPLETE' then
  if (select count(*) from app_private.rag_chunk_embeddings where index_id=i.id)<>i.expected_count
   or exists(select 1 from app_private.ai_runtime_calls where admin_job_id=j.id and status<>'FINISHED') then raise exception 'Incomplete index' using errcode='23514';end if;
  if (j.build_request->>'new_source')::boolean then
   source_id:=(j.build_request->'source_ids'->>0)::uuid;
   select jsonb_agg(jsonb_build_object('id',sc.id,'ordinal',sc.ordinal,'text_body',sc.text_body,'locator',sc.locator,'text_hash',sc.text_hash) order by sc.ordinal) into manifest
    from app_private.source_chunks sc where sc.source_version_id=source_id;
   if p->>'source_manifest_canonical' is null or (p->>'source_manifest_canonical')::jsonb is distinct from manifest then raise exception 'Ingest manifest mismatch' using errcode='23514';end if;
   update app_private.media_objects set status='READY' where id=(select (processing_meta->>'private_media_id')::uuid from app_private.source_versions where id=source_id);
   update app_private.source_versions set media_object_id=(processing_meta->>'private_media_id')::uuid,status='READY',processing_meta=(processing_meta-'pending_chunks')||jsonb_build_object('validated',true,'chunk_count',jsonb_array_length(manifest),
    'embedding_id',i.embedding_space_id,'manifest_hash',encode(pg_catalog.sha256(convert_to(p->>'source_manifest_canonical','UTF8')),'hex')) where id=source_id;
  end if;
  select to_jsonb(app_private.rag_sha(jsonb_agg(to_jsonb(e)-'embedding' order by e.chunk_id))) into ref
   from app_private.rag_chunk_embeddings e where index_id=i.id;
  evidence_kind:=case when exists(select 1 from app_private.ai_runtime_calls where admin_job_id=j.id and evidence_class='SYNTHETIC_CONTRACT')
    or exists(select 1 from app_private.rag_chunk_embeddings e join app_private.rag_indexes old_i on old_i.id=e.origin_index_id
       where e.index_id=i.id and old_i.evidence_class='SYNTHETIC_CONTRACT') then 'SYNTHETIC_CONTRACT' else 'LIVE_COMPATIBILITY' end;
  update app_private.rag_indexes set state='READY',content_sha256=ref#>>'{}',evidence_class=evidence_kind,
   sha256=app_private.rag_sha(jsonb_build_object('build_sha256',build_sha256,'content_sha256',ref#>>'{}','evidence_class',evidence_kind)) where id=i.id;
  update app_private.ai_admin_jobs set status='SUCCEEDED',finished_at=now_at,result_code='build_ready',usage_known=not exists(
   select 1 from app_private.ai_runtime_calls where admin_job_id=j.id and not usage_known),result_report=jsonb_build_object('index_id',i.id,'expected_count',i.expected_count,
    'copy_count',(j.build_request->>'copy_count')::integer,'new_provider_calls',j.provider_calls) where id=j.id;
  perform app_private.rag_audit(i.id,'rag.ready',jsonb_build_object('job_id',j.id,'corpus_sha256',i.corpus_sha256));return jsonb_build_object('id',j.id,'index_id',i.id,'status','SUCCEEDED');
 end if;
 raise exception 'Invalid worker command' using errcode='22023';
end $$;
alter function app_private.rag_worker(text,jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_worker(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_worker(text,jsonb) to tn_provider_admin_worker;

create or replace function app_private.ai_provider_job_reason(j app_private.ai_admin_jobs) returns text
language plpgsql security definer set search_path='' as $$
declare v app_private.ai_provider_versions;c app_private.ai_provider_credentials;h app_private.ai_operator_policy_heads;
    s app_private.ai_security_policies;b app_private.ai_budget_policies;permit jsonb;grant_permit jsonb;
    now_at timestamptz:=clock_timestamp();calls bigint;units numeric;expected jsonb;
begin
    if not exists(select 1 from public.profiles p join app_private.user_roles r on r.user_id=p.id
        where p.id=j.actor_id and p.account_status='ACTIVE' and r.role_code='admin') then return 'owner_unavailable';end if;
    if j.deadline_at<=now_at then return 'deadline_expired';end if;
    if j.probe_schema_sha256 is null then return 'pins_mismatch';end if;
    if j.unit_definition_id<>'BOUNDED_PROVIDER_PROBE_V1' then return 'budget_unavailable';end if;
    select * into v from app_private.ai_provider_versions where id=j.provider_id;
    select * into c from app_private.ai_provider_credentials where id=j.credential_id;
    if v.id is null or v.state not in ('DRAFT','VERIFIED') or c.id is null or c.state='REVOKED' or
        v.credential_id<>c.id or v.environment<>j.environment or c.environment<>v.environment or
        c.purpose<>v.purpose or c.base_url<>v.config->>'base_url' or c.provider_key<>v.provider_key then
        return 'provider_unavailable';end if;
    if j.pins->>'provider_hash' is distinct from v.config_sha256 or j.pins->>'provider_id' is distinct from v.id::text
        or j.pins->>'credential_id' is distinct from c.id::text or j.security_id<>v.security_id then return 'pins_mismatch';end if;
    select * into h from app_private.ai_operator_policy_heads where environment=j.environment;
    if h.security_id is null or h.test_budget_id is null then return 'policy_revoked';end if;
    if v.purpose='EMBEDDING' and not exists(select 1 from app_private.embedding_models m where m.id=v.embedding_space_id
        and m.model_name=v.config->>'model' and m.dimensions=(v.config->>'dimensions')::integer) then return 'pins_mismatch';end if;
    for s in select * from app_private.ai_security_policies where id in(j.security_id,j.guard_security_id,h.security_id) loop
        if s.state<>'AVAILABLE' or s.environment<>j.environment or
            (s.body->>'valid_from')::numeric>extract(epoch from now_at) or
            (s.body->>'valid_until')::numeric<extract(epoch from j.deadline_at) or
            not(s.body->'allowed_base_urls' ? (v.config->>'base_url')) or
            not(s.body->'allowed_profiles' ? (v.config->>'profile')) then return 'policy_revoked';end if;
        if s.id=j.security_id then expected:=j.pins->'security';
        elsif s.id=j.guard_security_id then expected:=j.pins->'security_guard';else expected:=null;end if;
        if expected is not null and expected is distinct from jsonb_build_object('id',s.id,'version',s.version,'sha256',s.sha256,'environment',s.environment) then return 'pins_mismatch';end if;
    end loop;
    for b in select * from app_private.ai_budget_policies where id in(j.budget_id,j.guard_budget_id,h.test_budget_id) loop
        if b.state<>'AVAILABLE' or b.environment<>j.environment or b.body->>'schema_version' is distinct from '2' or
            b.body->>'budget_class' is distinct from 'PROVIDER_TEST' or b.body->>'unit_definition_id' is distinct from j.unit_definition_id or
            (b.body->>'valid_from')::numeric>extract(epoch from now_at) or
            (b.body->>'valid_until')::numeric<extract(epoch from j.deadline_at) or
            (b.body->>'deadline_seconds')::integer is null or (b.body->>'deadline_seconds')::integer<1 or
            j.deadline_at>j.created_at+make_interval(secs=>(b.body->>'deadline_seconds')::integer) or
            (b.body->>'max_reservation_units')::numeric<j.reserved_units then return 'budget_unavailable';end if;
        select value into permit from jsonb_array_elements(b.body->'permits') where value->>'id'=j.permit_id::text;
        if permit is null or permit->>'provider_id' is distinct from v.id::text or
            permit->>'candidate_sha256' is distinct from v.config_sha256 or permit->>'environment' is distinct from j.environment or
            permit->>'purpose' is distinct from v.purpose or permit->>'model' is distinct from v.config->>'model' or
            permit->>'unit_definition_id' is distinct from j.unit_definition_id or
            permit->>'evidence_class' is distinct from j.evidence_class or
            not(permit->'actor_scope'->'actor_ids' ? j.actor_id::text) or
            (permit->>'valid_from')::numeric>extract(epoch from now_at) or
            (permit->>'expires_at')::numeric<extract(epoch from j.deadline_at) then return 'budget_unavailable';end if;
        if grant_permit is not null and grant_permit is distinct from permit then return 'pins_mismatch';end if;
        grant_permit:=permit;
        if b.id=j.budget_id then expected:=j.pins->'budget';
        elsif b.id=j.guard_budget_id then expected:=j.pins->'budget_guard';else expected:=null;end if;
        if expected is not null and expected is distinct from jsonb_build_object('id',b.id,'version',b.version,'sha256',b.sha256,'environment',b.environment) then return 'pins_mismatch';end if;
        select coalesce(sum(reserved_units),0) into units from app_private.ai_admin_jobs
            where kind='PROVIDER_TEST' and environment=j.environment and created_at>now_at-make_interval(secs=>(b.body->>'window_seconds')::integer);
        if units>(b.body->>'global_units')::numeric then return 'budget_unavailable';end if;
        select coalesce(sum(reserved_units),0) into units from app_private.ai_admin_jobs
            where kind='PROVIDER_TEST' and environment=j.environment and actor_id=j.actor_id and created_at>now_at-make_interval(secs=>(b.body->>'window_seconds')::integer);
        if units>(b.body->>'subject_units')::numeric then return 'budget_unavailable';end if;
    end loop;
    select count(*),coalesce(sum(reserved_units),0) into calls,units from app_private.ai_admin_jobs where permit_id=j.permit_id;
    if calls>(grant_permit->>'max_calls')::numeric or units>(grant_permit->>'max_units')::numeric then return 'budget_unavailable';end if;
    return null;
end $$;

create or replace function app_private.ai_provider_worker(command text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare j app_private.ai_admin_jobs;v app_private.ai_provider_versions;c app_private.ai_provider_credentials;
    h app_private.ai_operator_policy_heads;call_row app_private.ai_runtime_calls;reason text;token uuid;
    now_at timestamptz;duration integer;batch integer;n integer:=0;active_n bigint;limit_n integer;subject_n bigint;
    b app_private.ai_budget_policies;security app_private.ai_security_policies;rows jsonb;result jsonb;
begin
    if current_setting('role',true) is distinct from 'tn_provider_admin_worker' then raise exception 'Forbidden' using errcode='42501';end if;
    perform pg_advisory_xact_lock_shared(247,9);
    perform pg_advisory_xact_lock(247,10);
    now_at:=clock_timestamp();
    if command in ('OWNERS','MAINTAIN') then
        batch:=(p->>'batch_size')::integer;
        if batch is null or batch not between 1 and 100 or p->>'environment' is null then raise exception 'Invalid batch' using errcode='22023';end if;
        if command='OWNERS' then
            select coalesce(jsonb_agg(actor_id),'[]') into rows from (
                select distinct j2.actor_id from app_private.ai_admin_jobs j2 where j2.kind='PROVIDER_TEST' and j2.environment=p->>'environment'
                and (j2.status='QUEUED' or j2.status='RUNNING' and j2.lease_until<=now_at)
                and app_private.ai_provider_job_reason(j2) is null order by actor_id limit batch) owners;
            return rows;
        end if;
        for j in select q.* from app_private.ai_admin_jobs q where q.kind='PROVIDER_TEST' and q.environment=p->>'environment'
            and q.status in ('QUEUED','RUNNING') and (app_private.ai_provider_job_reason(q) is not null or
                q.status='RUNNING' and q.lease_until<=now_at and (q.provider_calls>0 or q.attempt_count>=3) or
                q.status='QUEUED' and q.attempt_count>=3)
            order by q.created_at,q.id limit batch for update skip locked loop
            reason:=app_private.ai_provider_job_reason(j);
            if reason is null and j.status='RUNNING' and j.lease_until<=now_at and j.provider_calls>0 then reason:='outcome_unknown';end if;
            if reason is null and j.attempt_count>=3 and (j.status='QUEUED' or j.lease_until<=now_at) then reason:='attempt_limit';end if;
            if reason is not null then
                update app_private.ai_admin_jobs set status=case when reason='deadline_expired' then 'EXPIRED' else 'FAILED' end,
                    result_code=reason,finished_at=now_at,usage_known=provider_calls=0 where id=j.id;
                perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.cleanup',jsonb_build_object('reason_code',reason));
                n:=n+1;
            end if;
        end loop;
        update app_private.ai_runtime_calls set status='UNKNOWN' where id in (
            select id from app_private.ai_runtime_calls where environment=p->>'environment'
            and status='AUTHORIZED' and deadline_at<=now_at order by deadline_at,id limit batch for update skip locked);
        return to_jsonb(n);
    end if;
    if command='CLAIM' then
        duration:=(p->>'lease_seconds')::integer;
        if duration is null or duration not between 1 and 300 or auth.uid() is null then raise exception 'Invalid claim' using errcode='22023';end if;
        select * into j from app_private.ai_admin_jobs where kind='PROVIDER_TEST' and actor_id=auth.uid() and environment=p->>'environment'
            and (status='QUEUED' or status='RUNNING' and lease_until<=now_at)
            order by created_at,id limit 1 for update skip locked;
        if j.id is null then return null;end if;
        reason:=app_private.ai_provider_job_reason(j);
        if reason is null and j.provider_calls>0 then reason:='outcome_unknown';end if;
        if reason is null and j.attempt_count>=3 then reason:='attempt_limit';end if;
        if reason is not null then
            update app_private.ai_admin_jobs set status=case when reason='deadline_expired' then 'EXPIRED' else 'FAILED' end,
                finished_at=now_at,result_code=reason,usage_known=provider_calls=0 where id=j.id;
            perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.claim_rejected',jsonb_build_object('reason_code',reason));
            return null;
        end if;
        token:=gen_random_uuid();
        update app_private.ai_admin_jobs set status='RUNNING',lease_token=token,
            lease_until=least(deadline_at,now_at+make_interval(secs=>duration)),attempt_count=attempt_count+1 where id=j.id returning * into j;
        perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.claim',jsonb_build_object('attempt',j.attempt_count));
        return to_jsonb(j)-array['result_report','usage_data'];
    end if;
    select * into j from app_private.ai_admin_jobs where kind='PROVIDER_TEST' and id=(p->>'id')::uuid and actor_id=auth.uid()
        and environment=p->>'environment' for update;
    if j.id is null or j.status<>'RUNNING' or j.lease_token is distinct from (p->>'lease_token')::uuid
        or j.lease_until<=now_at then raise exception 'Stale provider lease' using errcode='PT409';end if;
    reason:=app_private.ai_provider_job_reason(j);
    if command in ('AUTHORIZE','INSPECT') then
        if reason is not null then raise exception 'Provider execution unavailable' using errcode='23514';end if;
        if command='AUTHORIZE' and j.provider_calls<>0 then raise exception 'Call already authorized' using errcode='23505';end if;
        select * into h from app_private.ai_operator_policy_heads where environment=j.environment;
        select * into v from app_private.ai_provider_versions where id=j.provider_id;
        if command='AUTHORIZE' then
        -- One global per-environment security ceiling spans all managed job classes.
        select min((body->'limits'->>'max_concurrency')::integer) into limit_n
            from app_private.ai_security_policies where id in(j.security_id,j.guard_security_id,h.security_id);
        select count(*) into active_n from app_private.ai_runtime_calls where environment=j.environment
            and status in ('AUTHORIZED','UNKNOWN') and deadline_at>now_at;
        if limit_n is null or active_n>=limit_n then raise exception 'Provider busy' using errcode='PT429';end if;
        -- A per-revision provider limit cannot be bypassed with another worker/adapter instance.
        select count(*) into active_n from app_private.ai_runtime_calls rc
            join app_private.ai_provider_versions pv on pv.id=rc.provider_id
            where rc.environment=j.environment and pv.provider_key=v.provider_key
            and rc.status in ('AUTHORIZED','UNKNOWN') and rc.deadline_at>now_at;
        if active_n>=least(limit_n,(v.config->'limits'->>'max_concurrency')::integer) then
            raise exception 'Provider busy' using errcode='PT429';end if;
        for b in select * from app_private.ai_budget_policies where id in(j.budget_id,j.guard_budget_id,h.test_budget_id) loop
            select count(*),count(*) filter(where actor_id=j.actor_id) into active_n,subject_n from app_private.ai_runtime_calls
                where environment=j.environment and budget_class='PROVIDER_TEST'
                and status in ('AUTHORIZED','UNKNOWN') and deadline_at>now_at;
            if active_n>=(b.body->>'global_concurrent')::integer or subject_n>=(b.body->>'subject_concurrent')::integer then
                raise exception 'Provider busy' using errcode='PT429';end if;
        end loop;
        insert into app_private.ai_runtime_calls(id,admin_job_id,provider_id,actor_id,environment,budget_class,budget_id,guard_budget_id,
            security_id,guard_security_id,lease_token,deadline_at,reserved_units,unit_definition_id,policy_epoch)
        values(gen_random_uuid(),j.id,j.provider_id,j.actor_id,j.environment,'PROVIDER_TEST',j.budget_id,h.test_budget_id,
            j.security_id,h.security_id,j.lease_token,least(j.lease_until,j.deadline_at),j.reserved_units,j.unit_definition_id,h.policy_epoch)
        returning * into call_row;
        update app_private.ai_admin_jobs set provider_calls=1,usage_known=false where id=j.id;
        perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.authorize',jsonb_build_object('call_id',call_row.id,
            'provider_hash',v.config_sha256,'policy_epoch',h.policy_epoch,'security_id',h.security_id,'budget_id',h.test_budget_id));
        else
            -- Inspection is credential-context access, not an alternate authorization path.
            select * into call_row from app_private.ai_runtime_calls rc where rc.id=(p->>'call_id')::uuid
                and rc.admin_job_id=j.id and rc.ai_run_id is null and rc.budget_class='PROVIDER_TEST'
                and rc.actor_id=j.actor_id and rc.environment=j.environment and rc.lease_token=j.lease_token
                and rc.provider_id=j.provider_id and rc.security_id=j.security_id and rc.budget_id=j.budget_id
                and rc.status='AUTHORIZED' and rc.finished_at is null and rc.deadline_at>now_at
                and rc.deadline_at=least(j.lease_until,j.deadline_at);
            if j.provider_calls<>1 or call_row.id is null then
                raise exception 'Authorized provider call required' using errcode='PT409';end if;
        end if;
        select * into c from app_private.ai_provider_credentials where id=j.credential_id;
        return jsonb_build_object('job',to_jsonb(j),'provider',to_jsonb(v),'credential',to_jsonb(c),'call',to_jsonb(call_row),
            'embedding_registry',(select to_jsonb(m) from app_private.embedding_models m where m.id=v.embedding_space_id),
            'now',now_at,'security',(select jsonb_agg(to_jsonb(s)) from app_private.ai_security_policies s where id in(j.security_id,j.guard_security_id,h.security_id)),
            'budgets',(select jsonb_agg(to_jsonb(bu)) from app_private.ai_budget_policies bu where id in(j.budget_id,j.guard_budget_id,h.test_budget_id)));
    elsif command='FINISH' then
        if j.deadline_at<=now_at then reason:='deadline_expired';end if;
        select * into call_row from app_private.ai_runtime_calls where admin_job_id=j.id and lease_token=j.lease_token;
        result:=p->'result';
        if jsonb_typeof(result) is distinct from 'object' or octet_length(result::text)>8192 or
            exists(select 1 from jsonb_object_keys(result) k where k not in ('outcome','evidence_class','contract','schema_sha256','usage','request_id')) or
            result->>'outcome' not in ('probe_succeeded','synthetic_contract_only','execution_not_authorized','provider_failed','key_unavailable') or
            result->>'contract' is distinct from ('iterprep-provider-probe-v1:'||j.probe_kind) or
            result->>'outcome' is null or result->>'evidence_class' is null or result->>'evidence_class' not in ('LIVE_COMPATIBILITY','SYNTHETIC_CONTRACT') then
            raise exception 'Invalid safe probe result' using errcode='23514';end if;
        if result->>'outcome' in ('probe_succeeded','synthetic_contract_only') and (call_row.id is null or result->>'schema_sha256' is distinct from j.probe_schema_sha256) then
            raise exception 'Unrecorded provider call' using errcode='23514';end if;
        if result->>'outcome'='probe_succeeded' and result->>'evidence_class'<>'LIVE_COMPATIBILITY' then
            raise exception 'Synthetic evidence is not live' using errcode='23514';end if;
        reason:=coalesce(reason,result->>'outcome');
        -- Never accept arbitrary generated text, vectors, headers, error bodies or context.
        if jsonb_typeof(result->'usage') is distinct from 'object' or
            exists(select 1 from jsonb_each(result->'usage') u where u.key not in ('input_tokens','output_tokens','embedding_tokens','usage_known')
                or case when u.key='usage_known' then jsonb_typeof(u.value)<>'boolean'
                    else jsonb_typeof(u.value)<>'number' or u.value::text !~ '^[0-9]{1,18}$' end) or
            (result->>'request_id' is not null and result->>'request_id' !~ '^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$') or
            (result->>'schema_sha256' is not null and result->>'schema_sha256' !~ '^[a-f0-9]{64}$') then
            raise exception 'Unsafe usage or correlation' using errcode='23514';end if;
        update app_private.ai_admin_jobs set status=case when reason='probe_succeeded' then 'SUCCEEDED'
            when reason='deadline_expired' then 'EXPIRED' else 'FAILED' end,finished_at=now_at,result_code=reason,
            result_report=result,usage_data=result->'usage',usage_known=coalesce((result->'usage'->>'usage_known')::boolean,false) where id=j.id;
        if call_row.id is not null then
            update app_private.ai_runtime_calls set status='FINISHED',finished_at=now_at,usage_data=result->'usage',
                usage_known=coalesce((result->'usage'->>'usage_known')::boolean,false) where id=call_row.id;
        end if;
        perform app_private.ai_provider_runtime_audit(j.id,j.actor_id,'provider.finish',jsonb_build_object('reason_code',reason,
            'call_id',call_row.id,'provider_id',j.provider_id,'policy_epoch',(select policy_epoch from app_private.ai_operator_policy_heads where environment=j.environment)));
        return jsonb_build_object('id',j.id,'status',case when reason='probe_succeeded' then 'SUCCEEDED' when reason='deadline_expired' then 'EXPIRED' else 'FAILED' end,'result_code',reason);
    end if;
    raise exception 'Unknown worker command' using errcode='22023';
end $$;

create or replace function app_private.ai_configuration_immutable() returns trigger language plpgsql
set search_path='' as $$
begin
    if tg_op='DELETE' then raise exception 'Immutable history' using errcode='23514'; end if;
    if tg_table_name='ai_provider_credentials' then
        if (to_jsonb(new)-array['state','wrapped_dek','wrap_nonce','kek_version'])
            is distinct from (to_jsonb(old)-array['state','wrapped_dek','wrap_nonce','kek_version'])
            or (new.state<>old.state and not(old.state in ('STAGED','USABLE') and new.state='REVOKED'))
        then raise exception 'Credential transition forbidden' using errcode='23514'; end if;
    elsif tg_table_name='ai_provider_versions' then
        if to_jsonb(new)-'state' is distinct from to_jsonb(old)-'state'
            or (new.state<>old.state and not(old.state in ('DRAFT','VERIFIED') and new.state in ('RETIRED','REVOKED')))
        then raise exception 'Provider transition forbidden' using errcode='23514'; end if;
    elsif tg_table_name='ai_admin_jobs' then
        if (new.upload_verified_at,new.upload_checksum) is distinct from (old.upload_verified_at,old.upload_checksum) then
            if current_user='tn_rag_index_owner' and old.kind='REINDEX' and old.status='QUEUED'
             and old.upload_verified_at is null and new.upload_verified_at is not null and old.attempt_count=0 and old.provider_calls=0
             and (old.build_request->>'new_source')::boolean and new.upload_checksum ~ '^[a-f0-9]{64}$'
             and to_jsonb(new)-array['upload_verified_at','upload_checksum']=to_jsonb(old)-array['upload_verified_at','upload_checksum'] then return new;end if;
            raise exception 'Upload acknowledgment immutable' using errcode='23514';end if;
        if new.kind='PROVIDER_TEST' and new.status='SUCCEEDED' and (old.status<>'RUNNING' or old.provider_calls<>1 or
            new.result_report->>'outcome' is distinct from 'probe_succeeded' or
            new.result_report->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY') then
            raise exception 'Successful probe requires exact authorized live evidence' using errcode='23514';end if;
        if new.probe_kind is distinct from old.probe_kind or new.probe_schema_sha256 is distinct from old.probe_schema_sha256 then
            if current_user='tn_ai_config_owner' and old.probe_kind='AUTO_V1' and old.status='QUEUED' and old.attempt_count=0
                and old.provider_calls=0 and old.probe_schema_sha256 is null and new.probe_schema_sha256 is not null
                and to_jsonb(new)-array['probe_kind','probe_schema_sha256']=to_jsonb(old)-array['probe_kind','probe_schema_sha256'] then return new;end if;
            raise exception 'Probe contract immutable' using errcode='23514';end if;
        if old.status not in ('QUEUED','RUNNING') or new.provider_calls<old.provider_calls or new.attempt_count<old.attempt_count or
            to_jsonb(new)-array['status','finished_at','result_code','lease_token','lease_until','attempt_count','provider_calls','usage_known','result_report','usage_data']
            is distinct from to_jsonb(old)-array['status','finished_at','result_code','lease_token','lease_until','attempt_count','provider_calls','usage_known','result_report','usage_data'] then
            raise exception 'Admin job transition forbidden' using errcode='23514';end if;
    else
        if to_jsonb(new)-'state' is distinct from to_jsonb(old)-'state' or old.state<>'AVAILABLE'
            or new.state<>'REVOKED' then raise exception 'Policy immutable' using errcode='23514'; end if;
    end if;
    return new;
end $$;


create or replace function app_private.ai_validate_test_admission(p jsonb) returns jsonb language plpgsql
security definer set search_path='' as $$
declare v app_private.ai_provider_versions; c app_private.ai_provider_credentials;
    h app_private.ai_operator_policy_heads; b app_private.ai_budget_policies; g app_private.ai_budget_policies;
    s app_private.ai_security_policies; d jsonb; permit jsonb; grant_permit jsonb; pins jsonb;
    now_at timestamptz:=clock_timestamp(); deadline timestamptz; units bigint; seconds integer;
    window_seconds integer; used bigint; calls bigint; n bigint; subject_n bigint; concurrent_n bigint; subject_c bigint;
begin
    if not app_private.has_app_role('admin') then raise exception 'Forbidden' using errcode='42501'; end if;
    perform pg_advisory_xact_lock(247,9);
    perform pg_advisory_xact_lock(247,10);
    now_at:=clock_timestamp(); deadline:=(p->>'deadline_at')::timestamptz;
    seconds:=(p->>'deadline_seconds')::integer; units:=(p->>'reserved_units')::bigint;
    if seconds is null or deadline is null or deadline<=now_at or seconds not between 1 and 300 or
        deadline>now_at+make_interval(secs=>seconds) or units is null or units<1 then
        raise exception 'Invalid proposed deadline or reservation' using errcode='23514'; end if;
    select * into v from app_private.ai_provider_versions where id=(p->>'provider_id')::uuid and environment=p->>'environment';
    select * into c from app_private.ai_provider_credentials where id=v.credential_id;
    select * into h from app_private.ai_operator_policy_heads where environment=p->>'environment';
    if v.id is null or v.state not in ('DRAFT','VERIFIED') or c.state='REVOKED' or
        c.environment<>v.environment or c.purpose<>v.purpose or c.base_url<>v.config->>'base_url' or
        c.provider_key<>v.provider_key then raise exception 'Provider unavailable' using errcode='23514'; end if;
    if h.security_id is null or h.test_budget_id is null then raise exception 'Bootstrap missing' using errcode='23514'; end if;
    for s in select * from app_private.ai_security_policies where id in (v.security_id,h.security_id) loop
        if s.environment<>v.environment or s.state<>'AVAILABLE' or
            (s.body->>'valid_from')::numeric>extract(epoch from now_at) or
            (s.body->>'valid_until')::numeric<extract(epoch from deadline) or
            not(s.body->'allowed_base_urls' ? (v.config->>'base_url')) or
            not(s.body->'allowed_profiles' ? (v.config->>'profile')) or
            exists(select 1 from jsonb_each_text(v.config->'limits') l
                where (s.body->'limits'->>l.key)::numeric < l.value::numeric) then
            raise exception 'Security policy does not cover deadline or scope' using errcode='23514'; end if;
    end loop;
    if not exists(select 1 from app_private.ai_security_policies where id=v.security_id and
        version=(v.config->'security_policy_ref'->>'version')::integer and sha256=v.config->'security_policy_ref'->>'sha256'
        and environment=v.config->'security_policy_ref'->>'environment') then
        raise exception 'Pinned security mismatch' using errcode='23514'; end if;
    select * into b from app_private.ai_budget_policies where id=(p->>'budget_id')::uuid;
    select * into g from app_private.ai_budget_policies where id=h.test_budget_id;
    if b.id is null or g.id is null or b.body->>'unit_definition_id'<>g.body->>'unit_definition_id' then
        raise exception 'Budget unavailable' using errcode='23514'; end if;
    for d in select to_jsonb(b) union all select to_jsonb(g) loop
        if not(d->'body' ?& array['valid_from','valid_until','budget_class','unit_definition_id','max_reservation_units',
            'deadline_seconds','global_units','subject_units','global_concurrent','subject_concurrent','window_seconds','permits']) or
            d->>'environment'<>v.environment or d->>'state'<>'AVAILABLE' or
            d->'body'->>'schema_version' is distinct from '2' or
            d->'body'->>'budget_class' is distinct from 'PROVIDER_TEST' or
            (d->'body'->>'valid_from')::numeric>extract(epoch from now_at) or
            (d->'body'->>'valid_until')::numeric<extract(epoch from deadline) or
            units>(d->'body'->>'max_reservation_units')::bigint or
            seconds>(d->'body'->>'deadline_seconds')::integer then
            raise exception 'Budget does not cover deadline or reservation' using errcode='23514'; end if;
        select value into permit from jsonb_array_elements(d->'body'->'permits') where value->>'id'=p->>'permit_id';
        if permit is null or permit->>'provider_id' is distinct from v.id::text or
            permit->>'candidate_sha256' is distinct from v.config_sha256 or permit->>'model' is distinct from v.config->>'model' or
            permit->>'environment' is distinct from v.environment or permit->>'purpose' is distinct from v.purpose or
            permit->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY' or
            permit->>'unit_definition_id' is distinct from d->'body'->>'unit_definition_id' or
            permit->'actor_scope'->>'kind' is distinct from 'ADMIN_ALLOWLIST_V1' or
            not(permit->'actor_scope'->'actor_ids' ? auth.uid()::text) or
            (permit->>'valid_from')::numeric>extract(epoch from now_at) or
            (permit->>'expires_at')::numeric<extract(epoch from deadline) or
            permit->>'backend_access_approved' is distinct from 'true' or
            permit->>'data_use_approved' is distinct from 'true' then
            raise exception 'Live permit does not cover exact scope and deadline' using errcode='23514'; end if;
        if permit->>'max_calls' is null or permit->>'max_units' is null or permit->>'valid_from' is null
            or permit->>'expires_at' is null or (permit->>'max_calls')::bigint<1 or (permit->>'max_units')::bigint<1 then
            raise exception 'Incomplete permit authorization' using errcode='23514'; end if;
        if grant_permit is not null and grant_permit is distinct from permit then
            raise exception 'Permit definition changed' using errcode='23505'; end if;
        grant_permit:=permit;
    end loop;
    -- Lifetime reservation, not rolling window or current policy ID. Cancellation,
    -- expiry, retry/new job keys and policy replacement never refund this grant.
    select count(*),coalesce(sum(reserved_units),0) into calls,used from app_private.ai_admin_jobs
        where permit_id=(p->>'permit_id')::uuid;
    if calls+1>(grant_permit->>'max_calls')::bigint or used+units>(grant_permit->>'max_units')::bigint then
        raise exception 'Cumulative permit authorization exhausted' using errcode='PT429'; end if;
    window_seconds:=greatest((b.body->>'window_seconds')::integer,(g.body->>'window_seconds')::integer);
    select coalesce(sum(reserved_units) filter(where created_at>now_at-make_interval(secs=>window_seconds)),0),
        coalesce(sum(reserved_units) filter(where actor_id=auth.uid() and created_at>now_at-make_interval(secs=>window_seconds)),0),
        count(*) filter(where status in ('QUEUED','RUNNING') and deadline_at>now_at),
        count(*) filter(where actor_id=auth.uid() and status in ('QUEUED','RUNNING') and deadline_at>now_at)
        into n,subject_n,concurrent_n,subject_c from app_private.ai_admin_jobs where kind='PROVIDER_TEST' and environment=v.environment;
    if n+units>least((b.body->>'global_units')::bigint,(g.body->>'global_units')::bigint) or
        subject_n+units>least((b.body->>'subject_units')::bigint,(g.body->>'subject_units')::bigint) or
        concurrent_n>=least((b.body->>'global_concurrent')::integer,(g.body->>'global_concurrent')::integer) or
        subject_c>=least((b.body->>'subject_concurrent')::integer,(g.body->>'subject_concurrent')::integer) then
        raise exception 'Admin test quota exceeded' using errcode='PT429'; end if;
    pins:=jsonb_build_object('provider_id',v.id,'provider_hash',v.config_sha256,'credential_id',c.id);
    for d in select to_jsonb(sv) from app_private.ai_security_policies sv where id in (v.security_id,h.security_id) loop
        if (d->>'id')::uuid=v.security_id then
            pins:=pins||jsonb_build_object('security',jsonb_build_object('id',d->'id','version',d->'version','sha256',d->'sha256','environment',d->'environment')); end if;
        if (d->>'id')::uuid=h.security_id then
            pins:=pins||jsonb_build_object('security_guard',jsonb_build_object('id',d->'id','version',d->'version','sha256',d->'sha256','environment',d->'environment')); end if;
    end loop;
    pins:=pins||jsonb_build_object('budget',jsonb_build_object('id',b.id,'version',b.version,'sha256',b.sha256,'environment',b.environment),
        'budget_guard',jsonb_build_object('id',g.id,'version',g.version,'sha256',g.sha256,'environment',g.environment));
    if p->'pins' is distinct from pins then raise exception 'Admin job pins mismatch' using errcode='23514'; end if;
    return jsonb_build_object('pins',pins,'deadline_at',deadline,'unit_definition_id',b.body->>'unit_definition_id',
        'credential_id',c.id,'security_id',v.security_id,'guard_security_id',h.security_id,'guard_budget_id',g.id);
end $$;

create or replace function app_private.ai_permit_revision_guard() returns trigger language plpgsql
security definer set search_path='' as $$
declare permit jsonb; previous jsonb;
begin
    -- Legacy rows can be retained/restored as history, never admitted by v2 checks.
    if new.body->>'schema_version'<>'2' then return new; end if;
    perform pg_advisory_xact_lock(247,9);
    perform pg_advisory_xact_lock(247,10);
    if jsonb_typeof(new.body->'permits') is distinct from 'array' or jsonb_array_length(new.body->'permits')>100 then
        raise exception 'Invalid permits' using errcode='23514'; end if;
    if (select count(distinct v->>'id')<>count(*) or count(distinct v->>'authorization_ref')<>count(*)
        from jsonb_array_elements(new.body->'permits') v) then raise exception 'Duplicate permit grants' using errcode='23514'; end if;
    for permit in select value from jsonb_array_elements(new.body->'permits') loop
        if not (permit ?& array['id','provider_id','candidate_sha256','environment','model','purpose','actor_scope',
            'evidence_class','valid_from','expires_at','max_calls','max_units','unit_definition_id','authorization_ref',
            'backend_access_approved','data_use_approved']) or
            permit->>'max_calls' is null or permit->>'max_units' is null or
            permit->>'valid_from' is null or permit->>'expires_at' is null then
            raise exception 'Incomplete permit' using errcode='23514'; end if;
        if permit->>'unit_definition_id' is distinct from new.body->>'unit_definition_id' or
            permit->>'environment' is distinct from new.environment or
            permit->>'evidence_class' is distinct from 'LIVE_COMPATIBILITY' or
            permit->>'candidate_sha256' !~ '^[a-f0-9]{64}$' or
            permit->>'authorization_ref' is null or permit->>'actor_scope' is null or
            (permit->'actor_scope'->>'kind' is null or permit->'actor_scope'->>'kind' not in ('ADMIN_ALLOWLIST_V1','SUBJECT_ALLOWLIST_V1') or
             new.body->>'budget_class'='PROVIDER_TEST' and permit->'actor_scope'->>'kind'<>'ADMIN_ALLOWLIST_V1') or
            jsonb_typeof(permit->'actor_scope'->'actor_ids') is distinct from 'array' or
            jsonb_array_length(permit->'actor_scope'->'actor_ids') not between 1 and 100 or
            (permit->>'max_calls')::bigint<1 or (permit->>'max_units')::bigint<1 or
            (permit->>'expires_at')::bigint <= (permit->>'valid_from')::bigint then
            raise exception 'Invalid permit scope' using errcode='23514'; end if;
        for previous in select old_permit from app_private.ai_budget_policies prior_policy,
            lateral jsonb_array_elements(prior_policy.body->'permits') old_permit
            where ((prior_policy.body->'permits') @> jsonb_build_array(jsonb_build_object('id',permit->>'id')) or
                (prior_policy.environment=new.environment and (prior_policy.body->'permits') @>
                    jsonb_build_array(jsonb_build_object('authorization_ref',permit->>'authorization_ref'))))
            and (old_permit->>'id'=permit->>'id' or
                (prior_policy.environment=new.environment and old_permit->>'authorization_ref'=permit->>'authorization_ref')) loop
            if previous is distinct from permit then
                raise exception 'Permit authorization is immutable across policies' using errcode='23505'; end if;
        end loop;
    end loop;
    return new;
end $$;

create function app_private.rag_config(cid uuid,historical boolean default false) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare cfg app_private.operation_configs;a jsonb;i app_private.rag_indexes;g jsonb;e jsonb;space jsonb;proof app_private.embedding_space_equivalences;budget app_private.ai_budget_policies;
begin
 select * into cfg from app_private.operation_configs where id=cid;a:=cfg.settings->'ai_agent';
 if cfg.status<>'ACTIVE' or a->>'version' is distinct from 'ai-v2' or cfg.ai_rag_index_id is distinct from (a->'index'->>'id')::uuid
  or cfg.ai_generation_provider_id is distinct from (a->'providers'->>'generation')::uuid
  or cfg.ai_embedding_provider_id is distinct from (a->'providers'->>'embedding')::uuid
  or cfg.ai_execution_budget_id is distinct from (a->>'execution_budget_id')::uuid
  or cfg.ai_generation_check_id is distinct from (a->'checks'->>'generation')::uuid or cfg.ai_embedding_check_id is distinct from (a->'checks'->>'embedding')::uuid
  or cfg.ai_embedding_equivalence_id is distinct from (a->>'equivalence_id')::uuid then raise exception 'Managed config mismatch' using errcode='23514';end if;
 select * into i from app_private.rag_indexes where id=cfg.ai_rag_index_id;
 if historical then
  g:=app_private.rag_provider_history(cfg.ai_generation_provider_id,cfg.ai_generation_check_id);
  e:=app_private.rag_provider_history(cfg.ai_embedding_provider_id,cfg.ai_embedding_check_id);
 else
  g:=app_private.rag_provider(cfg.ai_generation_provider_id,cfg.ai_generation_check_id);
  e:=app_private.rag_provider(cfg.ai_embedding_provider_id,cfg.ai_embedding_check_id);
 end if;
 space:=app_private.rag_space(e->>'embedding_space_id');
 if not app_private.rag_index_usable(i.id) or i.sha256 is distinct from a->'index'->>'sha256' or i.version is distinct from (a->'index'->>'version')::integer
  or i.corpus_sha256 is distinct from a->'index'->>'corpus_sha256' or i.space_sha256 is distinct from a->'index'->>'space_sha256'
  or i.embedding_space_id is distinct from a->'index'->>'space_id' or i.environment is distinct from cfg.ai_environment
  or a->>'environment' is distinct from cfg.ai_environment or g->>'environment' is distinct from cfg.ai_environment or e->>'environment' is distinct from cfg.ai_environment
  or g->>'purpose' is distinct from 'GENERATION' or e->>'purpose' is distinct from 'EMBEDDING'
  or g->'config'->>'model' is distinct from a->'policy'->>'generation_model'
  or e->'config'->>'model' is distinct from a->'policy'->>'embedding_model' or e->>'embedding_space_id' is distinct from a->'policy'->>'embedding_id'
  or (e->'config'->>'dimensions')::integer is distinct from (a->'policy'->>'dimensions')::integer
  or a->'policy'->>'purpose'<>'TEST' and i.evidence_class is distinct from 'LIVE_COMPATIBILITY'
  or not app_private.rag_equivalent(i.embedding_space_id,e->>'embedding_space_id',cfg.ai_embedding_equivalence_id,i.environment)
  or i.validation->>'retrieval_policy_sha256' is distinct from app_private.rag_sha(jsonb_build_object(
     'top_k',a->'policy'->'top_k','min_similarity',a->'policy'->'min_similarity','space_sha256',i.space_sha256)) then
  raise exception 'Index scale corpus or retrieval review mismatch' using errcode='23514';end if;
 select * into budget from app_private.ai_budget_policies where id=cfg.ai_execution_budget_id;
 if (not historical and budget.state is distinct from 'AVAILABLE') or budget.environment<>cfg.ai_environment or budget.body->>'budget_class'<>'AI_EXECUTION' then
  raise exception 'Execution budget unavailable' using errcode='23514';end if;
 if cfg.ai_embedding_equivalence_id is not null then select * into proof from app_private.embedding_space_equivalences where id=cfg.ai_embedding_equivalence_id;end if;
 return jsonb_build_object('operation',jsonb_build_object('id',cfg.id,'version',cfg.version,'sha256',app_private.rag_sha(cfg.settings),'environment',cfg.ai_environment),
  'generation',g,'embedding',e,'index',to_jsonb(i)-'manifest','space',space,'budget',to_jsonb(budget),'equivalence',to_jsonb(proof),
  'heads',(select to_jsonb(h) from app_private.ai_operator_policy_heads h where environment=cfg.ai_environment),
  'space_ref',app_private.rag_space_ref(e->>'embedding_space_id',cfg.ai_environment),'generation_binding',app_private.rag_binding(g,cfg.ai_generation_check_id),
  'embedding_binding',app_private.rag_binding(e,cfg.ai_embedding_check_id),'generation_check',a->'checks'->'generation','embedding_check',a->'checks'->'embedding');
end $$;
alter function app_private.rag_config(uuid,boolean) owner to tn_rag_index_owner;
revoke all on function app_private.rag_config(uuid,boolean) from public,anon,authenticated,service_role;

create function app_private.rag_run_scope(r app_private.ai_runs,historical boolean default false) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare cfg jsonb;a jsonb;pin jsonb:=r.provider_execution_pins;expected jsonb;
begin
 if r.provider_execution_pins is null or not app_private.owns_goal(r.goal_id) or not app_private.has_app_role('learner') then raise exception 'Owned managed run required' using errcode='42501';end if;
 cfg:=app_private.rag_config((r.model_config->>'config_id')::uuid,historical);
 select settings->'ai_agent' into a from app_private.operation_configs where id=(r.model_config->>'config_id')::uuid;
 if a is distinct from r.model_config->'policy' or pin->'operation' is distinct from cfg->'operation' or pin->'rag_index' is distinct from a->'index'
  or r.rag_index_id is distinct from (pin->'rag_index'->>'id')::uuid or r.embedding_equivalence_id is distinct from (a->>'equivalence_id')::uuid
  or r.generation_provider_id is distinct from (pin->'generation'->'provider'->>'id')::uuid
  or r.embedding_provider_id is distinct from (pin->'embedding'->'provider'->>'id')::uuid
  or r.provider_budget_id is distinct from (pin->'budget'->>'id')::uuid
  or r.generation_check_id is distinct from (pin->'generation'->>'check_id')::uuid or r.embedding_check_id is distinct from (pin->'embedding'->>'check_id')::uuid
  or pin->>'context_sha256' is distinct from r.request_data->>'context_hash'
  or pin->'generation' is distinct from cfg->'generation_binding' or pin->'embedding' is distinct from cfg->'embedding_binding'
  or pin->'embedding_space' is distinct from cfg->'space_ref'
  or pin->'generation'->'provider'->>'sha256' is distinct from cfg->'generation'->>'config_sha256'
  or pin->'embedding'->'provider'->>'sha256' is distinct from cfg->'embedding'->>'config_sha256'
  or pin->'generation'->>'credential_id' is distinct from cfg->'generation'->>'credential_id'
  or pin->'embedding'->>'credential_id' is distinct from cfg->'embedding'->>'credential_id' then raise exception 'Managed snapshot mismatch' using errcode='23514';end if;
 if (select sha256 from app_private.embedding_space_equivalences where id=r.embedding_equivalence_id) is distinct from pin->'embedding_equivalence'->>'sha256' then
  raise exception 'Equivalence pin mismatch' using errcode='23514';end if;
 return cfg;
end $$;
alter function app_private.rag_run_scope(app_private.ai_runs,boolean) owner to tn_rag_index_owner;
revoke all on function app_private.rag_run_scope(app_private.ai_runs,boolean) from public,anon,authenticated,service_role;

create function app_private.rag_ai_context(r app_private.ai_runs,purpose text) returns jsonb language plpgsql security definer set search_path='' as $$
declare scope jsonb;a jsonb;v jsonb;g jsonb;budget_units integer;pid uuid;gsid uuid;gbid uuid;
begin
 scope:=app_private.rag_run_scope(r);a:=r.model_config->'policy';
 if purpose not in ('GENERATION','EMBEDDING') then raise exception 'Purpose required' using errcode='23514';end if;
 v:=case purpose when 'GENERATION' then scope->'generation' else scope->'embedding' end;
 pid:=(case purpose when 'GENERATION' then a->'permits'->>'generation' else a->'permits'->>'embedding' end)::uuid;
 budget_units:=(r.provider_reservation->>(case purpose when 'GENERATION' then 'generation_units' else 'embedding_units' end))::integer;
 gsid:=(r.provider_reservation->>'guard_security_id')::uuid;gbid:=(r.provider_reservation->>'guard_budget_id')::uuid;
 if budget_units is null or budget_units<1 then raise exception 'Managed reservation missing' using errcode='23514';end if;
 g:=app_private.rag_guards((v->>'id')::uuid,auth.uid(),r.provider_budget_id,gbid,gsid,pid,r.created_at,r.deadline_at,budget_units,'AI_EXECUTION');
 perform app_private.rag_quota(g,auth.uid(),0,'AI_EXECUTION',false);
 return jsonb_build_object('job',to_jsonb(r),'actor',auth.uid(),'class','AI_EXECUTION','provider',v,'guards',g,'space',scope->'space','space_ref',scope->'space_ref','permit_id',pid,
  'budget_id',r.provider_budget_id,'security_id',v->>'security_id','now',clock_timestamp(),
  'embedding_registry',(select to_jsonb(m) from app_private.embedding_models m where id=v->>'embedding_space_id'));
end $$;
alter function app_private.rag_ai_context(app_private.ai_runs,text) owner to tn_rag_index_owner;
revoke all on function app_private.rag_ai_context(app_private.ai_runs,text) from public,anon,authenticated,service_role;

create function app_private.rag_ai(command text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare r app_private.ai_runs;scope jsonb;ctx jsonb;c app_private.ai_runtime_calls;units integer;ordinal integer;now_at timestamptz;v jsonb;
begin
 if current_setting('role',true)<>'tn_agents' or not app_private.has_app_role('learner') then raise exception 'Learner capability required' using errcode='42501';end if;
 if command='HISTORY_CONFIG' then
  -- Expected historical unavailability is a read result, not an aborted caller TX.
  -- Do not normalize database, audit, malformed-state or unknown invariant failures.
  begin return app_private.rag_config((p->>'id')::uuid,true);
  exception when check_violation then return jsonb_build_object('unavailable',true);end;
 elsif command='CONFIG' then return app_private.rag_config((p->>'id')::uuid);end if;
 perform pg_advisory_xact_lock_shared(247,9);perform pg_advisory_xact_lock_shared(247,8);
 perform pg_advisory_xact_lock_shared(247,5);perform pg_advisory_xact_lock_shared(247,1);perform pg_advisory_xact_lock(247,10);
 perform app_private.rag_lock_run((p->>'id')::uuid);
 select * into r from app_private.ai_runs where id=(p->>'id')::uuid and app_private.owns_goal(goal_id);
 now_at:=clock_timestamp();
 if r.id is null or r.status<>'RUNNING' or r.lease_token is distinct from (p->>'lease_token')::uuid or r.lease_until<=now_at or r.deadline_at<=now_at then
  raise exception 'Stale managed lease' using errcode='PT409';end if;
 if command='SETTLE_FAILED' then
  update app_private.ai_runtime_calls set status='FINISHED',finished_at=now_at,usage_known=coalesce((p->'usage'->>'usage_known')::boolean,false),
   usage_data=app_private.rag_usage(coalesce(p->'usage','{"usage_known":false}')) where id=(p->>'call_id')::uuid and ai_run_id=r.id and actor_id=auth.uid()
   and lease_token=r.lease_token and status='AUTHORIZED';
  if not found then raise exception 'Stale call settlement' using errcode='PT409';end if;
  perform app_private.rag_audit(r.id,'rag.call_failed',jsonb_build_object('call_id',p->>'call_id'));return jsonb_build_object('settled',true);
 end if;
 ctx:=app_private.rag_ai_context(r,p->>'purpose');v:=ctx->'provider';
 if command='AUTHORIZE' then
  units:=(r.provider_reservation->>(case p->>'purpose' when 'GENERATION' then 'generation_units' else 'embedding_units' end))::integer;
  select count(*) into ordinal from app_private.ai_runtime_calls where ai_run_id=r.id and provider_id=(v->>'id')::uuid;
  if ordinal>=units or exists(select 1 from app_private.ai_runtime_calls where ai_run_id=r.id and status<>'FINISHED') then
   raise exception 'Managed call limit or unknown invocation' using errcode='23514';end if;
  select count(*) into ordinal from app_private.ai_runtime_calls where ai_run_id=r.id;
  if p->>'evidence_class' is null or p->>'evidence_class' not in ('SYNTHETIC_CONTRACT','LIVE_COMPATIBILITY') then raise exception 'Evidence class required' using errcode='23514';end if;
  if r.model_config->'policy'->'policy'->>'purpose'<>'TEST' and p->>'evidence_class'<>'LIVE_COMPATIBILITY' then
   raise exception 'Synthetic is not operational evidence' using errcode='23514';end if;
  return app_private.rag_authorize_call(ctx||jsonb_build_object('evidence_class',p->>'evidence_class'),ordinal,r.id,null,r.lease_token,least(r.lease_until,r.deadline_at));
 elsif command in ('INSPECT','SETTLE') then
  select * into c from app_private.ai_runtime_calls where id=(p->>'call_id')::uuid and ai_run_id=r.id and actor_id=auth.uid() and environment=v->>'environment'
   and lease_token=r.lease_token and provider_id=(v->>'id')::uuid and budget_id=r.provider_budget_id and status='AUTHORIZED' and deadline_at>now_at;
  if c.id is null then raise exception 'Authorized managed call required' using errcode='PT409';end if;
  if command='INSPECT' then return ctx||jsonb_build_object('call',to_jsonb(c),'credential',
    (select to_jsonb(cr) from app_private.ai_provider_credentials cr where id=(v->>'credential_id')::uuid));end if;
  update app_private.ai_runtime_calls set status='FINISHED',finished_at=now_at,usage_data=app_private.rag_usage(p->'usage'),
   usage_known=coalesce((p->'usage'->>'usage_known')::boolean,false) where id=c.id;
  perform app_private.rag_audit(r.id,'rag.call_settled',jsonb_build_object('call_id',c.id,'purpose',p->>'purpose'));return jsonb_build_object('settled',true);
 end if;
 raise exception 'Unknown managed call command' using errcode='22023';
end $$;
alter function app_private.rag_ai(text,jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_ai(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_ai(text,jsonb) to tn_agents;

create or replace function app_private.ai_run_provider_pin_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare scope jsonb;a jsonb;g jsonb;e jsonb;n integer;
begin
 if tg_op='UPDATE' and (new.provider_execution_pins,new.generation_provider_id,new.embedding_provider_id,new.provider_budget_id,
   new.generation_check_id,new.embedding_check_id,new.rag_index_id,new.embedding_equivalence_id,new.provider_reservation) is distinct from
  (old.provider_execution_pins,old.generation_provider_id,old.embedding_provider_id,old.provider_budget_id,old.generation_check_id,old.embedding_check_id,
   old.rag_index_id,old.embedding_equivalence_id,old.provider_reservation) then raise exception 'Execution pins immutable' using errcode='23514';end if;
 if new.provider_execution_pins is null then
  if new.generation_provider_id is not null or new.embedding_provider_id is not null or new.provider_budget_id is not null or new.generation_check_id is not null
   or new.embedding_check_id is not null or new.rag_index_id is not null or new.embedding_equivalence_id is not null or new.provider_reservation is not null then
   raise exception 'Partial execution pins' using errcode='23514';end if;
 elsif tg_op='INSERT' then
  perform pg_advisory_xact_lock_shared(247,9);perform pg_advisory_xact_lock_shared(247,8);perform pg_advisory_xact_lock(247,10);
  scope:=app_private.rag_run_scope(new);a:=new.model_config->'policy';
  n:=case when new.kind='GENERATE' then 1 else jsonb_array_length(new.request_data->'context'->'skill_order') end;
  if (new.provider_reservation->>'embedding_units')::integer is distinct from n
   or (new.provider_reservation->>'generation_units')::integer is distinct from (a->'policy'->>'max_attempts')::integer
   or (new.provider_reservation->>'total_units')::integer is distinct from n+(a->'policy'->>'max_attempts')::integer
   or new.provider_reservation->>'generation_permit_id' is distinct from a->'permits'->>'generation'
   or new.provider_reservation->>'embedding_permit_id' is distinct from a->'permits'->>'embedding' then raise exception 'Invalid managed reservation' using errcode='23514';end if;
  g:=app_private.rag_ai_context(new,'GENERATION');e:=app_private.rag_ai_context(new,'EMBEDDING');
  perform app_private.rag_quota((g->'guards')||jsonb_build_object('admission_total',(new.provider_reservation->>'total_units')::integer),auth.uid(),(new.provider_reservation->>'generation_units')::integer,'AI_EXECUTION',true);
  perform app_private.rag_quota((e->'guards')||jsonb_build_object('admission_total',(new.provider_reservation->>'total_units')::integer),auth.uid(),n,'AI_EXECUTION',true);
 end if;
 return new;
end $$;
alter function app_private.ai_run_provider_pin_guard() owner to tn_rag_index_owner;
revoke all on function app_private.ai_run_provider_pin_guard() from public,anon,authenticated,service_role;

create function app_private.rag_space_ref(sid text,env text) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',substring(x->>'sha256' from 1 for 32)::uuid,'version',1,'sha256',x->>'sha256','environment',env)
 from (select app_private.rag_space(sid) x) a;
$$;
alter function app_private.rag_space_ref(text,text) owner to tn_rag_index_owner;
revoke all on function app_private.rag_space_ref(text,text) from public,anon,authenticated,service_role;
create function app_private.rag_binding(v jsonb,qid uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('provider',jsonb_build_object('id',v->'id','version',v->'version','sha256',v->'config_sha256','environment',v->'environment'),
  'credential_id',v->'credential_id','security',v->'config'->'security_policy_ref','check_id',qid,'schema_sha256',q.probe_schema_sha256)
 from app_private.ai_admin_jobs q where q.id=qid;
$$;
alter function app_private.rag_binding(jsonb,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_binding(jsonb,uuid) from public,anon,authenticated,service_role;

create function app_private.rag_pin_valid(run_id uuid,pin jsonb) returns boolean language plpgsql stable security definer set search_path='' as $$
declare r app_private.ai_runs;ctx jsonb;
begin
 if current_setting('role',true) not in ('tn_agents','tn_learning') or not app_private.has_app_role('learner') then return false;end if;
 select * into r from app_private.ai_runs where id=run_id and app_private.owns_goal(goal_id);
 if r.id is null then return false;end if;
 ctx:=app_private.rag_run_scope(r,r.status in ('SUCCEEDED','FALLBACK'));
 return coalesce((select pin->>'index_id'=i.id::text and pin->>'index_sha256'=i.sha256 and pin->>'vector_sha256'=e.vector_sha256
  and pin->>'index_space_sha256'=i.space_sha256 and pin->>'source_version_id'=s.id::text and pin->>'text_hash'=c.text_hash
  and pin->>'locator'=c.locator and pin->>'source_checksum'=s.checksum and s.status='ACTIVE' and
  s.processing_meta->'scope'->'framework_ids' ? (r.request_data->'context'->>'framework_id')
  and s.processing_meta->'scope'->'levels' ? (r.request_data->'context'->>'level') and r.request_data->'context'->>'technology'=any(s.technologies)
  and exists(select 1 from app_private.source_skills sk where sk.source_version_id=s.id and r.request_data->'context'->'skills' ? sk.skill_id::text)
  from app_private.rag_chunk_embeddings e join app_private.rag_indexes i on i.id=e.index_id
  join app_private.source_chunks c on c.id=e.chunk_id join app_private.source_versions s on s.id=c.source_version_id
  where e.index_id=r.rag_index_id and e.chunk_id=(pin->>'chunk_id')::uuid),false);
exception when check_violation then return false;
end $$;
alter function app_private.rag_pin_valid(uuid,jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_pin_valid(uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_pin_valid(uuid,jsonb) to tn_agents,tn_learning;

create function app_private.rag_retrieve(run_id uuid,token uuid,skill uuid,query extensions.vector) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare r app_private.ai_runs;scope jsonb;ctx jsonb;p jsonb;result jsonb;
begin
 if current_setting('role',true)<>'tn_agents' or not app_private.has_app_role('learner') then raise exception 'Forbidden' using errcode='42501';end if;
 select * into r from app_private.ai_runs where id=run_id and app_private.owns_goal(goal_id);
 if r.id is null or r.status<>'RUNNING' or r.lease_token is distinct from token or r.lease_until<=clock_timestamp() or r.deadline_at<=clock_timestamp() then
  raise exception 'Stale retrieval lease' using errcode='PT409';end if;
 scope:=app_private.rag_run_scope(r);ctx:=r.request_data->'context';p:=r.model_config->'policy'->'policy';
 if not(ctx->'skills' ? skill::text) or extensions.vector_dims(query)<>(p->>'dimensions')::integer or extensions.vector_norm(query)=0 then
  raise exception 'Retrieval query scope invalid' using errcode='23514';end if;
 select coalesce(jsonb_agg(x),'[]') into result from (
  select c.id as chunk_id,c.source_version_id,c.text_hash,c.locator,c.text_body,s.checksum as source_checksum,s.title,s.origin_uri,s.license_note,
   1-(e.embedding operator(extensions.<=>) query) as similarity,i.id as index_id,i.sha256 as index_sha256,i.space_sha256 as index_space_sha256,
   e.vector_sha256,i.embedding_space_id as embedding_model
  from app_private.rag_chunk_embeddings e join app_private.rag_indexes i on i.id=e.index_id join app_private.source_chunks c on c.id=e.chunk_id
  join app_private.source_versions s on s.id=c.source_version_id join app_private.source_skills sk on sk.source_version_id=s.id
  where i.id=r.rag_index_id and sk.skill_id=skill and s.status='ACTIVE' and ctx->>'technology'=any(s.technologies)
   and s.processing_meta->'scope'->'framework_ids' ? (ctx->>'framework_id') and s.processing_meta->'scope'->'levels' ? (ctx->>'level')
   and 1-(e.embedding operator(extensions.<=>) query)>=(p->>'min_similarity')::double precision
  order by e.embedding operator(extensions.<=>) query,c.id limit (p->>'top_k')::integer
 ) x;
 return result;
end $$;
alter function app_private.rag_retrieve(uuid,uuid,uuid,extensions.vector) owner to tn_rag_index_owner;
revoke all on function app_private.rag_retrieve(uuid,uuid,uuid,extensions.vector) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_retrieve(uuid,uuid,uuid,extensions.vector) to tn_agents;

-- Complete DRAFT bindings are additive; ACTIVE ai-v2 is still blocked until A6.
create or replace function app_private.ai_v2_activation_guard() returns trigger language plpgsql set search_path='' as $$
declare a jsonb:=new.settings->'ai_agent';
begin
 if tg_op='UPDATE' and old.settings->'ai_agent'->>'version'='ai-v2' and
  (to_jsonb(new)-'status' is distinct from to_jsonb(old)-'status' or old.status='RETIRED' and new.status<>old.status) then
  raise exception 'V2 historical revision immutable' using errcode='23514';end if;
 if a->>'version'='ai-v2' then
  if new.ai_environment is distinct from a->>'environment' or new.ai_environment is null
   or new.ai_generation_provider_id is distinct from (a->'providers'->>'generation')::uuid
   or new.ai_embedding_provider_id is distinct from (a->'providers'->>'embedding')::uuid
   or new.ai_execution_budget_id is distinct from (a->>'execution_budget_id')::uuid
   or exists(select 1 from jsonb_object_keys(a->'providers') k where k not in ('generation','embedding')) then
   raise exception 'V2 binding mismatch' using errcode='23514';end if;
  if a->>'runtime_status'='A3_A4_UNAVAILABLE' then
   if exists(select 1 from jsonb_object_keys(a) k where k not in ('version','providers','execution_budget_id','runtime_status','environment')) then
    raise exception 'Legacy draft shape mismatch' using errcode='23514';end if;
  elsif a->>'runtime_status'='A6_REQUIRED' then
   if exists(select 1 from jsonb_object_keys(a) k where k not in ('version','providers','execution_budget_id','runtime_status','environment','policy','checks','permits','index','equivalence_id'))
    or new.ai_rag_index_id is distinct from (a->'index'->>'id')::uuid or new.ai_generation_check_id is distinct from (a->'checks'->>'generation')::uuid
    or new.ai_embedding_check_id is distinct from (a->'checks'->>'embedding')::uuid or new.ai_embedding_equivalence_id is distinct from (a->>'equivalence_id')::uuid
    or a->'policy'->>'version' is distinct from 'ai-v1' then raise exception 'Derived draft shape mismatch' using errcode='23514';end if;
  else raise exception 'Unknown runtime version' using errcode='23514';end if;
  if new.status='ACTIVE' then raise exception 'AI v2 requires A6 live acceptance' using errcode='23514';end if;
 end if;
 return new;
end $$;
create function app_private.rag_policy(kind text,id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if current_setting('role',true) not in ('tn_agents','tn_provider_admin_worker','tn_rag') then raise exception 'Forbidden' using errcode='42501';end if;
 if kind='SECURITY' then select to_jsonb(p) into result from app_private.ai_security_policies p where p.id=$2;
 elsif kind='BUDGET' then select to_jsonb(p) into result from app_private.ai_budget_policies p where p.id=$2;else raise exception 'Invalid registry' using errcode='22023';end if;
 return result;
end $$;
alter function app_private.rag_policy(text,uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_policy(text,uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_policy(text,uuid) to tn_agents,tn_provider_admin_worker,tn_rag;

-- Purpose-specific read interface, not a runtime command or arbitrary policy lookup.
-- Same restricted owner as the private validator; no table/credential/call grants
-- are added to tn_learning. STABLE and the read-only caller TX prohibit writes.
create function app_private.rag_history_config(cid uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare scope jsonb;security_rows jsonb;
begin
 if current_setting('role',true) not in ('tn_agents','tn_learning') or not app_private.has_app_role('learner') then
  raise exception 'Historical reader required' using errcode='42501';end if;
 begin scope:=app_private.rag_config(cid,true);
 exception when check_violation then return jsonb_build_object('unavailable',true);end;
 -- Only the signed security proofs pinned to this exact, currently ACTIVE config.
 select jsonb_agg(jsonb_build_object('id',s.id,'state',s.state,'document',s.document,
  'sha256',s.sha256,'signing_key_id',s.signing_key_id,'signature',s.signature) order by s.id)
  into security_rows from app_private.ai_security_policies s
  where s.id in ((scope->'generation'->>'security_id')::uuid,(scope->'embedding'->>'security_id')::uuid);
 return jsonb_build_object('operation',scope->'operation',
  'generation',jsonb_build_object('security_id',scope->'generation'->'security_id'),
  'embedding',jsonb_build_object('security_id',scope->'embedding'->'security_id'),
  'generation_binding',scope->'generation_binding','embedding_binding',scope->'embedding_binding',
  'space_ref',scope->'space_ref','index',jsonb_build_object('id',scope->'index'->'id',
   'version',scope->'index'->'version','sha256',scope->'index'->'sha256','environment',scope->'index'->'environment',
   'corpus_sha256',scope->'index'->'corpus_sha256','embedding_space_id',scope->'index'->'embedding_space_id',
   'space_sha256',scope->'index'->'space_sha256'),
  'budget',jsonb_build_object('id',scope->'budget'->'id','version',scope->'budget'->'version',
   'sha256',scope->'budget'->'sha256','environment',scope->'budget'->'environment'),
  'equivalence',case when scope->'equivalence'->>'id' is null then 'null'::jsonb else
   jsonb_build_object('id',scope->'equivalence'->'id','version',scope->'equivalence'->'version',
    'sha256',scope->'equivalence'->'sha256','environment',scope->'equivalence'->'environment') end,
  'security_policies',coalesce(security_rows,'[]'::jsonb));
end $$;
alter function app_private.rag_history_config(uuid) owner to tn_rag_index_owner;
revoke all on function app_private.rag_history_config(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_history_config(uuid) to tn_agents,tn_learning;

create function app_private.rag_draft(p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare source app_private.operation_configs;cfg app_private.operation_configs;i app_private.rag_indexes;g jsonb;e jsonb;policy jsonb;a jsonb;version_n integer;
begin
 if current_setting('role',true)<>'tn_operations' or not app_private.has_app_role('admin') then raise exception 'Admin required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(247,9);perform pg_advisory_xact_lock_shared(247,8);
 select * into source from app_private.operation_configs where id=(p->>'source_config_id')::uuid;
 select * into i from app_private.rag_indexes where id=(p->'index'->>'id')::uuid;
 g:=app_private.rag_provider((p->>'generation_provider_id')::uuid,(p->>'generation_check_id')::uuid);
 e:=app_private.rag_provider((p->>'embedding_provider_id')::uuid,(p->>'embedding_check_id')::uuid);
 if g->>'purpose' is distinct from 'GENERATION' or e->>'purpose' is distinct from 'EMBEDDING'
  or g->>'environment' is distinct from p->>'environment' or e->>'environment' is distinct from p->>'environment'
  or source.id is null or not app_private.rag_index_usable(i.id) or i.sha256<>p->'index'->>'sha256'
  or i.corpus_sha256<>p->'index'->>'corpus_sha256' or i.space_sha256<>p->'index'->>'space_sha256'
  or i.environment<>p->>'environment' or not app_private.rag_equivalent(i.embedding_space_id,e->>'embedding_space_id',(p->>'equivalence_id')::uuid,i.environment) then
  raise exception 'Draft index incompatible' using errcode='23514';end if;
 policy:=case when source.settings->'ai_agent'->>'version'='ai-v2' then source.settings->'ai_agent'->'policy' else source.settings->'ai_agent' end;
 policy:=policy||jsonb_build_object('generation_model',g->'config'->>'model','embedding_id',e->>'embedding_space_id','embedding_model',e->'config'->>'model',
  'dimensions',(e->'config'->>'dimensions')::integer);
 a:=jsonb_build_object('version','ai-v2','environment',p->>'environment','runtime_status','A6_REQUIRED',
  'providers',jsonb_build_object('generation',p->>'generation_provider_id','embedding',p->>'embedding_provider_id'),
  'checks',jsonb_build_object('generation',p->>'generation_check_id','embedding',p->>'embedding_check_id'),
  'permits',jsonb_build_object('generation',p->>'generation_permit_id','embedding',p->>'embedding_permit_id'),
  'execution_budget_id',p->>'execution_budget_id','index',p->'index','equivalence_id',p->'equivalence_id','policy',policy);
 select coalesce(max(version),0)+1 into version_n from app_private.operation_configs;
 insert into app_private.operation_configs(version,settings,created_by,ai_environment,ai_generation_provider_id,ai_embedding_provider_id,ai_execution_budget_id,
  ai_source_config_id,ai_rag_index_id,ai_embedding_equivalence_id,ai_generation_check_id,ai_embedding_check_id)
 values(version_n,jsonb_set(source.settings,'{ai_agent}',a),auth.uid(),p->>'environment',(p->>'generation_provider_id')::uuid,(p->>'embedding_provider_id')::uuid,
  (p->>'execution_budget_id')::uuid,source.id,i.id,(p->>'equivalence_id')::uuid,(p->>'generation_check_id')::uuid,(p->>'embedding_check_id')::uuid) returning * into cfg;
 perform app_private.rag_audit(i.id,'rag.operation_draft',jsonb_build_object('config_id',cfg.id,'source_id',source.id,'index_sha256',i.sha256));
 return jsonb_build_object('id',cfg.id,'version',cfg.version,'status','DRAFT','activation_blocker','A6_LIVE_ACCEPTANCE_REQUIRED');
end $$;
alter function app_private.rag_draft(jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_draft(jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_draft(jsonb) to tn_operations;
grant insert on app_private.operation_configs to tn_rag_index_owner;
create policy index_config_insert on app_private.operation_configs for insert to tn_rag_index_owner with check(app_private.has_app_role('admin'));

-- Preserve accepted duplicate/authoring sink behavior and add exact derived-pin validation.
alter function app_private.persist_ai_candidate(uuid) rename to persist_ai_candidate_legacy;
revoke all on function app_private.persist_ai_candidate_legacy(uuid) from public,anon,authenticated,service_role,tn_agents;
create function app_private.persist_ai_candidate(run_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare r app_private.ai_runs;pin jsonb;
begin
 perform pg_advisory_xact_lock_shared(247,8);
 select * into r from app_private.ai_runs where id=run_id;
 if r.provider_execution_pins is not null then
  for pin in select value from jsonb_array_elements(r.result_ref->'sources') loop
   if not app_private.rag_pin_valid(run_id,pin) then raise exception 'Derived source withdrawn' using errcode='23514';end if;
  end loop;
 end if;
 return app_private.persist_ai_candidate_legacy(run_id);
end $$;
-- Preserve the old sink's narrow definer owner and grants; it still owns content persistence.
do $$ declare owner_name text;begin
 select pg_get_userbyid(proowner) into owner_name from pg_proc where oid='app_private.persist_ai_candidate_legacy(uuid)'::regprocedure;
 execute format('alter function app_private.persist_ai_candidate(uuid) owner to %I',owner_name);
 execute format('grant execute on function app_private.rag_pin_valid(uuid,jsonb) to %I',owner_name);
end $$;
revoke all on function app_private.persist_ai_candidate(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.persist_ai_candidate(uuid) to tn_agents;
create function app_private.rag_ingest(p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare prior app_private.request_receipts;sid uuid:=(p->>'source_id')::uuid;mid uuid:=(p->>'media_id')::uuid;sk uuid;body jsonb:=p->'source';res jsonb;
begin
 if current_setting('role',true)<>'tn_rag' or not app_private.has_app_role('expert') then raise exception 'Expert required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(247,9);perform pg_advisory_xact_lock_shared(247,8);perform pg_advisory_xact_lock(247,10);
 select * into prior from app_private.request_receipts where user_id=auth.uid() and operation='rag.ingest.v2' and idempotency_key=(p->>'idempotency_key')::uuid;
 if prior.idempotency_key is not null then
  if prior.request_hash<>p->>'request_hash' then raise exception 'Ingestion replay conflict' using errcode='23505';end if;return prior.response_meta;end if;
 if sid is null or mid is null or (p->>'byte_size')::integer not between 1 and 2000000 or jsonb_array_length(p->'pending_chunks') not between 1 and 128
  or body->>'content_type' not in ('text/plain','text/markdown') or body->>'license_note' is null or body->>'usage_evidence' is null or body->>'origin_uri' is null then raise exception 'Bounded source required' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements_text(body->'framework_ids') x where not exists(select 1 from app_private.frameworks f
  where f.id=x::uuid and f.status='PUBLISHED' and body->'levels' ? f.level and body->'technologies' ? f.technology)) then raise exception 'Source framework scope invalid' using errcode='23514';end if;
 for sk in select value::uuid from jsonb_array_elements_text(body->'skill_ids') loop
  if not exists(select 1 from app_private.framework_skills fs where fs.skill_id=sk and body->'framework_ids' ? fs.framework_id::text) then raise exception 'Source skill scope invalid' using errcode='23514';end if;
 end loop;
 insert into app_private.media_objects(id,owner_id,object_key,content_type,byte_size,checksum,purpose,status)
 values(mid,auth.uid(),'sources/'||auth.uid()::text||'/'||mid::text,body->>'content_type',(p->>'byte_size')::integer,p->>'checksum','SOURCE','PENDING');
 insert into app_private.source_versions(id,version,title,origin_uri,license_note,checksum,created_by,status,technologies,processing_meta)
 values(sid,1,body->>'title',body->>'origin_uri',body->>'license_note',p->>'checksum',auth.uid(),'PROCESSING',
  array(select jsonb_array_elements_text(body->'technologies')),jsonb_build_object('chunking',body->'chunking','usage_evidence',body->>'usage_evidence',
    'scope',jsonb_build_object('framework_ids',body->'framework_ids','levels',body->'levels'),'pending_chunks',p->'pending_chunks',
    'private_media_id',mid));
 for sk in select value::uuid from jsonb_array_elements_text(body->'skill_ids') loop insert into app_private.source_skills values(sid,sk);end loop;
 res:=app_private.rag_catalog_internal('PREVIEW',p->'build'||jsonb_build_object('environment',p->>'environment','new_source',true,'source_ids',jsonb_build_array(sid)));
 res:=app_private.rag_catalog_internal('CREATE',p->'build'||jsonb_build_object('environment',p->>'environment','new_source',true,'source_ids',jsonb_build_array(sid),
  'expected_corpus_sha256',res->>'corpus_sha256','idempotency_key',p->>'idempotency_key','request_hash',p->>'request_hash'));
 res:=res||jsonb_build_object('source_id',sid,'media_id',mid);
 insert into app_private.request_receipts(user_id,operation,idempotency_key,request_hash,resource_id,response_meta)
  values(auth.uid(),'rag.ingest.v2',(p->>'idempotency_key')::uuid,p->>'request_hash',sid,res);
 perform app_private.rag_audit(sid,'rag.ingestion_admitted',jsonb_build_object('job_id',res->>'id','checksum',p->>'checksum'));
 return res;
end $$;
alter function app_private.rag_ingest(jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_ingest(jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_ingest(jsonb) to tn_rag;
-- Row locking uses the existing tn_agents lifecycle capability. The new RAG owner
-- receives only this exact owned-run lock command, never an UPDATE grant on ai_runs.
create function app_private.rag_lock_run(run_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if current_setting('role',true)<>'tn_agents' or not app_private.has_app_role('learner') then raise exception 'Forbidden' using errcode='42501';end if;
 perform id from app_private.ai_runs where id=run_id and app_private.owns_goal(goal_id) for update;
end $$;
revoke all on function app_private.rag_lock_run(uuid) from public,anon,authenticated,service_role;
alter function app_private.rag_lock_run(uuid) owner to tn_agents;
grant execute on function app_private.rag_lock_run(uuid) to tn_rag_index_owner;
create function app_private.rag_ingestion(command text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare j app_private.ai_admin_jobs;src app_private.source_versions;m app_private.media_objects;
begin
 if current_setting('role',true)<>'tn_rag' or not app_private.has_app_role('expert') then raise exception 'Expert ingestion required' using errcode='42501';end if;
 if command<>'STATE' then
  perform pg_advisory_xact_lock_shared(247,9);perform pg_advisory_xact_lock_shared(247,8);perform pg_advisory_xact_lock(247,10);
 end if;
 select * into j from app_private.ai_admin_jobs where id=(p->>'id')::uuid and kind='REINDEX' and actor_id=auth.uid()
  and environment=p->>'environment' and (build_request->>'new_source')::boolean;
 if j.id is null then raise exception 'Owned ingestion required' using errcode='42501';end if;
 if command<>'STATE' then select * into j from app_private.ai_admin_jobs where id=j.id for update;end if;
 select * into src from app_private.source_versions where id=(j.build_request->'source_ids'->>0)::uuid and created_by=auth.uid();
 select * into m from app_private.media_objects where id=(src.processing_meta->>'private_media_id')::uuid and owner_id=auth.uid();
 if src.id is null or m.id is null or m.checksum<>src.checksum then raise exception 'Ingestion identity invalid' using errcode='23514';end if;
 if command='STATE' then return jsonb_build_object('id',j.id,'status',j.status,'source_id',src.id,'source_status',src.status,
  'media_status',m.status,'upload_verified',j.upload_verified_at is not null,'deadline_at',j.deadline_at);end if;
 if command='VERIFY_UPLOAD' and j.upload_verified_at is not null then return jsonb_build_object('verified',true);end if;
 if j.status<>'QUEUED' or j.deadline_at<=clock_timestamp() or j.attempt_count<>0 or j.provider_calls<>0 then
  raise exception 'Ingestion no longer awaiting upload' using errcode='PT409';end if;
 if command='VERIFY_UPLOAD' then
  perform app_private.rag_build_context(j);
  if j.upload_verified_at is not null then return jsonb_build_object('verified',true);end if;
  if p->>'checksum' is distinct from m.checksum or (p->>'byte_size')::bigint is distinct from m.byte_size or m.status<>'PENDING' then
   raise exception 'Upload identity mismatch' using errcode='23514';end if;
  -- Only the server storage-verifier path calls this exact owner-bound capability.
  update app_private.media_objects set status='READY' where id=m.id;
  update app_private.ai_admin_jobs set upload_verified_at=clock_timestamp(),upload_checksum=m.checksum where id=j.id;
  perform app_private.rag_audit(src.id,'rag.upload_verified',jsonb_build_object('job_id',j.id,'checksum',m.checksum));
  return jsonb_build_object('verified',true);
 elsif command='UPLOAD_CONFLICT' then
  update app_private.ai_admin_jobs set status='FAILED',finished_at=clock_timestamp(),result_code='index_invalid' where id=j.id;
  update app_private.rag_indexes set state='FAILED' where id=j.rag_index_id and state='BUILDING';
  perform app_private.rag_fail_ingestion(j);
  perform app_private.rag_audit(src.id,'rag.upload_conflict',jsonb_build_object('job_id',j.id,'reason_code','CHECKSUM_CONFLICT'));
  return jsonb_build_object('status','FAILED');
 end if;
 raise exception 'Unknown ingestion command' using errcode='22023';
end $$;
alter function app_private.rag_ingestion(text,jsonb) owner to tn_rag_index_owner;
revoke all on function app_private.rag_ingestion(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.rag_ingestion(text,jsonb) to tn_rag;

commit;
