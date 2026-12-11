const test = require('node:test');
const assert = require('node:assert/strict');
const guard = require('./ghcr-visibility.cjs');
const context = {repo: {owner: 'example', repo: 'iterprep'}};
const privatePackage = {
  name: 'iterprep-api-private',
  visibility: 'private',
  repository: {full_name: 'example/iterprep'},
};
const call = (data) => ({request: async () => ({data})});
const fail = (status) => ({request: async () => {
  throw Object.assign(new Error('sensitive response'), {status});
}});

test('only the new private package is queried; the public package is never a fallback', async () => {
  const calls = [];
  const github = {request: async (route, params) => {
    calls.push({route, params});
    return {data: privatePackage};
  }};
  assert.deepEqual(await guard({context, github}), {exists: true, visibility: 'private'});
  assert.deepEqual(calls, [{
    route: 'GET /users/{username}/packages/container/{package_name}',
    params: {username: 'example', package_name: 'iterprep-api-private'},
  }]);
});

test('404 is blocked even if a legacy caller supplies allowMissing true', async () => {
  for (const allowMissing of [true, false, undefined]) {
    await assert.rejects(guard({context, github: fail(404), allowMissing}), /blocked/);
  }
});

test('public, internal, missing or malformed metadata is blocked', async () => {
  for (const visibility of ['public', 'internal', undefined, null]) {
    await assert.rejects(guard({context, github: call({...privatePackage, visibility})}), /private/);
  }
  await assert.rejects(guard({context, github: call(null)}), /private/);
});

test('a response naming the old or another package is blocked even if it says private', async () => {
  for (const name of ['iterprep-api', 'other', undefined]) {
    await assert.rejects(guard({context, github: call({...privatePackage, name})}), /private/);
  }
});

test('permission, auth, network and server failures are blocked without echoing response', async () => {
  for (const status of [401, 403, 404, 429, 500, undefined]) {
    await assert.rejects(guard({context, github: fail(status)}), (error) =>
      !error.message.includes('sensitive') && error.message.includes('blocked'));
  }
});

test('a private package linked to another repository is blocked', async () => {
  await assert.rejects(guard({context, github: call({
    ...privatePackage, repository: {full_name: 'other/repo'},
  })}), /different repository/);
});

test('a private package may use separately granted Actions access without a repository link', async () => {
  assert.deepEqual(await guard({context, github: call({...privatePackage, repository: null})}),
    {exists: true, visibility: 'private'});
});
