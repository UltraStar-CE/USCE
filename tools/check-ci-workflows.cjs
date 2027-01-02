'use strict';
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const workflow = name => fs.readFileSync(path.join(root, '.github/workflows', name), 'utf8');
const build = workflow('main.yml');
assert.doesNotMatch(build, /^  push:/m, 'Do not rebuild main after the queue validated it');
assert.match(build, /^  merge_group:\n    types: \[checks_requested\]$/m);
assert.match(build, /  pull_request:\n    types: \[opened, synchronize, reopened, ready_for_review\]\npermissions:/,
  'Every PR must reach the required gate, regardless of changed paths');
assert.match(build, /  platforms:\n    needs: scope\n    if: needs\.scope\.outputs\.platforms == 'true'/);
assert.match(build, /GETMAC_USAGE_TOKEN: \$\{\{ github.event_name == 'merge_group' && secrets.GETMAC_USAGE_TOKEN \|\| '' \}\}/);
const platforms = workflow('platform-builds.yml');
for (const section of ['      - id: quota\n        ', '  build_mac:\n    ']) {
  assert(platforms.includes(section + "if: github.event_name != 'pull_request'\n"));
}
assert.match(platforms, /Upload Image Artifact[\s\S]+if-no-files-found: error[\s\S]+id: verified\n +run: echo 'ok=true'/);
assert.match(workflow('platform-badges.yml'), /workflow_run.event == 'merge_group'/);
assert.match(workflow('usce-automation-check.yml'), /^on:\n  workflow_call:\npermissions:/m,
  'Automation checks must run through the same PR gate');
assert(!workflow('main.yml').includes('workflow_dispatch:'), 'Normal builds must not expose manual-only jobs');
assert(!workflow('main.yml').includes('schedule:'), 'Unchanged code must not receive daily rebuilds');
for (const file of ['main.yml', 'linux-arm.yml', 'candidate-validation.yml', 'release-candidate.yml']) {
  assert.match(workflow(file), /^concurrency:\n  group: [^\n]+\n  cancel-in-progress: false\n  queue: max\n/m,
    `${file}: keep running validation and queue pending runs`);
}
assert(!workflow('usce-agents.yml').includes('pull_request_target:'), 'Optional API jobs must not run on PRs');
assert(!workflow('candidate-validation.yml').includes('pull_request:'), 'Candidate validation is manual only');
assert(workflow('candidate-validation.yml').includes('use-caches: false'), 'Candidates must not use shared caches');
assert(workflow('platform-builds.yml').includes("process.env.USE_CACHES !== 'false'"), 'Candidate cache isolation guard missing');
assert(workflow('platform-builds.yml').includes("context.ref !== 'refs/tags/ci-validation-v7'"), 'Protected candidate tag guard missing');
const videoTriggers = /^on:\n  workflow_call:\n  pull_request:\n    types: \[opened, synchronize, reopened, ready_for_review\]\n    paths:\n((?:      - "[^"\n]+"\n)+)\npermissions:/m.exec(workflow('video.yml'));
assert(videoTriggers, 'Video validation must run on filtered PRs and by reusable workflow call');
const videoPaths = [...videoTriggers[1].matchAll(/"([^"]+)"/g)].map(([, pattern]) => pattern);
const {selected} = require('./usce-ci.cjs');
for (const file of ['src/media/UVideo_MPV.pas', 'src/base/URenderer_OpenGL.pas',
  'test/VideoSmoke.inc', 'test/run-video-smoke.py', '.github/workflows/video.yml']) {
  assert(selected(file, videoPaths), `Video validation must run for ${file}`);
}
for (const file of ['src/base/UParty.pas', 'game/languages/English.ini', 'README.md']) {
  assert(!selected(file, videoPaths), `Video validation must skip unrelated changes to ${file}`);
}
assert.match(workflow('release-candidate.yml'), /  video:\n    needs: plan\n    if: needs\.plan\.outputs\.version != ''\n    uses: \.\/\.github\/workflows\/video\.yml/, 'Release candidates must validate both video backends');
assert.match(workflow('release-candidate.yml'), /  flatpak:\n    needs: plan\n    if: needs\.plan\.outputs\.version != ''\n    uses: \.\/\.github\/workflows\/flatpak\.yml/, 'Release candidates must build Flatpaks');
assert.match(workflow('release-candidate.yml'), /  draft:\n    needs: \[plan, build, video, flatpak\]/, 'A release draft must wait for the platform, video and Flatpak results');
const releaseDownloads = workflow('release-downloads.yml');
assert.match(releaseDownloads, /^on:\n  release:\n    types: \[published\]\npermissions:\n  contents: read\njobs:/m,
  'Website download verification must run after publication with read-only permissions');
assert.match(releaseDownloads, /ref: refs\/heads\/main\n +persist-credentials: false/,
  'Website download verification must use the trusted main checkout');
assert.match(workflow('platform-builds.yml'), /  build_deb:\n    needs: resolve\n    if: inputs\.release-version != ''/, 'Ubuntu packages must build for releases only');
const linux = workflow('platform-builds.yml').split('  build_linux:\n')[1].split('  build_deb:\n')[0];
assert.match(linux, /name: Build for Linux \(ARM64\)/, 'ARM64 binaries must build in platform CI');
assert.match(linux, /env USCE_RUN_SONG_TESTS=1 USCE_RUN_PARTY_TESTS=1 [^\n]*make build\n/,
  'Run song and Party tests when compiling Linux binaries, before release packaging');
assert.match(linux, /name: Build and verify release AppImage\n        if: inputs\.release-version != ''/, 'AppImages must build for releases only in platform CI');
assert(!workflow('flatpak.yml').includes('pull_request:'), 'Flatpak packaging is release or manual only');
assert(!workflow('linux-arm.yml').includes('pull_request:'), 'The experimental ARM packaging workflow is manual only');
for (const [file, job] of [['upstream-tracking.yml', 'track'], ['usce-agents.yml', 'publish']]) {
  assert(workflow(file).includes('  ' + job + ':\n    concurrency:\n      group: usce-pr-publication\n      cancel-in-progress: false\n      queue: max'), `${file}: bot publishers must share the publication lock`);
}
assert(!fs.existsSync(path.join(root, '.github/workflows/pr-cap.yml')), 'PR submissions must not be capped');
console.log('Workflow filters, required validation and candidate isolation agree.');
