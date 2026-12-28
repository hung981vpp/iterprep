import assert from 'node:assert/strict';
import { readFile, readdir } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import { PGlite } from '@electric-sql/pglite';
import { vector } from '@electric-sql/pglite-pgvector';

const alice='00000000-0000-4000-8000-000000000001';
const bob='00000000-0000-4000-8000-000000000002';
const expert='00000000-0000-4000-8000-000000000003';
let db, skill, framework, goal, config, question, parameter, source, chunk, assessment, item;
const options=[{id:'A',text:'One'},{id:'B',text:'Two'}];
const hash='a'.repeat(64);

test('A6.1 proofs are RLS protected and guarded commands do not grant runtime/learner promotion', async()=>{
  const table=(await db.query("select relrowsecurity from pg_class where oid='app_private.ai_provider_verifications'::regclass")).rows[0];
  assert.equal(table.relrowsecurity,true);
  for(const capability of ['anon','authenticated','service_role','tn_learning','tn_agents','tn_provider_admin_worker','tn_operations']) {
    assert.equal((await db.query("select has_table_privilege($1,'app_private.ai_provider_verifications','INSERT') as allowed",[capability])).rows[0].allowed,false);
  }
  for(const capability of ['anon','authenticated','service_role','tn_learning','tn_agents','tn_provider_admin_worker']) {
    assert.equal((await db.query("select has_function_privilege($1,'app_private.ai_verify_provider(jsonb)','EXECUTE') as allowed",[capability])).rows[0].allowed,false);
    assert.equal((await db.query("select has_function_privilege($1,'app_private.ai_activate_operation(jsonb)','EXECUTE') as allowed",[capability])).rows[0].allowed,false);
  }
  await role('tn_operations',alice,async()=>{
    await fails("select app_private.ai_verify_provider('{}')",[],'42501');
    await fails("select app_private.ai_activate_operation('{}')",[],'42501');
  });
});
test('connection setup state and commands stay restricted to their module roles',async()=>{
  const table=(await db.query("select relrowsecurity,relforcerowsecurity from pg_class where oid='app_private.ai_connection_setups'::regclass")).rows[0];
  assert.deepEqual(table,{relrowsecurity:true,relforcerowsecurity:true});
  const roles=['anon','authenticated','service_role','tn_learning','tn_agents','tn_provider_admin_worker','tn_operations','tn_ai_policy_operator'];
  for(const capability of roles) {
    for(const privilege of ['SELECT','INSERT','UPDATE','DELETE']) {
      assert.equal((await db.query("select has_table_privilege($1,'app_private.ai_connection_setups',$2) as allowed",[capability,privilege])).rows[0].allowed,false);
    }
    assert.equal((await db.query("select has_function_privilege($1,'app_private.ai_connection_setup(text,jsonb)','EXECUTE') as allowed",[capability])).rows[0].allowed,['tn_operations','tn_ai_policy_operator'].includes(capability));
    assert.equal((await db.query("select has_function_privilege($1,'app_private.ai_claim_connection_probe(uuid,text,integer)','EXECUTE') as allowed",[capability])).rows[0].allowed,capability==='tn_provider_admin_worker');
  }
  await role('tn_operations',alice,async()=>{
    await fails("select app_private.ai_connection_setup('START','{}')",[],'42501');
  });
});
const settings={method:'fixture-only',grid:[-1,0,1],prior:[0.25,0.5,0.25],thresholds:{},weights:{info:1},
  exclusions:{},policy_version:'fixture-only',min_items:1,max_items:3,approved_by:expert};
async function scalar(sql,params=[]) { return (await db.query(sql,params)).rows[0].id; }
async function insertAssessment(forGoal=goal) {
  return scalar(`insert into app_private.assessments(goal_id,config_id,mode,scope_snapshot,expires_at)
    values($1,$2,'INITIAL',$3,now()+interval '1 hour') returning id`,[forGoal,config, {target_scale_link:settings.framework_scale_links[0]}]);
}
async function role(name,user,run) {
  await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user??'']);
  await db.exec(`set role ${name}`);
  try { return await run(); } finally { await db.exec('reset role'); await db.query("select set_config('request.jwt.claim.sub','',false)"); }
}
async function fails(sql,params=[],code) {
  await assert.rejects(db.query(sql,params),e=>!code||e.code===code);
}

before(async()=>{
  db=await PGlite.create({extensions:{vector}});
  await db.exec(`create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth; create table auth.users(id uuid primary key,raw_user_meta_data jsonb default '{}');
    create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    grant usage on schema auth to anon,authenticated;`);
  for(const file of (await readdir(new URL('../migrations/',import.meta.url))).filter(n=>n.endsWith('.sql')).sort()) {
    try { await db.exec(await readFile(new URL(`../migrations/${file}`,import.meta.url),'utf8')); }
    catch(e) { throw new Error(`${file}: ${e.message}`,{cause:e}); }
  }
  // Match hosted Supabase: custom module roles do not inherit USAGE on the managed Auth schema.
  await db.exec('revoke usage on schema auth from tn_identity,tn_content,tn_assessment,tn_learning,tn_agents,tn_rag,tn_operations');
  for(const user of [alice,bob,expert]) await db.query('insert into auth.users(id) values($1)',[user]);
  await db.query("insert into app_private.user_roles(user_id,role_code) values($1,'expert'),($1,'admin')",[expert]);
  await db.exec("insert into app_private.technologies(code,name) values('python','Python')");
  skill=await scalar("insert into app_private.skills(code,name) values('sql','SQL') returning id");
  framework=await scalar(`insert into app_private.frameworks(career_role_id,level,technology,version,created_by)
    select id,'INTERN','python',1,$1 from app_private.career_roles where code='backend_developer' returning id`,[expert]);
  await db.query('insert into app_private.framework_skills values($1,$2,1,0,true)',[framework,skill]);
  await db.query("update app_private.frameworks set status='PUBLISHED',published_at=now(),approved_by=$2,approval_note='fixture-only' where id=$1",[framework,expert]);
  goal=await scalar('insert into app_private.learner_goals(user_id,framework_id) values($1,$2) returning id',[alice,framework]);
  settings.framework_scale_links=[{framework_id:framework,framework_version:1,link_version:1,scale_key:'test-scale',evidence_ref:'SYNTHETIC test fixture only'}];
  config=await scalar(`insert into app_private.assessment_configs(version,algorithm_version,scale_key,measurement_mode,settings,created_by)
    values(1,'fixture-only','test-scale','CALIBRATED',$1,$2) returning id`,[settings,expert]);
  await db.query("update app_private.assessment_configs set status='PUBLISHED' where id=$1",[config]);
  source=await scalar(`insert into app_private.source_versions(version,title,origin_uri,license_note,checksum,created_by)
    values(1,'Fixture source','https://example.test','Test only',$1,$2) returning id`,[hash,expert]);
  await db.exec("insert into app_private.embedding_models(id,provider,model_name,dimensions) values('fixture-3d','test','fixture',3)");
  chunk=await scalar(`insert into app_private.source_chunks(source_version_id,ordinal,text_body,locator,text_hash,embedding_model,embedding)
    values($1,0,'Fixture text','p1',$2,'fixture-3d','[1,0,0]') returning id`,[source,hash]);
  await db.query("update app_private.source_versions set status='ACTIVE',activated_at=now() where id=$1",[source]);
  question=await scalar(`insert into app_private.question_versions(version,family_key,skill_id,level,technologies,kind,origin,stem,options,correct_option,explanation,content_hash,validation_status,review_status,created_by)
    values(1,gen_random_uuid(),$1,'INTERN',array['python'],'SINGLE_CHOICE','EXPERT','Fixture question',$2,'A','Fixture explanation',$3,'DRAFT','DRAFT',$4) returning id`,[skill,options,hash,expert]);
  await db.query("insert into app_private.question_sources(question_version_id,chunk_id) values($1,$2)",[question,chunk]);
  await db.query("update app_private.question_versions set review_status='IN_REVIEW' where id=$1",[question]);
  await db.query(`insert into app_private.question_reviews(question_version_id,reviewer_id,decision,reason,question_revision,rubric)
    values($1,$2,'APPROVE','fixture-only',2,'{"key_confirmed":true,"source_checked":true,"family_checked":true}')`,[question,expert]);
  parameter=await scalar(`insert into app_private.question_parameters(question_version_id,version,scale_key,b,kind,evidence_ref,activated_at)
    values($1,1,'test-scale',0,'CALIBRATED','fixture-only',now()) returning id`,[question]);
});
after(async()=>{if(db)await db.close();});

test('all business tables migrate with real pgvector and RLS',async()=>{
  const tables=(await db.query("select tablename,rowsecurity from pg_tables where schemaname='app_private'")).rows;
  assert.equal(tables.length,52); // Includes private exploratory, connection setup and chat receipts.
  for (const name of ['ai_provider_versions','ai_provider_credentials','ai_admin_jobs',
    'ai_security_policies','ai_budget_policies','ai_operator_policy_heads','ai_runtime_calls',
    'mobile_login_receipts','ai_connection_setups','assistant_chat_requests']) {
    assert.ok(tables.some(t=>t.tablename===name && t.rowsecurity));
  }
  assert.ok(tables.some(t=>t.tablename==='source_ingestion_reservations'));
  assert.ok(tables.every(t=>t.rowsecurity));
  for(const r of ['tn_identity','tn_content','tn_assessment','tn_learning','tn_agents','tn_rag','tn_operations']) {
    const row=(await db.query('select rolcanlogin,rolbypassrls,rolsuper from pg_roles where rolname=$1',[r])).rows[0];
    assert.deepEqual(row,{rolcanlogin:false,rolbypassrls:false,rolsuper:false});
  }
});
test('framework cannot be edited after publication',async()=>{
  await fails('update app_private.framework_skills set weight=2 where framework_id=$1',[framework],'23514');
  await fails("update app_private.frameworks set technology='other' where id=$1",[framework],'23514');
  await fails("update app_private.assessment_configs set settings='{}' where id=$1",[config],'23514');
});
test('one current goal per learner and ownership cannot change',async()=>{
  await fails('update app_private.learner_goals set user_id=$1 where id=$2',[bob,goal],'23514');
});
test('prerequisite graph rejects cycles and self edges',async()=>{
  const other=await scalar("insert into app_private.skills(code,name) values('http','HTTP') returning id");
  await db.query('insert into app_private.skill_prerequisites values($1,$2)',[skill,other]);
  await fails('insert into app_private.skill_prerequisites values($1,$2)',[other,skill],'23514');
  await fails('insert into app_private.skill_prerequisites values($1,$1)',[skill],'23514');
});
test('embedding vectors must match registered dimensions and have nonzero norm',async()=>{
  const draft=await scalar(`insert into app_private.source_versions(version,title,origin_uri,license_note,checksum,created_by)
    values(1,'Draft','https://example.test','Test',$1,$2) returning id`,[hash,expert]);
  await fails(`insert into app_private.source_chunks(source_version_id,ordinal,text_body,locator,text_hash,embedding_model,embedding)
    values($1,0,'Text','p1',$2,'fixture-3d','[1,0]')`,[draft,hash],'23514');
  await fails(`insert into app_private.source_chunks(source_version_id,ordinal,text_body,locator,text_hash,embedding_model,embedding)
    values($1,0,'Text','p1',$2,'fixture-3d','[0,0,0]')`,[draft,hash],'23514');
  await fails("update app_private.embedding_models set dimensions=4 where id='fixture-3d'",[],'23514');
});
test('R2 stores private object keys, never temporary URLs',async()=>{
  await fails(`insert into app_private.media_objects(owner_id,object_key,content_type,byte_size,purpose)
    values($1,'https://bucket.example/a?signature=x','text/plain',1,'SOURCE')`,[expert],'23514');
  await fails(`insert into app_private.media_objects(owner_id,object_key,content_type,byte_size,purpose,visibility)
    values($1,'source/a','text/plain',1,'SOURCE','PUBLIC')`,[expert],'23514');
});
test('assessment candidates pin exact question and parameter',async()=>{
  assessment=await insertAssessment();
  await db.query(`insert into app_private.assessment_candidates select $1,id,$2,family_key from app_private.question_versions where id=$3`,[assessment,parameter,question]);
  await fails(`insert into app_private.assessment_candidates values($1,gen_random_uuid(),$2,gen_random_uuid())`,[assessment,parameter]);
  await fails(`insert into app_private.assessments(goal_id,config_id,mode,scope_snapshot,expires_at)
    values($1,$2,'INITIAL','{}',now()+interval '1 hour')`,[goal,config],'23505');
});
test('issuing assessment item atomically records exposure and validates option permutation',async()=>{
  await fails(`insert into app_private.assessment_items(assessment_id,question_version_id,slot_no,option_order)
    values($1,$2,1,'["A","A"]')`,[assessment,question],'23514');
  item=await scalar(`insert into app_private.assessment_items(assessment_id,question_version_id,slot_no,option_order)
    values($1,$2,1,'["B","A"]') returning id`,[assessment,question]);
  const rows=(await db.query('select user_id,kind,context_id from app_private.question_exposures where context_id=$1',[item])).rows;
  assert.deepEqual(rows,[{user_id:alice,kind:'ASSESSMENT',context_id:item}]);
});
test('answer scoring is validated and cannot be changed after terminal answer',async()=>{
  await fails(`update app_private.assessment_items set state='ANSWERED',selected_option='B',is_correct=true,answered_at=now() where id=$1`,[item],'23514');
  await db.query(`update app_private.assessment_items set state='ANSWERED',selected_option='A',is_correct=true,answered_at=now() where id=$1`,[item]);
  await fails(`update app_private.assessment_items set selected_option='B',is_correct=false where id=$1`,[item],'23514');
});
test('completed session and all immutable results must commit together',async()=>{
  await db.query(`insert into app_private.assessment_skill_states(assessment_id,skill_id,log_weights,answered_count)
    values($1,$2,'[-1,-0.5,-1]',1)`,[assessment,skill]);
  await fails(`update app_private.assessments set status='COMPLETED',finished_at=now(),stop_reason='fixture' where id=$1`,[assessment],'23514');
  await db.transaction(async tx=>{
    await tx.query(`update app_private.assessments set status='COMPLETED',finished_at=now(),stop_reason='fixture' where id=$1`,[assessment]);
    await tx.query(`insert into app_private.skill_results(assessment_id,skill_id,theta_hat,posterior_sd,evidence_count,target_theta,status,parameter_kind,scale_key)
      values($1,$2,0,1,1,0,'INSUFFICIENT','CALIBRATED','test-scale')`,[assessment,skill]);
  });
  await fails('update app_private.skill_results set theta_hat=5 where assessment_id=$1',[assessment],'23514');
});
test('runtime RLS isolates learner rows and blocks AI/Learning result writes',async()=>{
  await role('tn_learning',alice,async()=>{
    assert.equal((await db.query('select id from app_private.learner_goals')).rows.length,1);
    assert.equal((await db.query('select * from app_private.skill_results')).rows.length,1);
    await fails('update app_private.skill_results set theta_hat=5',[],'42501');
  });
  await role('tn_learning',bob,async()=>{
    assert.equal((await db.query('select * from app_private.skill_results')).rows.length,0);
    assert.equal((await db.query('select id from app_private.learner_goals')).rows.length,0);
  });
  await role('tn_agents',alice,async()=>{await fails('insert into app_private.skill_results default values',[],'42501');});
  await role('tn_content',expert,async()=>{await fails('select * from app_private.skill_results',[],'42501');});
});
test('locked account immediately loses runtime access with same identity context',async()=>{
  await db.query("update public.profiles set account_status='LOCKED' where id=$1",[alice]);
  try {await role('tn_learning',alice,async()=>{assert.equal((await db.query('select * from app_private.learner_goals')).rows.length,0);});}
  finally {await db.query("update public.profiles set account_status='ACTIVE' where id=$1",[alice]);}
});
test('audit and receipts are append-only and unique',async()=>{
  const id=await scalar(`insert into app_private.audit_events(actor_user_id,action,entity_type,entity_id,outcome)
    values($1,'fixture','goal',$2,'ok') returning id`,[alice,goal]);
  await fails('delete from app_private.audit_events where id=$1',[id],'23514');
  await db.query(`insert into app_private.request_receipts(user_id,operation,idempotency_key,request_hash,response_meta)
    values($1,'answer',$2,$3,'{}')`,[alice,item,hash]);
  await fails(`insert into app_private.request_receipts(user_id,operation,idempotency_key,request_hash,response_meta)
    values($1,'answer',$2,$3,'{}')`,[alice,item,hash],'23505');
});

test('runtime roles can create goal, assessment, answer and publish results under RLS',async()=>{
  let bg, ba, bi;
  await role('tn_learning',bob,async()=>{
    bg=await scalar('insert into app_private.learner_goals(user_id,framework_id) values($1,$2) returning id',[bob,framework]);
  });
  await role('tn_assessment',bob,async()=>{
    ba=await insertAssessment(bg);
    await db.query(`insert into app_private.assessment_candidates select $1,id,$2,family_key from app_private.question_versions where id=$3`,[ba,parameter,question]);
    bi=await scalar(`insert into app_private.assessment_items(assessment_id,question_version_id,slot_no,option_order)
      values($1,$2,1,'["A","B"]') returning id`,[ba,question]);
    await db.query(`update app_private.assessment_items set state='ANSWERED',selected_option='B',is_correct=false,answered_at=now() where id=$1`,[bi]);
    await db.query(`insert into app_private.assessment_skill_states(assessment_id,skill_id,log_weights,answered_count)
      values($1,$2,'[-1,-1,-1]',1)`,[ba,skill]);
    await db.transaction(async tx=>{
      await tx.query(`update app_private.assessments set status='COMPLETED',finished_at=now(),stop_reason='test' where id=$1`,[ba]);
      await tx.query(`insert into app_private.skill_results(assessment_id,skill_id,theta_hat,posterior_sd,evidence_count,target_theta,status,parameter_kind,scale_key)
        values($1,$2,0,1,1,0,'INSUFFICIENT','CALIBRATED','test-scale')`,[ba,skill]);
    });
  });
});

test('expert can create and retire versioned content with runtime permissions',async()=>{
  await role('tn_content',expert,async()=>{
    const f=await scalar(`insert into app_private.frameworks(career_role_id,level,technology,version,created_by)
      select id,'FRESHER','python',1,$1 from app_private.career_roles where code='backend_developer' returning id`,[expert]);
    await db.query('insert into app_private.framework_skills values($1,$2,1,0,true)',[f,skill]);
    await db.query("update app_private.frameworks set status='PUBLISHED',published_at=now(),approved_by=$2,approval_note='fixture-only' where id=$1",[f,expert]);
    await db.query("update app_private.frameworks set status='RETIRED' where id=$1",[f]);
    await db.query('update app_private.question_versions set retired_at=now() where id=$1',[question]);
    await db.query('update app_private.question_parameters set retired_at=now() where id=$1',[parameter]);
  });
});

test('last admin cannot be revoked or locked and role changes generate audit',async()=>{
  await fails("delete from app_private.user_roles where user_id=$1 and role_code='admin'",[expert],'23514');
  await fails("update public.profiles set account_status='LOCKED' where id=$1",[expert],'23514');
  const rows=(await db.query("select * from app_private.audit_events where action='user_roles.insert' and entity_id=$1",[expert])).rows;
  assert.ok(rows.length>=2);
});

test('public and service roles have zero access to all private tables and helpers',async()=>{
  const tables=(await db.query("select tablename from pg_tables where schemaname='app_private'")).rows;
  for(const r of ['anon','authenticated','service_role']) {
    await role(r,alice,async()=>{
      for(const t of tables) await fails(`select * from app_private.${t.tablename}`,[],'42501');
      await fails("select app_private.has_app_role('admin')",[],'42501');
    });
  }
});

test('learning task and practice run through runtime role without updating assessment results',async()=>{
  await role('tn_learning',alice,async()=>{
    const plan=await scalar(`insert into app_private.learning_plans(goal_id,based_on_assessment_id,version,summary)
      values($1,$2,1,'Fixture learning plan') returning id`,[goal,assessment]);
    const task=await scalar(`insert into app_private.learning_tasks(plan_id,skill_id,position,task_type,title,reason,criteria)
      values($1,$2,1,'STUDY','Study','Fixture','{}') returning id`,[plan,skill]);
    await db.query("update app_private.learning_plans set status='ACTIVE',confirmed_at=now() where id=$1",[plan]);
    await fails('update app_private.learning_tasks set position=2 where id=$1',[task],'23514');
    await db.query("update app_private.learning_tasks set status='COMPLETED',completed_at=now() where id=$1",[task]);
  });
});

test('AI job requires approved budget policy, reserves atomically and rejects expired lease completion',async()=>{
  await role('tn_agents',alice,async()=>{
    await fails(`insert into app_private.ai_runs(goal_id,kind,request_data,model_config,reserved_budget,deadline_at)
      values($1,'PLAN','{}','{}',1,now()+interval '1 hour')`,[goal],'23514');
  });
  await db.query(`insert into app_private.operation_configs(version,status,settings,created_by)
    values(1,'ACTIVE',$1,$2)`,[{policy_version:'fixture',timeouts:{},budgets:{per_user:1,global:2},retention:{},models:{}},expert]);
  let run;
  await role('tn_agents',alice,async()=>{
    run=await scalar(`insert into app_private.ai_runs(goal_id,kind,request_data,model_config,reserved_budget,deadline_at)
      values($1,'PLAN','{}','{}',1,now()+interval '1 hour') returning id`,[goal]);
    await fails(`insert into app_private.ai_runs(goal_id,kind,request_data,model_config,reserved_budget,deadline_at)
      values($1,'PLAN','{}','{}',1,now()+interval '1 hour')`,[goal],'23514');
    await db.query("update app_private.ai_runs set status='RUNNING',lease_token=gen_random_uuid(),lease_until=now()-interval '1 minute' where id=$1",[run]);
    await fails("update app_private.ai_runs set status='SUCCEEDED',finished_at=now(),result_ref='{}' where id=$1",[run],'23514');
    await db.query("update app_private.ai_runs set status='FAILED',finished_at=now(),error_code='LEASE_EXPIRED' where id=$1",[run]);
    await fails("update app_private.ai_runs set error_code='other' where id=$1",[run],'23514');
  });
});

test('published source cannot be rewritten or deleted',async()=>{
  await fails('delete from app_private.source_chunks where id=$1',[chunk],'23514');
  await fails("update app_private.source_versions set license_note='Changed' where id=$1",[source],'23514');
  await fails('update app_private.source_chunks set text_body=$1 where id=$2',['Changed',chunk],'23514');
});

test('complete database verification reports no exposed private data or forbidden result writers',async()=>{
  const sql=await readFile(new URL('../verification/full-schema.sql',import.meta.url),'utf8');
  const result=(await db.exec(sql))[0].rows[0].database_check;
  assert.equal(result.tables.length,52);
  assert.equal(result.public_profiles_rls,true);
  assert.equal(result.runtime_roles.length,7);
  assert.equal(result.public_private_schema_access,false);
  assert.equal(result.forbidden_result_writers,false);
  assert.equal(result.unprotected_private_tables,0);
  assert.equal(result.unindexed_foreign_keys,0);
  assert.equal(result.client_callable_private_functions,0);
  assert.ok(result.vector_extension);
});

test('hosted rollback smoke script leaves no fixture identities or role memberships',async()=>{
  const beforeUsers=(await db.query('select count(*)::int as n from auth.users')).rows[0].n;
  const beforeGrants=(await db.query('select count(*)::int as n from pg_auth_members')).rows[0].n;
  const sql=await readFile(new URL('../verification/runtime-rollback.sql',import.meta.url),'utf8');
  const results=await db.exec(sql);
  assert.ok(results.some(r=>r.rows.some(row=>row.runtime_smoke==='hosted_auth_trigger_identity_update_rls_and_result_permissions_passed')));
  assert.equal((await db.query('select count(*)::int as n from auth.users')).rows[0].n,beforeUsers);
  assert.equal((await db.query('select count(*)::int as n from pg_auth_members')).rows[0].n,beforeGrants);
});

test('Identity backend can detect locked account without exposing it to client',async()=>{
  await db.query("update public.profiles set account_status='LOCKED' where id=$1",[alice]);
  try {
    await role('tn_identity',alice,async()=>{
      const rows=(await db.query('select id,account_status from public.profiles')).rows;
      assert.deepEqual(rows,[{id:alice,account_status:'LOCKED'}]);
      assert.equal((await db.query('select * from app_private.user_roles')).rows.length,0);
      assert.equal((await db.query('update public.profiles set display_name=$1 where id=$2 returning id',['Hidden change',alice])).rows.length,0);
    });
    await role('authenticated',alice,async()=>{ assert.equal((await db.query('select id from public.profiles')).rows.length,0); });
  } finally { await db.query("update public.profiles set account_status='ACTIVE' where id=$1",[alice]); }
});

test('Identity login has exactly one SET capability and no inherited module privilege',async()=>{
  const membership=(await db.query(`select r.rolname,m.admin_option,m.inherit_option,m.set_option
    from pg_auth_members m join pg_roles r on r.oid=m.roleid
    join pg_roles member on member.oid=m.member where member.rolname='tn_identity_api'`)).rows;
  assert.deepEqual(membership,[{rolname:'tn_identity',admin_option:false,inherit_option:false,set_option:true}]);
});

test('Learning API login has only its own SET capability and no inherited privileges',async()=>{
  const membership=(await db.query(`select r.rolname,m.admin_option,m.inherit_option,m.set_option
    from pg_auth_members m join pg_roles r on r.oid=m.roleid
    join pg_roles member on member.oid=m.member where member.rolname='tn_learning_api'`)).rows;
  assert.deepEqual(membership,[{rolname:'tn_learning',admin_option:false,inherit_option:false,set_option:true}]);
  assert.equal((await db.query("select has_schema_privilege('tn_learning_api','app_private','usage') as allowed")).rows[0].allowed,false);
});

test('Content authoring rollback verifies approval/freeze/RLS and leaves no fixtures or SET grants',async()=>{
  const before=(await db.query('select count(*)::int as n from auth.users')).rows[0].n;
  const grants=(await db.query('select count(*)::int as n from pg_auth_members')).rows[0].n;
  const results=await db.exec(await readFile(new URL('../verification/content-rollback.sql',import.meta.url),'utf8'));
  assert.ok(results.some(r=>r.rows.some(row=>row.content_smoke==='content_authoring_publication_freeze_and_locked_rls_passed')));
  assert.equal((await db.query('select count(*)::int as n from auth.users')).rows[0].n,before);
  assert.equal((await db.query('select count(*)::int as n from pg_auth_members')).rows[0].n,grants);
  const memberships=(await db.query(`select r.rolname,m.admin_option,m.inherit_option,m.set_option
    from pg_auth_members m join pg_roles r on r.oid=m.roleid
    join pg_roles member on member.oid=m.member where member.rolname='tn_content_api'`)).rows;
  assert.deepEqual(memberships,[{rolname:'tn_content',admin_option:false,inherit_option:false,set_option:true}]);
});


test('external AI research remains unassessable even with a calibrated fixture parameter',async()=>{
  const batch=await scalar(`insert into app_private.question_import_batches
    (package_name,package_version,artifact_sha256,data_class,provenance,created_by)
    values('fixture-only','0.3',$1,'AI_AUTHORED_CANDIDATE','{"fixture_only":true}',$2) returning id`,[hash,expert]);
  const q=await scalar(`insert into app_private.question_versions
    (version,family_key,skill_id,level,technologies,kind,origin,stem,options,correct_option,
     explanation,content_hash,created_by,external_batch_id,data_scope)
    values(1,gen_random_uuid(),$1,'FRESHER',array['python'],'SINGLE_CHOICE','AI',
     'Fixture only external question',$2,'A','Fixture only',$3,$4,$5,'RESEARCH') returning id`,[skill,options,hash,expert,batch]);
  await db.query(`insert into app_private.question_sources(question_version_id,reference_url,title,license_note)
    values($1,'https://example.invalid/fixture','Fixture source','Fixture only')`,[q]);
  await db.query("update app_private.question_versions set review_status='IN_REVIEW' where id=$1",[q]);
  await db.query(`insert into app_private.question_reviews
    (question_version_id,reviewer_id,decision,reason,question_revision,rubric)
    values($1,$2,'APPROVE','fixture only',2,'{"key_confirmed":true,"source_checked":true,"family_checked":true}')`,[q,expert]);
  const param=await scalar(`insert into app_private.question_parameters
    (question_version_id,version,scale_key,b,kind,evidence_ref,activated_at)
    values($1,1,'test-scale',0,'CALIBRATED','fixture only',now()) returning id`,[q]);
  await assert.rejects(db.query(`insert into app_private.assessment_candidates
    select $1,id,$2,family_key from app_private.question_versions where id=$3`,[assessment,param,q]),
    e=>e.code==='23514'&&e.message.includes('Research questions'));
  await fails("update app_private.question_versions set data_scope='OPERATIONAL' where id=$1",[q],'23514');
  await fails("update app_private.question_versions set origin='EXPERT',external_batch_id=NULL where id=$1",[q],'23514');
  await fails("update app_private.question_import_batches set package_version='fake' where id=$1",[batch],'23514');
});


test('measurement config publication requires explicit exact framework-scale attestations',async()=>{
  for(const change of ['missing','scale','version']) {
    const candidate={...structuredClone(settings),assessment_service:{fixture:'SYNTHETIC ONLY'}};
    if(change==='missing')delete candidate.framework_scale_links;
    if(change==='scale')candidate.framework_scale_links[0].scale_key='incompatible-test-scale';
    if(change==='version')candidate.framework_scale_links[0].framework_version=999;
    const id=await scalar(`insert into app_private.assessment_configs
      (version,algorithm_version,scale_key,measurement_mode,settings,created_by)
      select max(version)+1,'fixture-only','test-scale','CALIBRATED',$1,$2
      from app_private.assessment_configs returning id`,[candidate,expert]);
    await fails("update app_private.assessment_configs set status='PUBLISHED' where id=$1",[id],'23514');
  }
});

test('new MET or BELOW results cannot bypass missing frozen target-scale linkage',async()=>{
  await assert.rejects(db.transaction(async tx=>{
    const a=(await tx.query(`insert into app_private.assessments(goal_id,config_id,mode,scope_snapshot,expires_at)
      values($1,$2,'INITIAL','{}',now()+interval '1 hour') returning id`,[goal,config])).rows[0].id;
    await tx.query(`insert into app_private.skill_results
      (assessment_id,skill_id,theta_hat,posterior_sd,evidence_count,target_theta,status,parameter_kind,scale_key)
      values($1,$2,0,1,1,0,'MET','CALIBRATED','test-scale')`,[a,skill]);
  }),e=>e.code==='23514'&&e.message.includes('frozen target-scale compatibility'));
});


test('Phase 8 dedicated entrypoints cannot inherit privileges or bypass RLS',async()=>{
  const rows=(await db.query(`select rolname,rolcanlogin,rolsuper,rolbypassrls,rolinherit
    from pg_roles where rolname in ('tn_agents_api','tn_rag_api') order by rolname`)).rows;
  assert.equal(rows.length,2);
  for(const row of rows) assert.deepEqual([row.rolcanlogin,row.rolsuper,row.rolbypassrls,row.rolinherit],[false,false,false,false]);
});

test('Phase 8 agents cannot read bank keys, write measurements or approve questions',async()=>{
  for(const [table,privilege] of [['question_versions','SELECT'],['question_versions','INSERT'],['question_reviews','INSERT'],['question_parameters','INSERT'],['skill_results','UPDATE'],['assessment_skill_states','UPDATE']]){
    assert.equal((await db.query('select has_table_privilege($1,$2,$3) as allowed',['tn_agents','app_private.'+table,privilege])).rows[0].allowed,false);
  }
});

test('Phase 8 private candidate sink and queue guards are not public capabilities',async()=>{
  for(const role of ['anon','authenticated','service_role']){
    assert.equal((await db.query("select has_function_privilege($1,'app_private.persist_ai_candidate(uuid)','EXECUTE') as allowed",[role])).rows[0].allowed,false);
  }
  const triggers=(await db.query(`select tgname from pg_trigger where not tgisinternal
    and tgname in ('ai_window_quota','ai_lease_guard','a0_ai_source_fence')`)).rows;
  assert.equal(triggers.length,3);
});


test('AI retirement and duplicate fences are private without wider agent UPDATE privileges',async()=>{
  for(const fn of ['ai_policy_fence()','ai_candidate_stem_fence()']){
    for(const role of ['anon','authenticated','service_role','tn_agents']){
      assert.equal((await db.query('select has_function_privilege($1,$2,\'EXECUTE\') as allowed',
        [role,'app_private.'+fn])).rows[0].allowed,false);
    }
  }
  assert.equal((await db.query("select has_table_privilege('tn_agents','app_private.operation_configs','UPDATE') as allowed")).rows[0].allowed,false);
  const triggers=(await db.query("select tgname,tgtype from pg_trigger where tgname in ('a0_ai_policy_fence','a0_ai_candidate_stem_fence')")).rows;
  assert.equal(triggers.length,2);
  assert.equal(triggers.find(x=>x.tgname==='a0_ai_policy_fence').tgtype & 1,0);
});


test('Phase 9A maintenance can only invoke fixed bounded functions, never read private contexts',async()=>{
  for(const name of ['tn_ai_maintenance','tn_ai_maintenance_api']){
    const row=(await db.query("select rolcanlogin,rolsuper,rolbypassrls,rolinherit from pg_roles where rolname=$1",[name])).rows[0];
    assert.deepEqual([row.rolcanlogin,row.rolsuper,row.rolbypassrls,row.rolinherit],[false,false,false,false]);
  }
  for(const table of ['ai_runs','question_versions','learning_plans','skill_results','source_ingestion_reservations']){
    for(const privilege of ['SELECT','INSERT','UPDATE','DELETE']){
      assert.equal((await db.query('select has_table_privilege($1,$2,$3) as allowed',['tn_ai_maintenance','app_private.'+table,privilege])).rows[0].allowed,false);
    }
  }
  for(const role of ['anon','authenticated','service_role','tn_learning','tn_agents','tn_rag']){
    assert.equal((await db.query("select has_function_privilege($1,'app_private.maintain_ai_jobs(integer)','EXECUTE') as allowed",[role])).rows[0].allowed,false);
  }
});

test('Phase 9A ingestion ledger is private, RLS protected and independent of AI generation reservations',async()=>{
  assert.equal((await db.query("select relrowsecurity from pg_class where oid='app_private.source_ingestion_reservations'::regclass")).rows[0].relrowsecurity,true);
  for(const role of ['anon','authenticated','service_role','tn_agents','tn_learning']){
    assert.equal((await db.query("select has_table_privilege($1,'app_private.source_ingestion_reservations','SELECT') as allowed",[role])).rows[0].allowed,false);
  }
});

test('Phase 9A release does not grant learning writes to approval, calibration or measurement',async()=>{
  for(const [table,privilege] of [['question_reviews','INSERT'],['question_parameters','INSERT'],['assessment_skill_states','UPDATE'],['skill_results','UPDATE']]){
    assert.equal((await db.query('select has_table_privilege($1,$2,$3) as allowed',['tn_learning','app_private.'+table,privilege])).rows[0].allowed,false);
  }
  const rows=(await db.query("select id from app_private.question_versions where data_scope='RESEARCH'")).rows;
  for(const row of rows)assert.equal((await db.query('select app_private.practice_question_ready($1) as ready',[row.id])).rows[0].ready,false);
});


test('Phase 9A maintenance rejects NULL and out-of-range batch requests',async()=>{
  await role('tn_ai_maintenance',null,async()=>{
    for(const fn of ['maintain_ai_jobs','ai_worker_owners','maintain_ingestion']){
      for(const batch of [null,0,101]){
        await assert.rejects(db.query(`select app_private.${fn}($1)`,[batch]),e=>e.code==='22023');
      }
    }
  });
});


test('Phase 9A source withdrawal takes a statement fence before row locks',async()=>{
  const triggers=(await db.query("select tgtype from pg_trigger where tgname='source_write_statement_fence' and tgrelid='app_private.source_versions'::regclass")).rows;
  assert.equal(triggers.length,1);
  assert.equal(triggers[0].tgtype & 1,0);
  assert.equal(triggers[0].tgtype & 2,2);
  for(const role of ['anon','authenticated','service_role','tn_rag','tn_ai_maintenance']){
    assert.equal((await db.query("select has_function_privilege($1,'app_private.ai_source_fence()','EXECUTE') as allowed",[role])).rows[0].allowed,false);
  }
});


test('Phase 9A review milestone evidence remains private and guarded',async()=>{
  for(const role of ['anon','authenticated','service_role','tn_content','tn_assessment']){
    assert.equal((await db.query("select has_function_privilege($1,'app_private.learning_reassessment_pin(uuid,uuid)','EXECUTE') as allowed",[role])).rows[0].allowed,false);
  }
  const column=(await db.query("select column_default,is_nullable,data_type from information_schema.columns where table_schema='app_private' and table_name='learning_tasks' and column_name='reassessment_evidence'")).rows[0];
  assert.equal(column.data_type,'jsonb');assert.equal(column.is_nullable,'NO');
  const rows=(await db.query("select tgname,tgtype from pg_trigger where tgname in ('a0_learning_task_write_fence','a1_learning_review_evidence')")).rows;
  assert.equal(rows.length,2);assert.equal(rows.find(r=>r.tgname==='a0_learning_task_write_fence').tgtype & 1,0);
});


test('A2 dedicated identities remain passwordless NOLOGIN and non-bypass',async()=>{
  for (const name of ['tn_operations_api','tn_ai_policy_operator_api','tn_ai_policy_operator',
    'tn_ai_config_owner','tn_ai_registry_owner']) {
    const r=(await db.query('select rolcanlogin,rolsuper,rolbypassrls,rolinherit,rolcreaterole,rolcreatedb from pg_roles where rolname=$1',[name])).rows[0];
    assert.deepEqual(r,{rolcanlogin:false,rolsuper:false,rolbypassrls:false,rolinherit:false,rolcreaterole:false,rolcreatedb:false});
  }
});

test('A2 secret store is not readable by admin, clients or legacy workers',async()=>{
  for (const role of ['anon','authenticated','service_role','tn_operations','tn_agents','tn_rag','tn_learning','tn_ai_policy_operator','tn_ai_registry_owner']) {
    assert.equal((await db.query("select has_column_privilege($1,'app_private.ai_provider_credentials','ciphertext','SELECT') as allowed",[role])).rows[0].allowed,false);
  }
  assert.equal((await db.query("select has_column_privilege('tn_ai_registry_owner','app_private.ai_provider_credentials','wrapped_dek','SELECT') as allowed")).rows[0].allowed,true);
});

test('A2 policy mutation authority is not granted to Admin JWT or other modules',async()=>{
  for(const role of ['anon','authenticated','service_role','tn_operations','tn_agents','tn_learning','tn_rag']) {
    assert.equal((await db.query("select has_function_privilege($1,'app_private.ai_operator_command(text,text,bigint,uuid,text,jsonb)','EXECUTE') as allowed",[role])).rows[0].allowed,false);
  }
  assert.equal((await db.query("select has_function_privilege('tn_ai_policy_operator','app_private.ai_operator_command(text,text,bigint,uuid,text,jsonb)','EXECUTE') as allowed")).rows[0].allowed,true);
});

test('A2 guarded commands have narrow non-login owners and fixed search paths',async()=>{
  const rows=(await db.query(`select p.proname,r.rolname,p.prosecdef,p.proconfig from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace join pg_roles r on r.oid=p.proowner
    where n.nspname='app_private' and p.proname in ('ai_configuration_command','ai_operator_command','ai_credential_metadata','ai_operator_read','ai_configuration_impact','ai_expire_admin_jobs')`)).rows;
  assert.equal(rows.length,6);
  for(const r of rows){assert.equal(r.prosecdef,true);assert.ok(['tn_ai_config_owner','tn_ai_registry_owner'].includes(r.rolname));assert.ok(r.proconfig.includes('search_path=""'));}
});


test('A2 receipt integrity metadata is additive with legacy compatibility',async()=>{
  const r=(await db.query("select is_nullable,column_default from information_schema.columns where table_schema='app_private' and table_name='request_receipts' and column_name='integrity_key_version'")).rows[0];
  assert.equal(r.is_nullable,'YES');assert.equal(r.column_default,null);
  for(const permission of ['UPDATE','DELETE']) {
    assert.equal((await db.query("select has_table_privilege('tn_operations','app_private.request_receipts',$1) as allowed",[permission])).rows[0].allowed,false);
  }
});


test('A3 worker identities are dedicated NOLOGIN non-bypass and expose no private context',async()=>{
  for(const r of ['tn_provider_admin_worker','tn_provider_admin_worker_api','tn_provider_runtime_owner']) {
    const row=(await db.query('select rolcanlogin,rolsuper,rolbypassrls,rolinherit from pg_roles where rolname=$1',[r])).rows[0];
    assert.deepEqual(row,{rolcanlogin:false,rolsuper:false,rolbypassrls:false,rolinherit:false});
  }
  for(const table of ['ai_admin_jobs','ai_runtime_calls','ai_provider_credentials','ai_runs','assessment_skill_states']) {
    assert.equal((await db.query("select has_table_privilege('tn_provider_admin_worker',$1,'SELECT') as ok",['app_private.'+table])).rows[0].ok,false);
    assert.equal((await db.query("select has_table_privilege('tn_provider_admin_worker',$1,'UPDATE') as ok",['app_private.'+table])).rows[0].ok,false);
  }
});

test('A3 guarded worker commands do not leak execution authority to Admin or clients',async()=>{
  const sig='app_private.ai_provider_worker(text,jsonb)';
  assert.equal((await db.query("select has_function_privilege('tn_provider_admin_worker',$1,'EXECUTE') as ok",[sig])).rows[0].ok,true);
  for(const role of ['anon','authenticated','service_role','tn_operations','tn_agents','tn_rag','tn_learning','tn_ai_maintenance']) {
    assert.equal((await db.query("select has_function_privilege($1,$2,'EXECUTE') as ok",[role,sig])).rows[0].ok,false);
  }
  await role('tn_provider_admin_worker',null,async()=>{
    await fails(`select app_private.ai_provider_worker('MAINTAIN','{"environment":"test","batch_size":null}')`,[],'22023');
    await fails(`select app_private.ai_provider_worker('CLAIM','{"environment":"test","lease_seconds":null}')`,[],'22023');
    await fails('select ciphertext from app_private.ai_provider_credentials',[],'42501');
  });
});



test('A4 derived corpus and lineage tables have RLS and no direct client or worker access',async()=>{
 for(const name of ['rag_indexes','rag_index_sources','rag_chunk_embeddings','embedding_space_equivalences']) {
  assert.equal((await db.query('select relrowsecurity as ok from pg_class where oid=$1::regclass',['app_private.'+name])).rows[0].ok,true);
  for(const role of ['anon','authenticated','service_role','tn_provider_admin_worker','tn_agents','tn_operations']) {
   assert.equal((await db.query("select has_table_privilege($1,$2,'UPDATE') as ok",[role,'app_private.'+name])).rows[0].ok,false);
   assert.equal((await db.query("select has_table_privilege($1,$2,'SELECT') as ok",[role,'app_private.'+name])).rows[0].ok,false);
  }
 }
});

test('A4 narrow commands retain separate operator, admin, learner and worker capabilities',async()=>{
 const permissions={
  'app_private.rag_operator(text,jsonb)':['tn_ai_policy_operator'],
  'app_private.rag_catalog(text,jsonb)':['tn_operations'],
  'app_private.rag_catalog_internal(text,jsonb)':[],
  'app_private.rag_ingestion(text,jsonb)':['tn_rag'],
  'app_private.rag_worker(text,jsonb)':['tn_provider_admin_worker'],
  'app_private.rag_ai(text,jsonb)':['tn_agents'],
  'app_private.rag_history_config(uuid)':['tn_agents','tn_learning'],
  'app_private.rag_policy(text,uuid)':['tn_agents','tn_provider_admin_worker','tn_rag'],
 };
 for(const [fn,allowed] of Object.entries(permissions)) {
  for(const role of ['anon','authenticated','service_role','tn_operations','tn_agents','tn_rag','tn_learning','tn_provider_admin_worker','tn_ai_policy_operator']) {
   assert.equal((await db.query("select has_function_privilege($1,$2,'EXECUTE') as ok",[role,fn])).rows[0].ok,allowed.includes(role));
  }
 }
 const r=(await db.query("select rolcanlogin,rolbypassrls,rolsuper,rolinherit from pg_roles where rolname='tn_rag_index_owner'")).rows[0];
 assert.deepEqual(r,{rolcanlogin:false,rolbypassrls:false,rolsuper:false,rolinherit:false});
});


test('9B6 console exposes only guarded metadata/commands, not broad private-table grants',async()=>{
 for(const fn of ['app_private.console_read(text,uuid,integer,text,text)','app_private.console_command(text,uuid,jsonb,uuid)']) {
  for(const capability of ['anon','authenticated','service_role','tn_learning','tn_assessment','tn_agents','tn_rag','tn_provider_admin_worker','tn_operations','tn_content']) {
   assert.equal((await db.query("select has_function_privilege($1,$2,'EXECUTE') as ok",[capability,fn])).rows[0].ok,
     ['tn_operations','tn_content'].includes(capability));
  }
 }
 for(const capability of ['tn_operations','tn_content']) {
  for(const table of ['assessment_skill_states','ai_provider_credentials','rag_chunk_embeddings']) {
   assert.equal((await db.query("select has_table_privilege($1,$2,'UPDATE') as ok",[capability,'app_private.'+table])).rows[0].ok,false);
  }
 }
});
test('9B6 direct learner metadata access and cross-capability calls remain forbidden',async()=>{
 await role('tn_learning',alice,async()=>await fails("select app_private.console_read('accounts')",[],'42501'));
 await role('tn_content',expert,async()=>await fails("select app_private.console_read('accounts')",[],'42501'));
 await role('tn_operations',alice,async()=>await fails("select app_private.console_read('sources')",[],'42501'));
});
