### Other changes

- The README now recommends referencing the action by the commit SHA of a release, with the version in a trailing comment, rather than by the floating `v1` tag, and shows how to let Dependabot keep the pin current.
- The `Release` workflow builds and checks in one job and publishes from a second job that runs in the `release` environment after a reviewer's approval. That job moves the floating major tag with plain `git` and a deploy key, replacing `nowactions/update-majorver`. A release tag must have the form `vX.Y.Z` and point to a commit on `main`. The job only moves the major tag forward, and leaves an existing GitHub release for the tag as it is.
- Dependabot pull requests are no longer merged automatically. The `dependabot-auto-merge` and `dependabot-label` workflows are removed, and a maintainer reviews and merges each update.
- The workflows reference actions by commit SHA.
- The `token-smoke-test` CI job no longer runs on Dependabot pull requests, where `dist/` has just been rebuilt from unreviewed dependency updates. It still runs on `main` after the merge.
- The `Rebuild dist/ for Dependabot PRs` workflow authenticates as a GitHub App dedicated to this repository, with only the Contents permission. Its configuration is now the `DIST_BUILD_APP_CLIENT_ID` variable and the `DIST_BUILD_APP_PRIVATE_KEY` Dependabot secret, replacing `CI_GH_APP_CLIENT_ID` and `CI_GH_APP_PRIVATE_KEY`. It runs only for Dependabot pull requests that update npm dependencies, so an updated action never runs with the App's private key before a maintainer has reviewed it.
