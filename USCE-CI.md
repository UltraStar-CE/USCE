# Builds and validation

We build Windows installers and portable packages, Linux AppImages, and macOS
ARM and Intel DMGs. This retains the platform coverage inherited from USDX.
Build results identify the tested USCE revision; an upstream success does not
substitute for a passing USCE build.

## When builds run

Code, build scripts, workflows and embedded build resources run Windows, Linux
AppImage and Apple Silicon macOS builds. The Linux build runs the video clock
unit test. Release candidates also build the Intel macOS DMG and Ubuntu 22.04
package, and run video rendering and playback tests with and without libmpv.
Pull requests also run both video configurations when they change media,
rendering, video tests or the build files those tests use.
Documentation, repository banners and translation-only changes run
whitespace validation without starting platform builds or automation tests.
We do not rebuild unchanged code on a daily schedule.

The Build workflow reads the full PR diff and selects jobs using the path
definitions in `tools/ci-build-paths.json`. A rename is checked against both
the old and the new path.

## Required validation

The required `Check trailing whitespace` gate also waits for every build needed
by the changed files on the exact PR head revision. Workflow and automation
changes additionally require automation tests. Failed, cancelled or missing
required workflows block the gate. Passing results from an earlier revision
do not count.

The gate depends on the jobs in the same workflow run. GitHub schedules it
when those jobs finish, so waiting for a Mac does not tie up a Linux runner.

Every code PR requires a successful native Apple Silicon build on the standard
`macos-15` runner. If GitHub records that it could not assign the Mac before
any steps ran, a scheduled workflow can retry the failed jobs on the same
revision. It checks current PR revisions and the latest code build on `main`
twice an hour. A later documentation-only change can still leave that build
eligible. The result belongs to the original commit. Each retry starts at least
50 minutes after the previous attempt started and at least 30 minutes after
GitHub reported the failure. The latter delay doubles up to one day.
Queued and running jobs keep their place, even after 24 hours.
The PR remains blocked between attempts. An actual compiler, test or package
failure needs a fix. GitHub limits reruns to 50 and to the first 30 days of a
workflow run; an expired run needs a fresh build.

Automated candidates receive equivalent validation on their exact source
revision. Candidate build jobs run separately from publication, without shared
dependency caches or repository write access. Missing or ambiguous results do
not count as passing checks. A human reviews the results before merging.

Required validation, resolved discussions and the published approval policy
apply to maintainers too.

## Dependencies and build times

Linux AppImages use an older Debian base for compatibility and build dependencies
from source when their cache is empty. The first build can take substantially
longer than compiling the game. Successful builds on `main` populate a cache
that later PRs can restore. GitHub isolates caches saved by individual PRs.

Windows builds its DLL dependencies from pinned, checksum-verified sources in
MSYS2 UCRT64. The dependency cache is keyed by the build recipes, patches and installed
MSYS2 package versions, so compiler or runtime updates invalidate old DLLs.
A cold build takes longer; subsequent builds reuse the installed dependencies.
Dependency updates include their source versions and checksums in the PR.
