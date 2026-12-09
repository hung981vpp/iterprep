import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import { PGlite } from '@electric-sql/pglite';

// PostgreSQL execution with minimal Auth stubs, not a substitute for Supabase integration tests.
const alice = '00000000-0000-4000-8000-000000000001';
const bob = '00000000-0000-4000-8000-000000000002';
let db;

before(async () => {
  db = await PGlite.create();
  await db.exec(`
    create role anon;
    create role authenticated;
    create role service_role bypassrls;
    create schema auth;
    create table auth.users(id uuid primary key, raw_user_meta_data jsonb default '{}');
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
    $$;
    grant usage on schema auth to anon, authenticated;
  `);
  await db.query('insert into auth.users(id, raw_user_meta_data) values ($1, $2)', [
    alice, { full_name: 'Alice', role: 'admin', account_status: 'LOCKED' },
  ]);
  const migration = await readFile(new URL('../migrations/20261208091409_identity_content_baseline.sql', import.meta.url), 'utf8');
  await db.exec(migration);
  await db.query('insert into auth.users(id, raw_user_meta_data) values ($1, $2)', [bob, { name: 'Bob' }]);
});

after(async () => { if (db) await db.close(); });

async function asRole(role, user, action) {
  await db.query("select set_config('request.jwt.claim.sub', $1, false)", [user ?? '']);
  await db.exec(`set role ${role}`); // Role names are fixed test constants only.
  try { return await action(); }
  finally {
    await db.exec('reset role');
    await db.query("select set_config('request.jwt.claim.sub', '', false)");
  }
}

async function denied(sql, role = 'authenticated', user = alice) {
  await asRole(role, user, async () => {
    await assert.rejects(db.exec(sql), error => error.code === '42501');
  });
}

test('migration backfills an existing Auth user and only grants learner', async () => {
  const result = await db.query('select display_name, account_status from public.profiles where id=$1', [alice]);
  assert.deepEqual(result.rows, [{ display_name: 'Alice', account_status: 'ACTIVE' }]);
  const roles = await db.query('select role_code, granted_by from app_private.user_roles where user_id=$1', [alice]);
  assert.deepEqual(roles.rows, [{ role_code: 'learner', granted_by: null }]);
});

test('Auth insert trigger creates profile and learner grant for a new user', async () => {
  const result = await db.query('select display_name from public.profiles where id=$1', [bob]);
  assert.deepEqual(result.rows, [{ display_name: 'Bob' }]);
  const roles = await db.query('select role_code from app_private.user_roles where user_id=$1', [bob]);
  assert.deepEqual(roles.rows, [{ role_code: 'learner' }]);
});

test('all baseline tables have RLS enabled', async () => {
  const result = await db.query(`select n.nspname, c.relname, c.relrowsecurity
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where c.relkind='r' and (n.nspname='app_private' or (n.nspname='public' and c.relname='profiles'))`);
  assert.equal(result.rows.length, 4);
  assert.ok(result.rows.every(row => row.relrowsecurity));
});

test('authenticated user only reads their own profile', async () => {
  await asRole('authenticated', alice, async () => {
    const result = await db.query('select id from public.profiles');
    assert.deepEqual(result.rows, [{ id: alice }]);
  });
});

test('missing user identity reads no profile', async () => {
  await asRole('authenticated', null, async () => {
    assert.equal((await db.query('select id from public.profiles')).rows.length, 0);
  });
});

test('locked profile is not visible even to its owner', async () => {
  await db.query("update public.profiles set account_status='LOCKED' where id=$1", [alice]);
  try {
    await asRole('authenticated', alice, async () => {
      assert.equal((await db.query('select id from public.profiles')).rows.length, 0);
    });
  } finally {
    await db.query("update public.profiles set account_status='ACTIVE' where id=$1", [alice]);
  }
});

test('signed-out visitors cannot read profiles', async () => {
  await denied('select id from public.profiles', 'anon', null);
});

for (const [operation, sql] of [
  ['insert', `insert into public.profiles(id) values ('00000000-0000-4000-8000-000000000099')`],
  ['update', `update public.profiles set display_name='Changed' where id='${alice}'`],
  ['delete', `delete from public.profiles where id='${alice}'`],
  ['truncate', 'truncate public.profiles cascade'],
]) {
  test(`client cannot ${operation} profiles`, async () => { await denied(sql); });
}

for (const role of ['anon', 'authenticated', 'service_role']) {
  test(`${role} cannot access private role grants or catalogs`, async () => {
    await denied('select * from app_private.user_roles', role);
    await denied('select * from app_private.career_roles', role);
    await denied('select * from app_private.skills', role);
    await denied('select app_private.bootstrap_auth_user()', role);
  });
}

test('profile foreign key and role constraints reject invalid data', async () => {
  await assert.rejects(
    db.exec("insert into public.profiles(id) values ('00000000-0000-4000-8000-000000000099')"),
    error => error.code === '23503',
  );
  await assert.rejects(
    db.query('insert into app_private.user_roles(user_id, role_code) values ($1, $2)', [alice, 'owner']),
    error => error.code === '23514',
  );
});

test('catalog has five agreed roles without invented skills or framework thresholds', async () => {
  const result = await db.query('select code from app_private.career_roles order by code');
  assert.deepEqual(result.rows.map(row => row.code), [
    'backend_developer', 'frontend_developer', 'fullstack_developer', 'mobile_developer', 'qa_tester',
  ]);
  assert.equal((await db.query('select * from app_private.skills')).rows.length, 0);
});

test('profile names have a safe fallback and a bounded length', async () => {
  const user = '00000000-0000-4000-8000-000000000003';
  await db.query('insert into auth.users(id, raw_user_meta_data) values ($1, $2)', [user, {}]);
  assert.equal((await db.query('select display_name from public.profiles where id=$1', [user])).rows[0].display_name, 'Người học');
  await db.exec(`delete from auth.users where id='${user}'`);
  assert.equal((await db.query('select id from public.profiles where id=$1', [user])).rows.length, 0);
  assert.equal((await db.query('select user_id from app_private.user_roles where user_id=$1', [user])).rows.length, 0);
  await db.query('insert into auth.users(id, raw_user_meta_data) values ($1, $2)', [user, { full_name: 'A'.repeat(200) }]);
  assert.equal((await db.query('select display_name from public.profiles where id=$1', [user])).rows[0].display_name.length, 120);
});

test('hosted read-only verification SQL reports expected baseline state', async () => {
  const sql = await readFile(new URL('../verification/baseline.sql', import.meta.url), 'utf8');
  const results = await db.exec(sql);
  const baseline = results[0].rows[0].baseline;
  assert.equal(baseline.tables.length, 4);
  assert.ok(baseline.tables.every(row => row.rls_enabled));
  assert.equal(baseline.auth_users_missing_profile, 0);
  assert.equal(baseline.profiles_missing_learner_grant, 0);
  assert.ok(Object.values(baseline.permissions).every(value => value === false));
  assert.equal(baseline.career_roles.length, 5);
});
