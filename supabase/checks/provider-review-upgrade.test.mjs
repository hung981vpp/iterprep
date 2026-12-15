// Isolated upgrade from the reviewed A2 schema. No network/Cloud or real credentials.
import assert from 'node:assert/strict';
import {before,after,test} from 'node:test';
import {readFile,readdir} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {vector} from '@electric-sql/pglite-pgvector';
let db,beforeRow,beforeAcl;
const id='00000000-0000-4000-8000-000000000001';
const key='00000000-0000-4000-8000-000000000002';
const grant='00000000-0000-4000-8000-000000000003';
const actor='00000000-0000-4000-8000-000000000004';
const legacy={schema_version:1,id,policy_key:key,version:1,environment:'test_upgrade',kind:'BUDGET',
  budget_class:'PROVIDER_TEST',valid_from:1,valid_until:4102444800,
  unit_definition_id:'SYNTHETIC_UNITS',permits:[{id:grant,provider_id:actor,purpose:'GENERATION',
    max_units:2,expires_at:4102444800,authorization_ref:'SYNTHETIC_HISTORY'}]};
before(async()=>{
  db=await PGlite.create({extensions:{vector}});
  await db.exec(`create role anon;create role authenticated;create role service_role bypassrls;
    create schema auth;create table auth.users(id uuid primary key,raw_user_meta_data jsonb);
    create function auth.uid() returns uuid language sql stable as
      $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    grant usage on schema auth to anon,authenticated;`);
  const files=(await readdir(new URL('../migrations/',import.meta.url))).filter(x=>x.endsWith('.sql')).sort();
  const review=files.find(x=>x.endsWith('_ai_provider_review_guards.sql'));
  assert.ok(review);
  for(const file of files.filter(x=>x<review)) await db.exec(await readFile(new URL('../migrations/'+file,import.meta.url),'utf8'));
  const document=JSON.stringify(legacy);
  await db.query(`insert into app_private.ai_budget_policies(id,policy_key,version,environment,document,body,sha256,signing_key_id,signature)
    values($1,$2,1,'test_upgrade',$3,$4,encode(sha256(convert_to($3,'UTF8')),'hex'),'synthetic','SYNTHETIC_HISTORY_ONLY')`,[id,key,document,legacy]);
  beforeRow=(await db.query('select * from app_private.ai_budget_policies where id=$1',[id])).rows[0];
  beforeAcl=(await db.query(`select proowner,proacl from pg_proc where oid='app_private.ai_configuration_command(text,jsonb)'::regprocedure`)).rows[0];
  await db.exec(await readFile(new URL('../migrations/'+review,import.meta.url),'utf8'));
});
after(async()=>{if(db)await db.close();});

test('A2 review upgrade preserves legacy signed payload and never backfills permit scopes',async()=>{
  assert.deepEqual((await db.query('select * from app_private.ai_budget_policies where id=$1',[id])).rows[0],beforeRow);
  const permit=(await db.query("select body->'permits'->0 as p from app_private.ai_budget_policies where id=$1",[id])).rows[0].p;
  assert.equal(permit.candidate_sha256,undefined);assert.equal(permit.actor_scope,undefined);
});

test('A2 review upgrade preserves guarded command ownership and existing grants',async()=>{
  const afterAcl=(await db.query(`select proowner,proacl from pg_proc where oid='app_private.ai_configuration_command(text,jsonb)'::regprocedure`)).rows[0];
  assert.deepEqual(afterAcl,beforeAcl);
  for(const fn of ['ai_validate_test_admission(jsonb)','ai_validate_rollback_source(uuid,text)','ai_configuration_audit_ref(text,uuid)']) {
    for(const role of ['anon','authenticated','service_role','tn_learning','tn_agents','tn_rag']) {
      assert.equal((await db.query("select has_function_privilege($1,$2,'EXECUTE') as p",[role,'app_private.'+fn])).rows[0].p,false);
    }
  }
});

test('A2 review upgrade adds nullable source lineage with an indexed foreign key',async()=>{
  const column=(await db.query(`select is_nullable from information_schema.columns where table_schema='app_private' and table_name='operation_configs' and column_name='ai_source_config_id'`)).rows[0];
  assert.equal(column.is_nullable,'YES');
  assert.equal((await db.query("select count(*)::int as n from pg_indexes where indexname='operation_source_config'")).rows[0].n,1);
  assert.equal((await db.query("select count(*)::int as n from pg_tables where schemaname='app_private'")).rows[0].n,41);
});

test('Guarded operator registration rejects new unscoped v1 budgets after upgrade',async()=>{
  await db.exec('set session authorization tn_ai_policy_operator_api;begin;set local role tn_ai_policy_operator;');
  try {
    await assert.rejects(db.query(`select app_private.ai_operator_command('REGISTER_BUDGET','test_upgrade',0,
      '00000000-0000-4000-8000-000000000099','${'0'.repeat(64)}',$1)`,[
      {document:JSON.stringify(legacy),sha256:'0'.repeat(64),signing_key_id:'synthetic',signature:'synthetic'}]),e=>e.code==='23514');
  } finally {await db.exec('rollback;set session authorization postgres;');}
  assert.deepEqual((await db.query('select * from app_private.ai_budget_policies where id=$1',[id])).rows[0],beforeRow);
});


test('A2 adds no placeholder derived RAG tables and keeps operation activation authority',async()=>{
  for(const name of ['rag_indexes','rag_index_sources','rag_chunk_embeddings','embedding_space_equivalences']) {
    assert.equal((await db.query('select to_regclass($1) as t',['app_private.'+name])).rows[0].t,null);
  }
  assert.equal((await db.query("select count(*)::int as n from pg_trigger where tgname='ai_v2_activation'")).rows[0].n,1);
  assert.equal((await db.query("select count(*)::int as n from pg_indexes where indexname='one_active_operation_config'")).rows[0].n,1);
});


test('A3 additive upgrade preserves signed legacy history and cannot authorize unscoped grants',async()=>{
  const files=(await readdir(new URL('../migrations/',import.meta.url))).filter(x=>x.endsWith('_ai_provider_runtime.sql'));
  assert.equal(files.length,1);
  await db.exec(await readFile(new URL('../migrations/'+files[0],import.meta.url),'utf8'));
  const restored=(await db.query('select * from app_private.ai_budget_policies where id=$1',[id])).rows[0];
  assert.deepEqual(restored,beforeRow);
  assert.equal((await db.query('select count(*)::int as n from app_private.ai_runtime_calls')).rows[0].n,0);
  assert.equal((await db.query("select count(*)::int as n from pg_tables where schemaname='app_private'")).rows[0].n,42);
  assert.equal((await db.query("select has_function_privilege('authenticated','app_private.ai_provider_worker(text,jsonb)','EXECUTE') as ok")).rows[0].ok,false);
});

test('A3 adds only an RLS call ledger and nullable immutable legacy-compatible execution refs',async()=>{
  assert.equal((await db.query("select count(*)::int as n from pg_tables where schemaname='app_private'")).rows[0].n,42);
  assert.equal((await db.query("select rowsecurity from pg_tables where schemaname='app_private' and tablename='ai_runtime_calls'")).rows[0].rowsecurity,true);
  const legacy=(await db.query('select count(*)::int as n from app_private.ai_runs where provider_execution_pins is not null')).rows[0].n;
  assert.equal(legacy,0);
  assert.equal((await db.query("select count(*)::int as n from pg_tables where schemaname='app_private' and tablename like '%derived%'")).rows[0].n,0);
});
