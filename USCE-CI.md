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

Every code PR requires a successful native Apple Silicon build. Builds use
`getmac-sequoia` by default. The Linux resolver reads the current billing
period from GetMac with the project-scoped, read-only `GETMAC_USAGE_TOKEN`
Actions secret. Missing credentials (including fork PRs), invalid responses,
timeouts and busy runners all keep GetMac selected.

Only confirmed exhaustion selects GitHub-hosted Macs. In that case retries
rotate through `macos-15`, `macos-26` and `xcode-27`. Releases stay on
`macos-15` during that fallback. Re-run all jobs to refresh the quota
decision after a billing reset. A failed-job retry reuses the resolver output.
When GitHub confirms it could not assign a Mac and the other required jobs
passed, the Build workflow shows `Waiting for native macOS`. The required
check stays expected, so the PR cannot merge. Choose **Re-run failed jobs**
to retry the Mac on the same revision. Windows and Linux keep their results.
The wait uses no runner between attempts.

After either of the first two failed PR builds, the recovery workflow checks
the completed attempt against the latest run for the same open PR. If GitHub
confirmed an unassigned Mac and all other required jobs passed, it retries
the failed jobs immediately on the next runner label. The required check
still waits for a successful native build.

As a fallback, a scheduled workflow checks open PRs and the latest code build on `main`
twice an hour. It leaves queued and running builds alone. After a confirmed
allocation failure, a run is eligible once 30 minutes have elapsed since the
attempt started. Each scheduled pass retries up to three eligible builds,
oldest first. The delay stays the same on later attempts.
A documentation-only update to `main` keeps the preceding code build eligible.

The normal `main` build populates the cache for the selected runner. Each host
version has its own compiled caches. Libraries are saved before FPC builds
and both caches survive later packaging failures. PR caches remain local
to their PR. Protected candidate builds use no shared caches.

On a compiled dependency cache miss, the Mac build checks the source
archives against their pinned SHA-256 digests and caches the downloads before
compilation. The archives can be reused across Mac runner versions and CPU
targets. If GitHub fails or sends incorrect data, the build can fetch OpenCV
from Fossies and PortAudio from Debian. Each source has a pinned SHA-256.
When updating either dependency, verify the mirror matches the new source
tree or remove the mirror and its digest together.

New validation runs queue separately or wait in the workflow's pending queue.
They leave running jobs and earlier queued jobs in place.

The required check can stay expected throughout an outage lasting 24 hours
or longer. Compiler, test and package failures go directly to the required
check. GitHub allows up to 50 reruns in the first 30 days of a workflow run.
After that, the PR needs a fresh build.

Automated candidates receive equivalent validation on their exact source
revision. Candidate build jobs run separately from publication, without shared
dependency caches or repository write access. Missing or ambiguous results do
not count as passing checks. A human reviews the results before merging.

Dispatch `candidate-validation.yml` at the protected `ci-validation-v6` tag
and supply the candidate revision as its `ref` input. Both the build workflow
and status publisher come from the tag. Before starting any builds the resolver
checks those files against the default branch. For example, an older Windows
workflow can compile a candidate but omit files its installer now requires.

When the resolver reports a stale validator, update the exact tag name in the
two workflows, their checks and this guide in a reviewed PR. Extend the
`Immutable candidate validation runner` ruleset to protect the new tag before
creating it at the reviewed default-branch commit. Dispatch a fresh validation
using that tag. Keep earlier tags at their original commits.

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
