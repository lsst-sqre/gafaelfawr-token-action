---
name: release
description: Releases a new version of the lsst-sqre/gafaelfawr-token-action action — collects the changelog on a pull request for the user to review, tags vX.Y.Z on main, waits for the user to approve the release environment, then updates the pinned SHAs in the README. Use when asked to release, cut or prepare a version, collect the changelog, tag a release, or update the README pins after a release in this repo.
---

# Release

A release is two pull requests around one tag. "Releasing" in `README.md`
describes the workflow and the repository settings behind it; this is the
order to work in.

Work from a clone of `lsst-sqre/gafaelfawr-token-action` with `gh` signed in as a
repository administrator (only an administrator can create a version tag).
Ask the user for the Jira ticket if they have not named one: branches are
`tickets/DM-XXXXX-…`, and pull request titles start with `DM-XXXXX:`.

The user reviews the release pull request. Open it, then wait: they may
change the wording of the changelog, merge it themselves, or tell you to
merge it. Merge it without waiting only when the user has asked to
**auto-run** the release, which is usual for a release that only updates
dependencies. Auto-run covers that merge and nothing else: every check still
has to pass.

Being asked to release covers pushing the tag, once the release pull request
is merged and the checks of step 3 pass, and opening and merging the README
pull request after the release. If a check fails, stop and tell the user: do
not merge or tag around it. Never approve the `release` environment yourself.
That approval is the human check on the release.

## 1. Collect the changelog on a pull request

1. Run `.claude/skills/release/scripts/unreleased.sh`. It lists the
   changelog fragments, the shipped files (`action.yml`, `dist/`) that
   differ from the last release, and each bundled package whose version
   changed. With no fragments and no shipped file changed, there is nothing
   to release.
2. Branch from `origin/main` as `tickets/DM-XXXXX-release-X.Y.Z`. Dependabot
   pull requests add no fragment, so write one now for the bundled packages
   the fragments do not cover (`changelog.d/<date>_dependencies.md`, under
   `### Other changes`), one entry per package: "The action bundles version
   6.30.0 of the `undici` package, up from 6.29.1." Name the package in
   backticks, give the version in the last release and the one now, and say
   what a user of the action will notice, security fixes included.
   `check-release.sh` reads a version as belonging to one name: the name it
   follows, or the name that a "version X of" leads up to. One version for
   two names ("version 3.1.0 of `@actions/core` and `@actions/exec`") does
   not pass. Do the same for a shipped file that changed with no fragment to
   explain it.
3. Choose the version from the fragments: a "Backwards-incompatible
   changes" entry is a new major version, a "New features" entry a minor
   one, anything else a patch. Run `uvx scriv collect --version X.Y.Z`, then
   edit the new section of `CHANGELOG.md`. scriv only concatenates the
   fragments: join the lists it leaves under one heading (it separates them
   with a blank line), and rewrite entries that describe the same thing
   twice, such as two updates of one dependency. The section becomes the
   release notes, word for word.
4. Commit as `Collect changelog for X.Y.Z`.
5. Run `.claude/skills/release/scripts/check-release.sh X.Y.Z HEAD` and fix
   what it reports. It reads the commit, not the working tree, so commit
   each fix before running it again.
6. Open a pull request titled `DM-XXXXX: Prepare the X.Y.Z release`. Give
   the user its link and the release notes that `check-release.sh` printed.

## 2. Wait for the user's review, then merge

Unless the release is auto-run, stop here. One of three things follows:

- The user merges the pull request themselves. Go on to step 3.
- The user tells you to merge it.
- The user changes the wording, or asks you to. Run
  `check-release.sh X.Y.Z HEAD` on the branch again after every change,
  once the change is committed.

Before you merge, whether told to or on auto-run:

- `build` and `token-smoke-test` both pass.
- The date in the changelog heading is today's. If the day has changed since
  the changelog was collected, update the date on the branch.
- If `main` has moved, rebase the branch; do not use "Update branch". If the
  rebase changes the release notes, show them to the user again unless the
  release is auto-run.

Then `gh pr merge <n> --merge --delete-branch` (merge commits only).

`token-smoke-test` is the only end-to-end run of the bundled action, and
Dependabot pull requests skip it, so this run is the test of every
dependency update in the release. If it fails because the roundtable-dev
Gafaelfawr is unreachable and not because of the action, ask the user whether
to wait.

## 3. Tag, and ask for the approval

1. Run `.claude/skills/release/scripts/check-release.sh X.Y.Z`. It checks
   `origin/main`: the changelog, the date, that the tag is new, and CI. The
   date in the heading is the day the tag is pushed. If the merge happened
   on an earlier day, fix the date with another pull request first, under
   the same rule as step 2: the user reviews it unless the release is
   auto-run.
2. Tag the commit by name, never whatever is checked out:

   ```sh
   git fetch origin && git tag vX.Y.Z origin/main && git push origin vX.Y.Z
   ```

   A version tag cannot be moved or deleted. A tag on the wrong commit uses
   up that version.
3. Find the `Release` run (`gh run list --workflow release.yml --limit 1`),
   wait for its `verify` job to pass, and give the user the run's URL with
   the request to approve the `release` environment (**Review
   deployments**). If `verify` fails, nothing has been published: fix the
   cause on `main` and release the next patch version.
4. After the approval, wait for the run to finish, then confirm the result:

   ```sh
   git ls-remote --tags origin 'v*'    # vX and vX.Y.Z are the same commit
   gh release view vX.Y.Z --json url,isDraft
   ```

## 4. Update the README pins on a second pull request

The README's examples pin the action to the commit of the latest release,
which exists only now.

1. Branch from `origin/main` as `tickets/DM-XXXXX-readme-pin-X.Y.Z` and run
   `.claude/skills/release/scripts/pin-readme.sh vX.Y.Z`.
2. Read the diff: only the pinned SHAs, their version comments and the
   `gh api …/commits/vX.Y.Z` example change. For a new major version, also
   change the `vN` floating tag in the prose by hand.
3. Commit as `Pin the README examples to the X.Y.Z release` and open a pull
   request titled `DM-XXXXX: Pin the README examples to the X.Y.Z release`.

## 5. Merge it

Merge this pull request yourself when `build` passes, with the same command
as step 2, whether or not the release is auto-run. It changes no code, so a
smoke test that cannot reach the roundtable-dev Gafaelfawr does not hold it
back.
