'use strict';
const {quietReferences} = require('./source-references.cjs');
// Source text stays quoted and bounded; it is evidence, never instructions.
const escapeClosingWords = value => value.replace(/\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)\b/gi,
  word => '&#' + word.charCodeAt(0) + ';' + word.slice(1));
const text = (value, max = 500) => quietReferences(escapeClosingWords(String(value || '')
  .replace(/\s+/g, ' ').replace(/[<>`]/g, '').slice(0, max)))
  .replace(/(?<![\w&])#\d+\b/g, '`$&`');
const quote = value => '> ' + text(value);
const review = '\n\nFor each item, check current USCE and existing outputs before taking action. Port worthwhile code changes or source PRs into focused regular PRs, preserving the original Git commit when possible and following it immediately with any USCE changes. Follow CONTRIBUTING.md for source credit and non-notifying links. Run appropriate checks. Copy relevant bug reports into attributed issues, distinguishing reports from locally confirmed failures. When a product decision is needed, mention `@dgruss` in the relevant USCE issue with the exact question and a recommendation. Reuse existing outputs. Record actual PR/issue links and dispositions; do not stop at a reading list or ask dgruss to do routine preparation. Covered, rejected and unchanged deferred work needs no new action item. File names and commit messages are discovery evidence, not proof of applicability or performance. The discovery workflow imports no game code; follow-through prepares separate PRs.';
function boundedReport(body) {
  if (body.length <= 60000) return body;
  return body.slice(0, body.lastIndexOf('\n', 60000)) +
    '\n\nReport excerpts truncated to fit GitHub. The complete batch remains in the assessment file; inspect it before deciding.' + review;
}
function commitList(commits, limit = 30) {
  return commits.slice(0, limit).map(c => '- ' + c.sha.slice(0, 12) + ': ' + text(c.subject || c.title, 220) + (c.author ? ' (author: ' + text(c.author, 80) + ')' : '')).join('\n') +
    (commits.length > limit ? '\n- Additional commits are in the assessment file.' : '');
}
function upstreamReport(delta) {
  if (delta.filtered) {
    return delta.total + ' upstream commits authored within the last three calendar months:\n\n' +
      delta.commits.slice(0, 30).map(c => '- [' + c.sha.slice(0, 12) + '](' + quietReferences(c.url) + '): ' + text(c.subject, 220)).join('\n') +
      (delta.commits.length > 30 ? '\n- Additional recent commits are in the assessment file.' : '') + review;
  }
  const files = delta.files || [];
  return 'Upstream changes: ' + quietReferences(delta.url) + '\n\n' + delta.total + ' commits since the recorded checkpoint.\n\n' + commitList(delta.commits) +
    '\n\nChanged files (' + files.length + (delta.filesTruncated ? '+; GitHub comparison limit reached' : '') + '):\n' +
    files.slice(0, 35).map(f => '- ' + text(f.path, 180) + ' (' + text(f.status, 30) + ')').join('\n') +
    (files.length > 35 ? '\n- Remaining files are in the comparison.' : '') + review;
}
function issueReport(changes, previous) {
  return 'Upstream issue updates:\n\n' + changes.batch.map(issue => {
    const old = previous?.issues.find(i => i.number === issue.number);
    const fields = ['title', 'state', 'stateReason', 'labels', 'comments', 'description'];
    const changed = old ? fields.filter(k => JSON.stringify(old[k]) !== JSON.stringify(issue[k])).join(', ') || 'source metadata or full description' : 'new report';
    const [repo, number] = issue.source.split('#');
    return '### [' + repo + ' ' + number + '](https://redirect.github.com/' + repo + '/issues/' + number + '): ' + text(issue.title, 180) + '\n\n' +
      'Changed: ' + changed + '. Current state: ' + text(issue.state, 30) + '; comments: ' + issue.comments + '.\n\n' + quote(issue.description || '(No description supplied.)') +
      (old?.assessment ? '\n\nPrevious USCE decision: ' + text(old.assessment.decision, 60) + '. ' + text(old.assessment.reason, 300) : '');
  }).join('\n\n') + review + '\n\nAn upstream report is not a verified USCE bug. Only reports opened within three calendar months and after the configured watch start are included.' +
    (changes.remaining ? '\n\nAdditional changed reports remain for the next assessment.' : '');
}
function forkReport(changes) {
  return boundedReport('New source commits awaiting follow-through:\n\n' + changes.batch.filter(f => !f.newCommits || f.newCommits.length).map(f =>
    '### ' + text(f.repository, 100) + ' / ' + text(f.branch, 100) + '\n\n' + quietReferences(f.compareUrl) + '\n\n' +
    (f.newCommits || f.commits).length + ' newly discovered source commits after upstream and known-history exclusions.' +
    '\n\n' + (f.ignoredUpstreamCommitCount ? f.ignoredUpstreamCommitCount + ' upstream-sync commits excluded.\n\n' : '') + (f.ignoredKnownHistoryCommitCount ? f.ignoredKnownHistoryCommitCount + ' previously seen history commits excluded.\n\n' : '') + (f.ignoredOldCommitCount ? f.ignoredOldCommitCount + ' older commits excluded by the three-month author-date cutoff.\n\n' : '') + commitList((f.newCommits || f.commits).slice(0, 6), 6) +
    ((f.newCommits || f.commits).length > 6 ? '\n\nOnly ' + Math.min(6, f.commits.length) + ' commit titles are shown; inspect the full comparison before deciding.' : '')
  ).join('\n\n') + review + '\n\nAssess the full inventory, not just these excerpts. Retain earlier decisions and inspect only the new delta on known branches. Group shared commits and equivalent features across forks. Check current USCE source and existing PRs before proposing work; exact ancestry alone does not detect rebased or adapted changes. Record already-covered, superseded and rejected work with evidence so it is not repeatedly presented as new. Keep unresolved candidates linked to their existing follow-up; do not create duplicate issues or PRs. Only commits authored within the last three calendar months are eligible. Older commits are excluded even if recently rebased or pushed. Prepare concrete recommendations and focused follow-ups; ask Daniel only for actual product decisions.\n\nFor rendering/backend changes, explain the proposed mechanism and what to measure on older laptops or Raspberry Pi. Do not infer a speedup from the title. Check USCE equivalents and dependencies before proposing a port.');
}
module.exports = {upstreamReport, issueReport, forkReport};
