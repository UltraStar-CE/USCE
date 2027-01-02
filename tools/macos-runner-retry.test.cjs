'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const {recoverMacCapacity, dueAt} = require('./macos-runner-retry.cjs');

const now = Date.parse('2026-12-04T15:00:00Z');
const minute = 60_000;
const ago = minutes => new Date(now - minutes * minute).toISOString();
const repo = {owner: 'UltraStar-CE', repo: 'USCE'};
const sha = 'a'.repeat(40);
const repository = {id: 42, default_branch: 'main'};
const run = {id: 47301100576, path: '.github/workflows/main.yml', event: 'merge_group',
  run_attempt: 2, status: 'completed', conclusion: 'failure', head_branch: 'gh-readonly-queue/main/pr-502-abc',
  head_sha: sha, head_repository: repository, updated_at: ago(6), run_started_at: ago(12), created_at: ago(32)};
const arm = {id: 144932598569, name: 'Platforms / Build for MacOS (ARM)', run_attempt: 2,
  status: 'completed', conclusion: 'cancelled', labels: ['macos-15'], runner_id: 0, runner_name: '', steps: []};
const note = {annotation_level: 'failure', message: 'The job was not acquired by Runner of type hosted even after multiple attempts'};
const whitespace = {name: 'Whitespace and bundled theme', status: 'completed', conclusion: 'success'};
const waiting = {...whitespace, name: 'Waiting for native macOS'};
const classifier = {...whitespace, name: 'Identify native macOS allocation failure'};
const windows = {name: 'Platforms / Build for Windows', status: 'completed', conclusion: 'success', run_attempt: 1};
const platforms = [windows, ...['Select PR checks', 'Platforms / Resolve build source', 'Platforms / Build for Linux']
  .map(name => ({...windows, name}))];
const automation = {...whitespace, name: 'Automation / Check automation boundaries'};
const success = [...platforms, whitespace, waiting, classifier, automation,
  {...windows, name: 'Platforms / Build for Linux (ARM64)'}];

async function retry({candidate = run, fresh = candidate, jobs = [arm, ...success],
  notes = [note], tip = sha, event = 'workflow_run', completed = candidate, conflict} = {}) {
  const calls = [];
  let reads = 0;
  const actions = {
    async listWorkflowRuns(args) {
      assert.equal(args.workflow_id, 'main.yml');
      assert.equal(args.event, 'merge_group');
      return {data: {workflow_runs: [reads++ ? fresh : candidate]}};
    },
    listJobsForWorkflowRun() {},
    async reRunWorkflowFailedJobs(args) {
      if (conflict) throw Object.assign(Error(), {status: conflict});
      calls.push(args);
    },
  };
  const git = {async getRef(args) {
    assert.equal(args.ref, 'heads/' + run.head_branch);
    if (!tip) throw Object.assign(Error(), {status: 404});
    return {data: {object: {sha: tip}}};
  }};
  const checks = {listAnnotations() {}};
  const github = {rest: {actions, git, checks}, async paginate(method, args) {
    if (method === actions.listJobsForWorkflowRun) {
      assert.deepEqual(args, {...repo, run_id: candidate.id, filter: 'latest', per_page: 100});
      return jobs;
    }
    assert.equal(method, checks.listAnnotations);
    assert.equal(args.check_run_id, arm.id);
    return notes;
  }};
  await recoverMacCapacity({github, core: {info() {}}, context: {repo, eventName: event,
    payload: {repository, workflow_run: completed}}, now: () => now});
  return calls;
}

test('retry only an unassigned Mac on a current, pending main group', async () => {
  assert.deepEqual(await retry(), [{...repo, run_id: run.id}]);
  for (const change of [{event: 'pull_request'}, {event: 'push'}, {head_branch: 'gh-readonly-queue/main2/pr-2'},
    {path: 'other'}, {head_repository: {id: 41}}, {status: 'in_progress'}, {run_attempt: 3},
    {run_attempt: 0}, {conclusion: 'success'}, {created_at: 'invalid'}]) {
    assert.deepEqual(await retry({candidate: {...run, ...change}}), []);
  }
  for (const change of [{id: 55}, {run_attempt: 3}, {status: 'in_progress'}, {head_sha: 'b'.repeat(40)}]) {
    assert.deepEqual(await retry({fresh: {...run, ...change}}), []);
  }
  for (const options of [{tip: ''}, {tip: 'b'.repeat(40)}, {conflict: 409}, {conflict: 422},
    {completed: {...run, id: 8}}, {completed: {...run, run_attempt: 1}}, {notes: []},
    {notes: [note, {...note, message: 'compiler error'}]}]) assert.deepEqual(await retry(options), []);
  await assert.rejects(retry({conflict: 503}));
});

test('missing checks, build failures and a final gate prevent another Mac run', async () => {
  for (const job of success) {
    assert.deepEqual(await retry({jobs: [arm, ...success.filter(other => other !== job)]}), [], job.name);
    assert.deepEqual(await retry({jobs: [arm, ...success.map(other =>
      job === other ? {...job, conclusion: 'failure'} : other)]}), [], job.name);
  }
  assert.deepEqual(await retry({jobs: [arm, ...success, {...waiting, name: 'Check trailing whitespace'}]}), []);
  for (const change of [{labels: ['getmac-sequoia']}, {conclusion: 'failure'}, {runner_id: 1},
    {steps: [{name: 'build'}]}]) assert.deepEqual(await retry({jobs: [{...arm, ...change}, ...success]}), []);
});

test('scheduled retries wait thirty minutes and leave expired attempts alone', async () => {
  const candidate = {...run, run_attempt: 3, run_started_at: ago(30)};
  assert.deepEqual(await retry({event: 'schedule', candidate}), [{...repo, run_id: run.id}]);
  assert.deepEqual(await retry({event: 'schedule'}), []);
  for (const change of [{run_attempt: 51}, {created_at: ago(30 * 24 * 60)}, {updated_at: ago(-1)}])
    assert.equal(dueAt({...candidate, ...change}, now), undefined);
});
