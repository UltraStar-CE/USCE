'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const {issueReport, forkReport, upstreamReport} = require('./assessment-report.cjs');
const {validateResult} = require('./usce-automation.cjs');
test('reports expose source changes without closing referenced issues', () => {
  const issue = {number: 3, source: 'org/repo#3', title: 'Fix #4', state: 'closed', comments: 2, description: 'Crashes on exit'};
  const report = issueReport({batch: [issue]}, {issues: [{...issue, state: 'open', comments: 1, assessment: {decision: 'investigate', reason: 'needs reproduction'}}]});
  assert.match(report, /state, comments/);
  assert.match(report, /Crashes on exit/);
  assert.match(report, /needs reproduction/);
  assert.match(report, /&#70;ix `#4`/);
  validateResult(JSON.stringify({summary: report, validation: 'Not run', files: []}), 'issue');
});
test('fork excerpts stay below GitHub body limits and disclose omitted commits', () => {
  const commits = Array.from({length: 12}, () => ({sha: 'a'.repeat(40), title: 'x'.repeat(500), author: 'author'}));
  const report = forkReport({batch: Array.from({length: 20}, () => ({repository: 'a/repo', branch: 'feature', ahead: 20, behind: 4, compareUrl: 'https://github.com/a/repo/compare/a...b', commits}))});
  assert.ok(report.length < 65536);
  assert.match(report, /Only 6 commit titles/);
  assert.match(report, /Do not infer a speedup/);
});
test('upstream report includes commit subjects, file scope and incomplete coverage', () => {
  const report = upstreamReport({url: 'comparison', total: 1, commits: [{sha: 'a'.repeat(40), subject: 'Audio change'}], files: [{path: 'src/base/Audio.pas', status: 'modified'}], filesTruncated: true});
  assert.match(report, /Audio change/);
  assert.match(report, /src\/base\/Audio.pas/);
  assert.match(report, /comparison limit reached/);
});

test('entity expansion cannot exceed the final GitHub body budget', () => {
  const commits = Array.from({length: 6}, () => ({sha: 'a'.repeat(40),
    title: 'fix '.repeat(55), author: 'fix '.repeat(20)}));
  const report = forkReport({batch: Array.from({length: 20}, () => ({
    repository: 'fork/repo', branch: 'feature', ahead: 6, behind: 0,
    compareUrl: 'https://github.com/fork/repo/compare/a...b', commits}))});
  assert.ok(report.length < 65536);
  assert.match(report, /Report excerpts truncated/);
  assert.match(report, /complete batch remains in the assessment file/);
});


test('comparison links preserve upstream paths without backlinks', () => {
  const url = 'https://github.com/fix/usdx-resolve/compare/a...b';
  const commits = [{sha: 'a'.repeat(40), title: 'Fix #42', author: 'author'}];
  const fork = forkReport({batch: [{repository: 'fix/usdx-resolve', branch: 'fix',
    ahead: 1, behind: 0, compareUrl: url, commits}]});
  const upstream = upstreamReport({url, total: 1, commits, files: []});
  for (const report of [fork, upstream]) {
    assert.ok(report.includes('https://redirect.github.com/fix/usdx-resolve/compare/a...b'));
    assert.match(report, /&#70;ix `#42`/);
    assert.ok(!report.includes('https://github.com/&#'));
  }
});


test('fork reports present only novel source commits, not rediscovered history', () => {
  const old = {sha: 'a'.repeat(40), title: 'Already assessed old feature'};
  const fresh = {sha: 'b'.repeat(40), title: 'Genuinely new work'};
  const report = forkReport({batch: [{repository: 'fork/repo', branch: 'new-name',
    ahead: 99, compareUrl: 'https://github.com/fork/repo/compare/old...new',
    commits: [old, fresh], newCommits: [fresh], ignoredKnownHistoryCommitCount: 97,
    ignoredUpstreamCommitCount: 1}]});
  assert.match(report, /1 newly discovered source commits/);
  assert.match(report, /97 previously seen history commits excluded/);
  assert.match(report, /1 upstream-sync commits excluded/);
  assert.match(report, /Genuinely new work/);
  assert.ok(!report.includes(old.title));
});

test('imported issue, commit and fork excerpts do not tag users or cross-link tickets', () => {
  const title = '@somebody @dgruss @Tycorc @org/team UltraStar-Deluxe/USDX#123 #42 https://github.com/a/b/pull/7';
  const commit = {sha: 'b'.repeat(40), subject: title, author: '@author', url: 'https://github.com/a/b/commit/abc'};
  const delta = {total: 1, commits: [commit], url: 'https://github.com/a/b/compare/a...b'};
  for (const body of [
    upstreamReport(delta), upstreamReport({...delta, filtered: true}),
    forkReport({batch: [{...delta, repository: 'a/b', branch: 'test', compareUrl: delta.url}]}),
    issueReport({batch: [{source: 'a/b#7', title, description: title, comments: 0}]})
  ]) {
    assert.ok(body.includes('mention `@dgruss` in the relevant USCE issue'));
    assert.doesNotMatch(body.replace('`@dgruss`', ''), /@[\w-]|USDX#123|https:\/\/github\.com\//);
    assert.ok(body.includes('https://redirect.github.com/a/b/pull/7'));
    assert.ok(body.includes('somebody'));
    assert.ok(body.includes('`#42`'));
  }
  assert.equal(commit.subject, title);
});

test('quiet links preserve USCE tracking, assets, email, anchors and existing redirects', () => {
  const {quietReferences} = require('./source-references.cjs');
  const local = 'UltraStar-CE/Themes#59 #22 https://github.com/UltraStar-CE/USCE/pull/5 ' +
    'https://github.com/user-attachments/assets/abc name@example.org';
  assert.equal(quietReferences(local), local);
  const external = '[org/repo#5](https://github.com/org/repo/issues/5#issuecomment-42) org/repo@1234567';
  const converted = quietReferences(external);
  assert.equal(converted, '[org/repo 5](https://redirect.github.com/org/repo/issues/5#issuecomment-42) org/repo 1234567');
  assert.equal(quietReferences(converted), converted);
});
