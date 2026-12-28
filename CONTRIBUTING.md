# Contributing to USCE

Help with code, translations, documentation, themes, accessibility, bug reports,
and testing is welcome. You can start small. Ask in an issue if you need help
finding the right place to make a change.

## Report a problem

Include your operating system, the exact build or commit, steps to reproduce,
expected behavior, and what happened. Add a short log or screenshot if useful.
Share only files you have permission to distribute. Search for an existing
report first.

## Propose a change

Discuss substantial changes in an issue before implementing them. For code,
follow [COMPILING.md](COMPILING.md) and [DEVELOPMENT.md](DEVELOPMENT.md).
Use a branch and open a focused PR, including for maintainer changes. Draft PRs
are welcome. Explain the problem, the resulting behavior, and what you tested.
Say clearly when you could not test a platform. Preserve compatibility and
existing copyright and license notices; include asset provenance and permission.

Explain player-facing changes in the relevant in-game help and make new controls
and settings discoverable in the interface. Keep the README short and visual.
Use existing configuration or developer references where needed; a separate
feature guide is not required for each addition.

PR submissions are not capped. Automated Codex review requests are limited to
**two per author in any rolling 24 hours**. The project owner is exempt from this
review budget. A queued review does not close or reject a contribution; it waits
for the next available review slot. Drafts and already-reviewed commits do not
receive duplicate requests. See [AUTOMATION.md](AUTOMATION.md).

Every change uses a PR. Approval and CI requirements are defined in
[GOVERNANCE.md](GOVERNANCE.md).
One independent approval is required, or two when there are more than four
active developers. Authors
cannot approve their own work. Automation cannot merge or supply an approval.

AI-assisted contributions are welcome when the contributor can explain the
change, checks its correctness and provenance, and states how AI was used.
Treat generated output as a proposal. Reviews should focus on actionable
problems, not volume.

The human responsible for a contribution must be able to **read, modify,
explain and defend its code**. We may ask for an explanation or revision during
review. If the contributor cannot plausibly demonstrate the understanding
needed to own the change, we may decline it or ask for a smaller, supported
contribution. This applies equally to code written with and without AI.
[DEVELOPMENT.md](DEVELOPMENT.md#ai-assistance-and-human-responsibility) explains
why we use AI reviews and how human responsibility applies.

## Testing candidate fixes

An automated candidate is a draft for review. A maintainer checks it and provides
a build or clear testing instructions before asking the reporter to retry.
The reporter can confirm, reject, or say they cannot test. Silence is not
confirmation. Keep the original issue open until a human records the outcome;
do not close it automatically because a PR exists or was merged.

## Working with upstream

USCE derives from [UltraStar Deluxe](https://github.com/UltraStar-Deluxe/USDX),
which builds on UltraStar by corvus5. Preserve copyright, license and change
notices. Credit the people who wrote the work.

- Prefer the original Git commit, including its ID, parents, author,
  committer, timestamps and message. Integrate it through Git ancestry and
  put any USCE adjustments in the immediately following integration or
  patch commit, under the person who made them. The original does not need
  to build on its own. Test the combined result. Keep both commits when landing.
- Check which ancestors this would bring in. If the original would restore
  discarded history or mark unrelated work as merged, explain that in the PR.
  A direct `git cherry-pick -x` can preserve the patch and author in that case,
  but creates a new ID and committer. Keep local adjustments separate.
- For a rewrite or a new implementation of an idea, credit the source by
  name and link in the description. Use the actual implementer as Git author.
  Reserve new `Co-authored-by` trailers for people who worked on the commit
  and agreed to that credit. Keep existing credits on imported commits.
- When crediting upstream work, use names or handles in inline code.
  Do not ping upstream maintainers for attribution. A commit alone does
  not establish participation in USCE. For relevant questions or reviews,
  feel free to mention `@dgruss`, `@Tycorc` or anyone who has personally
  opened, commented on or reviewed an issue or PR in this repository.
- Avoid backlinks on upstream issues and PRs. Use
  [GitHub's redirect domain](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/autolinked-references-and-urls#avoiding-backlinks-to-linked-references),
  for example `[USDX 1536](https://redirect.github.com/UltraStar-Deluxe/USDX/pull/1536)`.
  Keep ordinary USCE links. Summarize imported text without copying active
  mentions or ticket references. Leave original Git objects untouched.

For conduct concerns, read [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
