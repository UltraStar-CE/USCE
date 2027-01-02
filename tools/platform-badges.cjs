'use strict';

// Exact job names from platform-builds.yml for merge groups targeting main.
const platforms = {
  Windows: ['Windows'],
  Linux: ['Linux', 'Linux (ARM64)'],
  macOS: ['MacOS (ARM)'],
};

function badges(jobs) {
  return Object.entries(platforms).map(([label, names]) => {
    const results = names.map(name =>
      jobs.find(job => job.name === 'Platforms / Build for ' + name)?.conclusion);
    let message = 'unknown', color = 'lightgrey';
    if (results.every(r => r === 'success')) {
      message = 'passing';
      color = 'brightgreen';
    } else if (results.some(r => ['failure', 'timed_out', 'startup_failure'].includes(r))) {
      message = 'failing';
      color = 'red';
    } else if (results.some(r => ['cancelled', 'abandoned'].includes(r))) {
      message = 'cancelled';
      color = 'orange';
    }
    return {schemaVersion: 1, label, message, color};
  });
}

async function publish(github, repo) {
  const {actions, git} = github.rest;
  // A retry can finish after a newer candidate. Use the latest completed main group.
  const {data: {workflow_runs: runs}} = await actions.listWorkflowRuns({
    ...repo, workflow_id: 'main.yml', event: 'merge_group', status: 'completed', per_page: 100,
  });
  const run = runs.find(r => r.head_branch?.startsWith('gh-readonly-queue/main/'));
  if (!run) throw Error('No completed main merge group');
  const jobs = await github.paginate(actions.listJobsForWorkflowRun, {
    ...repo, run_id: run.id, filter: 'latest', per_page: 100,
  });
  const tree = badges(jobs).map(badge => ({
    path: badge.label.toLowerCase() + '.json', mode: '100644', type: 'blob',
    content: JSON.stringify(badge) + '\n',
  }));
  const ref = 'heads/ci-badges';
  let parent;
  try {
    parent = (await git.getRef({...repo, ref})).data.object.sha;
  } catch (error) {
    if (error.status !== 404) throw error;
  }
  const {data: snapshot} = await git.createTree({...repo, tree});
  if (parent) {
    const {data: previous} = await git.getCommit({...repo, commit_sha: parent});
    if (previous.tree.sha === snapshot.sha) return;
  }
  const {data: commit} = await git.createCommit({
    ...repo, message: 'Platform results for build ' + run.id,
    tree: snapshot.sha, parents: parent ? [parent] : [],
  });
  if (parent) await git.updateRef({...repo, ref, sha: commit.sha, force: false});
  else await git.createRef({...repo, ref: 'refs/' + ref, sha: commit.sha});
}

module.exports = {badges, publish};
