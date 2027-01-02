# Builds and validation

We build Windows installers and portable packages, Linux AppImages, and macOS
ARM and Intel DMGs. This retains the platform coverage inherited from USDX.
Build results identify the tested USCE revision; an upstream success does not
substitute for a passing USCE build.

## When builds run

Code PRs build Windows and Linux (x86-64 and ARM64). The PR workflow uses
`tools/ci-build-paths.json` and checks both names when a file moves. It runs
video backend checks on relevant changes. Documentation and translation
changes can skip platform builds during review.

The merge queue tests each candidate against the latest `main` on Windows,
Linux and Apple Silicon. The README badges show the latest completed queue
build. Merging does not start a second build on `main`. Releases still build
all platforms, including Intel macOS, the Ubuntu packages and both video
configurations.

Configure the queue on `main` with rebase, one concurrent build, minimum and
maximum group size one, and successful checks required for every entry. Allow
time for cold caches and runner retries. Require `Check trailing whitespace`
on PRs and merge groups. Once the queue is required, remove the separate
up-to-date requirement for `main`. Keep the review and linear history rules.

`` Required validation

The `Check trailing whitespace` job checks the required results for the
event revision. A merge group must build the complete candidate. The Mac
job confirms that it verified and uploaded the DMG before the gate can pass.
PR results cannot replace queue builds.

Builds use
`getmac-sequoia` by default. The Linux resolver reads the current billing
period from GetMac with the project-scoped, read-only `GETMAC_USAGE_TOKEN`
Actions secret. Missing credentials, invalid responses,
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

After each of the first two allocation failures the recovery workflow checks
that the queue still targets the same branch, SHA and run attempt. If every
other check passed, it retries only the failed jobs. A scheduled check every
30 minutes handles longer outages while the group is still live. If the
queue timeout expires, requeue the PR after capacity recovers.

GitHub scopes caches to refs. A fresh queue ref may start cold. Protected
candidate builds use no shared caches.

On a compiled dependency cache miss, the Mac build checks the source
archives against their pinned SHA-256 digests and caches the downloads before
compilation. The archives can be reused across Mac runner versions and CPU
targets. If GitHub fails or sends incorrect data, the build can fetch OpenCV
from Fossies and PortAudio from Debian. Each source has a pinned SHA-256.
When updating either dependency, verify the mirror matches the new source
tree or remove the mirror and its digest together.

New validation runs queue separately or wait in the workflow's pending queue.
They leave running jobs and earlier queued jobs in place.

Automated candidates receive equivalent validation on their exact source
revision. Candidate build jobs run separately from publication, without shared
dependency caches or repository write access. Missing or ambiguous results do
not count as passing checks. A human reviews the results before merging.

Dispatch `candidate-validation.yml` at the protected `ci-validation-v7` tag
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
longer than compiling the game. GitHub isolates caches saved by individual PRs.

Windows builds its DLL dependencies from pinned, checksum-verified sources in
MSYS2 UCRT64. The dependency cache is keyed by the build recipes, patches and installed
MSYS2 package versions, so compiler or runtime updates invalidate old DLLs.
A cold build takes longer; subsequent builds reuse the installed dependencies.
Dependency updates include their source versions and checksums in the PR.
