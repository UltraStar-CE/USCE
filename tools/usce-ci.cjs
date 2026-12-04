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

function validationScope(files) {
  return {
    lint: files.some(path => !path.startsWith('doc/')),
    platforms: files.some(path => selected(path, scope.build)),
    automation: files.some(path => selected(path, scope.automation)),
  };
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

if (require.main === module) {
  const files = pullRequestFiles(process.argv[2], process.argv[3]);
  for (const [name, required] of Object.entries(validationScope(files))) {
    console.log(`${name}=${required}`);
  }
}

module.exports = {selected, validationScope, pullRequestFiles, workflowJob};
