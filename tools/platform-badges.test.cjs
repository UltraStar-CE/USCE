'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const {badges, publish} = require('./platform-badges.cjs');

const jobs = ['Windows', 'Linux', 'Linux (ARM64)', 'MacOS (ARM)'].map(name =>
  ({name: 'Platforms / Build for ' + name, conclusion: 'success'}));
const results = input => badges(input).map(b => b.message);

test('only report passing when all expected architectures passed', () => {
  assert.deepEqual(results(jobs), ['passing', 'passing', 'passing']);
  assert.deepEqual(results(jobs.filter(j => !j.name.includes('ARM64'))),
    ['passing', 'unknown', 'passing']);
  assert.deepEqual(results(jobs.map((job, i) => ({
    ...job, conclusion: ['success', 'success', 'failure', 'cancelled'][i],
  }))), ['passing', 'failing', 'cancelled']);
  assert.deepEqual(results([]), ['unknown', 'unknown', 'unknown']);
});

test('publish only changed results to the dedicated branch without force', async () => {
  const writes = [];
  let head, snapshot = 'one';
  const git = {
    async getRef({ref}) {
      assert.equal(ref, 'heads/ci-badges');
      if (!head) throw Object.assign(Error(), {status: 404});
      return {data: {object: {sha: head}}};
    },
    async createTree({tree}) {
      assert.deepEqual(tree.map(t => t.path), ['windows.json', 'linux.json', 'macos.json']);
      return {data: {sha: snapshot}};
    },
    async getCommit() { return {data: {tree: {sha: 'one'}}}; },
    async createCommit({parents}) {
      assert.deepEqual(parents, head ? [head] : []);
      return {data: {sha: snapshot}};
    },
    async createRef({ref, sha}) { head = sha; writes.push(ref); },
    async updateRef({ref, sha, force}) { assert.equal(force, false); head = sha; writes.push(ref); },
  };
  const actions = {
    async listWorkflowRuns(args) {
      assert.deepEqual(args, {workflow_id: 'main.yml', event: 'merge_group',
        status: 'completed', per_page: 100});
      return {data: {workflow_runs: [
        {id: 43, head_branch: 'gh-readonly-queue/main-other/pr-1'},
        {id: 42, head_branch: 'gh-readonly-queue/main/pr-2-abcd'},
      ]}};
    },
  };
  const github = {rest: {actions, git}, paginate: async (_, args) => {
    assert.equal(args.run_id, 42);
    return jobs;
  }};
  await publish(github, {});
  await publish(github, {});
  snapshot = 'two';
  await publish(github, {});
  assert.deepEqual(writes, ['refs/heads/ci-badges', 'heads/ci-badges']);
});
