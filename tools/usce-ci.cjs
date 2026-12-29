'use strict';

const {execFileSync} = require('node:child_process');
const scope = require('./ci-build-paths.json');

function matches(path, pattern) {
  let expression = '^';
  for (let i = 0; i < pattern.length; i++) {
    if (pattern[i] === '*' && pattern[i + 1] === '*') {
      i++;
      if (pattern[i + 1] === '/') { expression += '(?:.*/)?'; i++; }
      else expression += '.*';
    } else if (pattern[i] === '*') expression += '[^/]*';
    else expression += pattern[i].replace(/[\\^$+?.()|{}\[\]]/g, '\\$&');
  }
  return new RegExp(expression + '$', 's').test(path);
}

function selected(path, patterns) {
  let included = false;
  for (const pattern of patterns) {
    const excluded = pattern.startsWith('!');
    if (matches(path, excluded ? pattern.slice(1) : pattern)) included = !excluded;
  }
  return included;
}

function requiredWorkflows(files) {
  const workflows = [];
  if (files.some(path => selected(path, scope.build))) workflows.push('main.yml');
  if (files.some(path => selected(path, scope.automation))) workflows.push('usce-automation-check.yml');
  return workflows;
}

function workflowJob(jobs, name) {
  const matches = jobs.filter(job => job.name === name || job.name.endsWith(' / ' + name));
  return matches.length === 1 ? matches[0] : undefined;
}

function pullRequestFiles(base, head, cwd) {
  if (!/^[a-f0-9]{40}$/.test(base)) throw Error('Invalid PR base SHA');
  if (!/^[a-f0-9]{40}$/.test(head)) throw Error('Invalid PR head SHA');
  const options = {encoding: 'utf8', cwd};
  // Compare the event's immutable PR commits, never the checkout's synthetic
  // merge, which can already contain later changes from the target branch.
  const ancestor = execFileSync('git', ['merge-base', base, head], options).trim();
  // Include both paths when code is renamed to a documentation-only path.
  return execFileSync('git', ['diff', '--name-only', '-z', '--no-renames', ancestor, head, '--'],
    options).split('\0').filter(Boolean);
}

// Runs for a PR head are serialized. A second event can arrive even when
// the previous run already validated the identical synthetic merge commit.
async function previousPlatformBuild(github, context) {
  const {repo, sha, runId, payload: {pull_request: pr}} = context;
  if (!/^[0-9a-f]{40}$/.test(sha) || !pr.number || !pr.head.sha || !pr.base.sha) return;
  const actions = github.rest.actions;
  const runs = await github.paginate(actions.listWorkflowRuns, {
    ...repo, workflow_id: 'main.yml', event: 'pull_request', head_sha: pr.head.sha, per_page: 100,
  });
  const path = `${repo.owner}/${repo.repo}/.github/workflows/platform-builds.yml@${sha}`;
  for (const run of runs) {
    if (run.id === runId || run.event !== 'pull_request' || run.path !== '.github/workflows/main.yml' ||
        run.status !== 'completed' || run.conclusion !== 'success' || run.head_sha !== pr.head.sha ||
        !run.pull_requests?.some(p => p.number === pr.number && p.head.sha === pr.head.sha &&
          p.base.sha === pr.base.sha && p.base.ref === pr.base.ref) ||
        !run.referenced_workflows?.some(w => w.path === path && w.sha === sha &&
          w.ref === `refs/pull/${pr.number}/merge`)) continue;
    // A capacity notice can make a workflow look successful. Require an
    // actual native build and the final gate, never a skipped duplicate.
    const jobs = await github.paginate(actions.listJobsForWorkflowRun, {
      ...repo, run_id: run.id, filter: 'latest', per_page: 100,
    });
    const required = ['Check trailing whitespace', 'Platforms / Resolve build source',
      'Platforms / Build for Windows', 'Platforms / Build for MacOS (ARM)',
      'Platforms / Build for Linux', 'Platforms / Build for Linux (ARM64)'];
    if (required.every(name => {
      const job = workflowJob(jobs, name);
      return job?.name === name && job.status === 'completed' && job.conclusion === 'success';
    })) return run.id;
  }
}

module.exports = {previousPlatformBuild, selected, requiredWorkflows, pullRequestFiles, workflowJob};
