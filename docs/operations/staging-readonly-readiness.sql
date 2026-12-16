-- PREPARATION ONLY; run only AFTER approved inventory confirms all required schema.
begin isolation level repeatable read read only;
set local statement_timeout = '10s';
-- No private content, answers, tokens, likelihoods, encrypted credential payloads or learner data.
select status,count(*) as framework_count from app_private.frameworks group by status order by status;
select id,version,scale_key,measurement_mode,status,
 settings ? 'assessment_service' as has_service_policy,
 jsonb_typeof(settings->'framework_scale_links') as scale_links_type
 from app_private.assessment_configs order by version;
select c.id as config_id,c.version as config_version,c.scale_key,
 link->>'framework_id' as linked_framework_id,link->>'framework_version' as linked_version,
 link->>'scale_key' as linked_scale,
 exists(select 1 from app_private.frameworks f where f.id::text=link->>'framework_id'
   and f.version::text=link->>'framework_version' and f.status='PUBLISHED') as published_framework_matches,
 link->>'scale_key'=c.scale_key as scale_matches
 from app_private.assessment_configs c
 cross join lateral jsonb_array_elements(
   case when jsonb_typeof(c.settings->'framework_scale_links')='array'
   then c.settings->'framework_scale_links' else '[]'::jsonb end) link
 where c.status='PUBLISHED';
select data_scope,origin,review_status,validation_status,
 retired_at is not null as retired,count(*) as question_count,
 count(distinct family_key) as family_count
 from app_private.question_versions group by 1,2,3,4,5 order by 1,2,3,4,5;
select q.skill_id,q.level,q.technologies,p.scale_key,p.kind,
 count(distinct q.id) as eligible_shape_questions,count(distinct q.family_key) as families
 from app_private.question_versions q join app_private.question_parameters p on p.question_version_id=q.id
 where q.data_scope='OPERATIONAL' and q.review_status='APPROVED' and q.validation_status='VALID'
 and q.retired_at is null and p.activated_at is not null and p.retired_at is null
 and (q.origin<>'AI' or p.kind='CALIBRATED')
 group by 1,2,3,4,5 order by 1,2,4,5;
-- Counts above are only shape diagnostics, NOT the full server eligibility/coverage gate.
select id,version,status,settings->'ai_agent'->>'version' as ai_policy_version,
 settings ? 'learning_service' as has_learning_policy,
 settings ? 'source_ingestion' as has_ingestion_policy
 from app_private.operation_configs order by version;
select status,count(*) as sources from app_private.source_versions group by status order by status;
select state,count(*) as indexes from app_private.rag_indexes group by state order by state;
select id,provider,model_name,dimensions from app_private.embedding_models order by id;
select environment,purpose,state,count(*) as provider_versions
 from app_private.ai_provider_versions group by 1,2,3 order by 1,2,3;
rollback;
