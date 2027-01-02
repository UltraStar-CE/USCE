'use strict';

const {onlyMacCapacityFailed} = require('./macos-capacity.cjs');
const minute = 60_000;
const day = 24 * 60 * minute;
const gate = 'Check trailing whitespace';
const waiting = 'Waiting for native macOS';
const classifier = 'Identify native macOS allocation failure';

const queue = 'gh-readonly-queue/main/';

function eligible(run, repository) {
  return run?.event === 'merge_group' && run.path === '.github/workflows/main.yml' &&
    run.head_repository?.id === repository.id && Number.isSafeInteger(repository.id) &&
    Number.isSafeInteger(run.id) && run.id > 0 && /^[a-f0-9]{40}$/.test(run.head_sha) &&
    run.head_branch?.startsWith(queue);
}

async function retryableRun({github, repo, jobs}) {
  if (!await onlyMacCapacityFailed({github, repo, jobs})) return false;
  const other = jobs.filter(job => !job.name.startsWith('Platforms / '));
  if (other.some(job => job.status !== 'completed' || !['success', 'skipped'].includes(job.conclusion))) return false;
  // A failed required check evicts the candidate. Only retry while GitHub
  // is waiting on the missing check for exactly this group.
  return !other.some(job => job.name === gate) &&
    ['Select PR checks', 'Whitespace and bundled theme', 'Automation / Check automation boundaries',
      waiting, classifier].every(name => {
      const matches = other.filter(job => job.name === name);
      return matches.length === 1 && matches[0].conclusion === 'success';
    });
}

function dueAt(run, now, completed) {
  if (run?.status !== 'completed' || !['failure', 'cancelled'].includes(run.conclusion) || !Number.isInteger(run.run_attempt) ||
      run.run_attempt < 1 || run.run_attempt > 50) return;
  const [created, started, updated] = [run.created_at, run.run_started_at, run.updated_at]
    .map(value => typeof value === 'string' ? Date.parse(value) : NaN);
  if (!(created <= started && started <= updated && updated <= now && now < created + 30 * day)) return;
  // Try each remaining Mac label once before falling back to scheduled backoff.
  if (completed) {
    if (run.id === completed.id && run.run_attempt === completed.run_attempt && run.run_attempt <= 2 &&
        run.event === 'merge_group' && run.conclusion === 'failure') return updated;
    return;
  }
  // A capacity miss typically consumes half of the 30-minute schedule already.
  const due = started + 30 * minute;
  if (due <= now) return due;
}

async function recoverMacCapacity({github, context, core, now = Date.now}) {
  const {repo, payload: {repository}} = context;
  const {actions, git} = github.rest;
  const completed = context.eventName === 'workflow_run' ? context.payload.workflow_run : null;
  if (context.eventName !== 'schedule' &&
      (context.eventName !== 'workflow_run' || !eligible(completed, repository))) return;
  // Build concurrency is one. Never search backwards for a superseded candidate.
  const latest = async () => {
    const {data} = await actions.listWorkflowRuns({...repo, workflow_id: 'main.yml',
      event: 'merge_group', per_page: 100});
    return data.workflow_runs.find(run => run.head_branch?.startsWith(queue));
  };
  const run = await latest();
  if (!eligible(run, repository) || dueAt(run, now(), completed) === undefined) return;
  const jobs = await github.paginate(actions.listJobsForWorkflowRun,
    {...repo, run_id: run.id, filter: 'latest', per_page: 100});
  if (!await retryableRun({github, repo, jobs})) return;
  const fresh = await latest();
  if (fresh?.id !== run.id || fresh.run_attempt !== run.run_attempt ||
      fresh.head_sha !== run.head_sha || fresh.head_branch !== run.head_branch ||
      dueAt(fresh, now(), completed) === undefined) return;
  try {
    const {data: ref} = await git.getRef({...repo, ref: 'heads/' + run.head_branch});
    if (ref.object.sha !== run.head_sha) return;
    await actions.reRunWorkflowFailedJobs({...repo, run_id: run.id});
    core.info('Retried unassigned native macOS build in queue run ' + run.id);
  } catch (error) {
    // The queue may already have moved on or the run was retried manually.
    if (![404, 409, 422].includes(error.status)) throw error;
  }
}

module.exports = {recoverMacCapacity, dueAt};
