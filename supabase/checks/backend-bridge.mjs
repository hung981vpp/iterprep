// Test-only PostgreSQL bridge: executes the Python repositories' actual SQL in PGlite.
// No network listener, hosted credentials or persistent database.
import { readFile, readdir } from 'node:fs/promises';
import { createInterface } from 'node:readline';
import { PGlite } from '@electric-sql/pglite';
import { vector } from '@electric-sql/pglite-pgvector';

const db = await PGlite.create({ extensions: { vector } });
for await (const line of createInterface({ input: process.stdin })) {
  try {
    const request = JSON.parse(line);
    let rows = [];
    if (request.init) {
      await db.exec(`create role anon; create role authenticated; create role service_role bypassrls;
        create schema auth; create table auth.users(id uuid primary key,raw_user_meta_data jsonb default '{}');
        create function auth.uid() returns uuid language sql stable as
          $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
        grant usage on schema auth to anon,authenticated;`);
      for (const file of (await readdir(new URL('../migrations/', import.meta.url)))
        .filter(n => n.endsWith('.sql')).sort()) {
        await db.exec(await readFile(new URL(`../migrations/${file}`, import.meta.url), 'utf8'));
      }
      await db.exec('revoke usage on schema auth from tn_identity,tn_content,tn_assessment,tn_learning,tn_agents,tn_rag,tn_operations');
    } else {
      rows = (await db.query(request.sql, request.params ?? [])).rows;
    }
    process.stdout.write(JSON.stringify({ rows }) + '\n');
  } catch (e) {
    process.stdout.write(JSON.stringify({ error: e.message, code: e.code }) + '\n');
  }
}
await db.close();
