// Disposable upgrade only: no network, Cloud credentials or production rows.
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { readFile, readdir } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
import { vector } from '@electric-sql/pglite-pgvector';

let db, previousRows, previousFunction, previousTable;
const migration = '20261224193000_technology_descriptions.sql';
const functionMetadata = `select proowner,proacl,prosecdef,proconfig from pg_proc
  where oid='app_private.guard_published_taxonomy()'::regprocedure`;
const tableMetadata = `select relowner,relacl,relrowsecurity,relforcerowsecurity from pg_class
  where oid='app_private.technologies'::regclass`;

before(async () => {
  db = await PGlite.create({ extensions: { vector } });
  await db.exec(`create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth; create table auth.users(id uuid primary key,raw_user_meta_data jsonb default '{}');
    create function auth.uid() returns uuid language sql stable as
      $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    grant usage on schema auth to anon,authenticated;`);
  const files = (await readdir(new URL('../migrations/', import.meta.url)))
    .filter(file => file.endsWith('.sql') && file < migration).sort();
  for (const file of files) {
    await db.exec(await readFile(new URL('../migrations/' + file, import.meta.url), 'utf8'));
  }
  await db.exec(`insert into app_private.technologies(code,name,is_active)
    values('synthetic_description_upgrade','Synthetic legacy technology',false);`);
  previousRows = (await db.query(
    'select to_jsonb(t) as row from app_private.technologies t order by code')).rows;
  previousFunction = (await db.query(functionMetadata)).rows;
  previousTable = (await db.query(tableMetadata)).rows;
  await db.exec(await readFile(new URL('../migrations/' + migration, import.meta.url), 'utf8'));
});

after(async () => { if (db) await db.close(); });

test('technology description upgrade preserves rows and leaves descriptions empty', async () => {
  const current = (await db.query(
    "select to_jsonb(t)-'description' as row from app_private.technologies t order by code")).rows;
  assert.deepEqual(current, previousRows);
  assert.equal((await db.query(
    'select count(*)::int as n from app_private.technologies where description is not null')).rows[0].n, 0);
});

test('technology description upgrade preserves function ACL, owner and table RLS', async () => {
  assert.deepEqual((await db.query(functionMetadata)).rows, previousFunction);
  assert.deepEqual((await db.query(tableMetadata)).rows, previousTable);
});
