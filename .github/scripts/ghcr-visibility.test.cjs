const test = require('node:test');
const assert = require('node:assert/strict');
const guard = require('./ghcr-visibility.cjs');
const context = {repo: {owner: 'example', repo: 'iterprep'}};
const call = (data) => ({request: async () => ({data})});
const fail = (status) => ({request: async () => {throw Object.assign(new Error('sensitive response'), {status});}});

test('existing private package can be reused before and after publication', async () => {
  for (const allowMissing of [true, false]) {
    assert.deepEqual(await guard({context, github: call({visibility: 'private', repository: {full_name: 'example/iterprep'}}), allowMissing}), {exists: true, visibility: 'private'});
  }
});
test('new package is allowed only before publication', async () => {
  assert.deepEqual(await guard({context, github: fail(404), allowMissing: true}), {exists: false});
  await assert.rejects(guard({context, github: fail(404), allowMissing: false}), /blocked/);
});
test('public and internal packages are blocked', async () => {
  for (const visibility of ['public', 'internal', undefined]) {
    await assert.rejects(guard({context, github: call({visibility}), allowMissing: true}), /private/);
  }
});
test('permission, auth, network and server errors fail closed without echoing response', async () => {
  for (const status of [401, 403, 429, 500, undefined]) {
    await assert.rejects(guard({context, github: fail(status), allowMissing: true}), (error) => !error.message.includes('sensitive') && error.message.includes('blocked'));
  }
});
test('a package linked to another repository is blocked', async () => {
  await assert.rejects(guard({context, github: call({visibility: 'private', repository: {full_name: 'other/repo'}}), allowMissing: false}), /different repository/);
});
