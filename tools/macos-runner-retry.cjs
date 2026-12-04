'use strict';

const minute = 60_000;
const day = 24 * 60 * minute;
const arm = 'Platforms / Build for MacOS (ARM)';
const intel = 'Platforms / Build for MacOS (x86)';
const gate = 'Check trailing whitespace';
const acquisition = 'The job was not acquired by Runner of type hosted even after multiple attempts';

function requiredGateBlocked(job) {
  if (job.conclusion === 'skipped') return true;
  if (job.conclusion !== 'failure' || !Array.isArray(job.steps)) return false;
  const unsuccessful = job.steps.filter(step => !['success', 'skipped'].includes(step.conclusion));
  return unsuccessful.length === 1 && unsuccessful[0].conclusion === 'failure' &&
    unsuccessful[0].name === 'Require validation results';
}

async function onlyMacCapacityFailed({github, repo, jobs}) {
  const named = name => jobs.filter(job => job.name === name);
  if (named(arm).length !== 1 || named(intel).length > 1 || named(gate).length !== 1) return false;
  if (!['success', 'cancelled'].includes(named(arm)[0].conclusion)) return false;
  for (const name of ['Select PR checks', 'Whitespace and bundled theme', 'Platforms / Resolve build source',
    'Platforms / Build for Windows', 'Platforms / Build for Linux']) {
    const matches = named(name);
    if (matches.length !== 1 || matches[0].conclusion !== 'success') return false;
  }
  if (!requiredGateBlocked(named(gate)[0]) || jobs.some(job => job.status !== 'completed')) return false;

  const failed = jobs.filter(job => job.name !== gate && !['success', 'skipped'].includes(job.conclusion));
  if (!failed.length || failed.some(job => ![arm, intel].includes(job.name) ||
      job.conclusion !== 'cancelled' || !Number.isSafeInteger(job.id) || job.id <= 0 ||
      job.runner_id !== 0 || job.runner_name !== '' || job.labels?.length !== 1 ||
      job.labels[0] !== 'macos-15' || !Array.isArray(job.steps) || job.steps.length !== 0)) return false;
  for (const job of failed) {
    const notes = await github.paginate(github.rest.checks.listAnnotations,
      {...repo, check_run_id: job.id, per_page: 100});
    const errors = notes.filter(note => note.annotation_level === 'failure');
    if (!errors.length || errors.some(note => note.message !== acquisition)) return false;
  }
  return true;
}

async function latestBuild({github, repo}, pr) {
  if (pr.state !== 'open' || !pr.base?.ref || !pr.head.repo?.id || !/^[a-f0-9]{40}$/.test(pr.head.sha)) return;
  const runs = await github.paginate(github.rest.actions.listWorkflowRuns, {...repo, workflow_id: 'main.yml',
    event: 'pull_request', head_sha: pr.head.sha, per_page: 100});
  const platformPath = `${repo.owner}/${repo.repo}/.github/workflows/platform-builds.yml@`;
  for (const run of runs.sort((a, b) => b.id - a.id)) {
    if (run.head_repository?.id && run.head_repository.id !== pr.head.repo.id) continue;
    if (run.head_branch && run.head_branch !== pr.head.ref) continue;
    if (!run.head_repository?.id || !run.head_branch || run.head_sha !== pr.head.sha ||
      run.path !== '.github/workflows/main.yml' || run.event !== 'pull_request') return;
    const links = run.pull_requests || [];
    const platforms = (run.referenced_workflows || []).filter(w => w.path?.startsWith(platformPath));
    const numbers = [...links.map(link => link.number),
      ...platforms.map(w => Number(/^refs\/pull\/(\d+)\/merge$/.exec(w.ref)?.[1]))];
    const [number] = numbers;
    if (!Number.isSafeInteger(number) || number <= 0 || numbers.some(n => n !== number)) return;
    if (number !== pr.number) continue;
    // The title is supplied by the PR workflow. Identify the latest run using GitHub's
    // metadata first; never fall back to an older run if the latest cannot be verified.
    if (platforms.length !== 1) return;
    if (links.some(link => link.base?.ref !== pr.base.ref || link.head?.sha !== pr.head.sha ||
      link.head?.repo?.id !== pr.head.repo.id || link.head?.ref !== pr.head.ref)) return;
    const {sha, path} = platforms[0];
    if (/^[a-f0-9]{40}$/.test(sha) && path === platformPath + sha &&
      run.display_title === `PR #${pr.number} @ ${sha} -> ${pr.base.ref}`) return run;
    return;
  }
}

function dueAt(run, now) {
  if (run?.status !== 'completed' || run.conclusion !== 'failure' || !Number.isInteger(run.run_attempt) ||
      run.run_attempt < 1 || run.run_attempt > 50 || !(now < Date.parse(run.created_at) + 30 * day)) return;
  const delay = Math.min(30 * minute * 2 ** (run.run_attempt - 1), day);
  const due = Date.parse(run.updated_at) + delay;
  if (due <= now) return due;
}

async function recoverMacCapacity({github, context, core, now = Date.now}) {
  const repo = context.repo;
  const api = {github, repo};
  const pulls = await github.paginate(github.rest.pulls.list, {...repo, state: 'open', per_page: 100});
  const due = [];
  for (const pr of pulls) {
    const run = await latestBuild(api, pr);
    const time = dueAt(run, now());
    if (time !== undefined) due.push({pr, run, time});
  }
  due.sort((a, b) => a.time - b.time || a.pr.number - b.pr.number);

  let retries = 0;
  for (const {pr, run} of due) {
    try {
      // Include successful jobs retained from earlier attempts when only failed jobs were rerun.
      const jobs = await github.paginate(github.rest.actions.listJobsForWorkflowRun,
        {...repo, run_id: run.id, filter: 'latest', per_page: 100});
      if (!await onlyMacCapacityFailed({...api, jobs})) continue;
      const currentPR = await github.rest.pulls.get({...repo, pull_number: pr.number});
      const latest = await latestBuild(api, currentPR.data);
      if (latest?.id !== run.id || latest.run_attempt !== run.run_attempt || dueAt(latest, now()) === undefined) continue;
      await github.rest.actions.reRunWorkflowFailedJobs({...repo, run_id: run.id});
    } catch (error) {
      // The PR/run may disappear, or someone may rerun it first.
      if (![404, 409, 422].includes(error.status)) throw error;
      core.warning(`Skipped PR #${pr.number}, run ${run.id}: ${error.message}`);
      continue;
    }
    core.info(`Retried unassigned native macOS build for PR #${pr.number}, run ${run.id}, after attempt ${run.run_attempt}.`);
    if (++retries === 3) break;
  }
}

module.exports = {recoverMacCapacity, onlyMacCapacityFailed, dueAt};
