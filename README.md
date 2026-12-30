# lsst-sqre/gafaelfawr-token-action

Obtain a Rubin Science Platform or Roundtable access token from a GitHub Actions run.
With this action, your GitHub Repo identifies itself to Gafaelfawr using the OIDC token that GitHub provides in an Actions run.
If your repository is registered with Gafaelfawr (the auth service), the action obtains a short-term access token.
This method of authentication avoids storing Gafaelfawr tokens in GitHub Actions secrets.
Note that the action always authenticates as a service; user authentication is not currently supported.

For technical details, see [SQR-120: GitHub Actions OIDC token exchange in Gafaelfawr](https://sqr-120.lsst.io).

## Quick start

```yaml
jobs:
  call-service:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write # lets the action authenticate to Gafaelfawr
    steps:
      - uses: actions/checkout@v7

      - name: Get a Gafaelfawr token
        id: gafaelfawr
        uses: lsst-sqre/gafaelfawr-token-action@3a6b364dc51542333a0f0f556b4951d3c41629f0 # v1.0.0
        with:
          base-url: https://roundtable.lsst.cloud
          scopes: exec:linkcheck

      - name: Call a service
        env:
          GAFAELFAWR_TOKEN: ${{ steps.gafaelfawr.outputs.token }}
        run: |
          curl -fsS -H "Authorization: Bearer $GAFAELFAWR_TOKEN" \
            https://roundtable.lsst.cloud/<service>/<route>
```

No token or secret is stored in the repository.
The repository must be registered with the environment's Gafaelfawr first (see [Requirements](#requirements)).

The examples pin the action to the commit of a release rather than to a tag (see [Pinning the action](#pinning-the-action)).

The token can also be passed to another action through its inputs:

```yaml
      - uses: example/some-action@v1
        with:
          token: ${{ steps.gafaelfawr.outputs.token }}
```

## Pinning the action

Reference the action by the full commit SHA of a release, with the version in a trailing comment:

```yaml
- uses: lsst-sqre/gafaelfawr-token-action@3a6b364dc51542333a0f0f556b4951d3c41629f0 # v1.0.0
```

The step runs in a job that holds `id-token: write`, so it should run exactly the code that was reviewed for that release. A commit SHA names one immutable commit. The floating major tag (`v1`) moves with every release, and `lsst-sqre/gafaelfawr-token-action@v1` picks up each new release without a change in your repository.

The SHA of each release is the commit its `vX.Y.Z` tag points to, shown on the [releases page](https://github.com/lsst-sqre/gafaelfawr-token-action/releases) and by:

```sh
gh api repos/lsst-sqre/gafaelfawr-token-action/commits/v1.0.0 --jq .sha
```

Let Dependabot keep the pin current. With the version comment in place it updates the SHA and the comment together:

```yaml
# .github/dependabot.yml
version: 2
updates:
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "monthly"
```

## Inputs

| Input      | Required | Default                | Description |
| ---------- | -------- | ---------------------- | ----------- |
| `base-url` | yes      | —                      | Base URL of the Phalanx environment to get a token for, such as `https://roundtable.lsst.cloud` or `https://data.lsst.cloud`. Only the origin is used; any path is ignored. |
| `scopes`   | no       | every scope of the project | Scopes to request for the token, separated by spaces, commas, or newlines. They must be a subset of the scopes of the repository's GitHub project in Gafaelfawr. |
| `audience` | no       | the origin of `base-url` | Audience of the GitHub OIDC ID token. Set it only if the environment's administrators configured Gafaelfawr with a non-default audience. |

Request only the scopes that the job needs, so that a token that leaks from one job cannot be used for everything the repository is allowed to do:

```yaml
      - uses: lsst-sqre/gafaelfawr-token-action@3a6b364dc51542333a0f0f556b4951d3c41629f0 # v1.0.0
        id: gafaelfawr
        with:
          base-url: https://roundtable.lsst.cloud
          scopes: |
            write:docverse
            exec:linkcheck
```

A request for a scope that the project does not grant fails the step rather than returning a token with fewer scopes.

## Outputs

| Output       | Description |
| ------------ | ----------- |
| `token`      | The Gafaelfawr token. Present it to services as a bearer token. |
| `scopes`     | Space-separated scopes the token carries, as reported by Gafaelfawr. |
| `expires-in` | Lifetime of the token in seconds, counted from when it was issued. |
| `expires-at` | Time at which the token expires, as an ISO 8601 UTC timestamp such as `2026-11-27T19:30:00.000Z`. |

The lifetime of the token is set by the GitHub project in Gafaelfawr (one hour by default) and cannot be requested by the workflow.
A job that runs longer than that can run the action again to get a new token.

**The token is available only within the job that ran the action.**
The action registers the token as a secret, so GitHub masks it in the job log and refuses to pass it between jobs as a job output.
Run the action in each job that needs a token instead; each job then needs `id-token: write`.

## How it works

On each run the action:

1. requests an [OIDC ID token](https://docs.github.com/en/actions/concepts/security/openid-connect) from GitHub with the environment's base URL (the origin of `base-url`) as its audience;
2. locates Gafaelfawr through the environment's [Repertoire](https://repertoire.lsst.io) service discovery document (`/repertoire/discovery` on the same origin), falling back to `/auth/api/v1` on that origin if discovery is unavailable or does not list Gafaelfawr;
3. exchanges the ID token at Gafaelfawr's `github/token` endpoint for a short-lived [Gafaelfawr](https://gafaelfawr.lsst.io) token;
4. masks the token in the job log and sets it as the `token` output.

The minted token belongs to the bot user of the repository's GitHub project in Gafaelfawr (by default `bot-gh-<owner>-<repo>`) and otherwise behaves like a service token.
Services that authorize individual users, rather than only checking scopes, must grant access to that bot user.

The action is a native JavaScript action that runs on the runner's Node 24, so it works on any runner operating system and needs no `curl` or `jq`.

## Requirements

- The job must grant `id-token: write`. Grant it on the job rather than the whole workflow so other jobs cannot mint tokens. Setting `permissions` drops every permission not listed, so keep `contents: read` if the job checks out the repository.
- The repository must have a **GitHub project** registered in the Gafaelfawr of the target environment, granting the scopes the workflow requests. Registration is done by the environment's administrators (or by Templatebot for repositories it creates); see [GitHub Actions token exchange](https://gafaelfawr.lsst.io/user-guide/github-actions.html) in the Gafaelfawr documentation. A project can restrict the workflow file, Git ref, and GitHub environment that may obtain a token.
- Each Phalanx environment has its own registry. A workflow that calls services in two environments runs the action twice, once for each `base-url`, and the repository must be registered in both.
- The repository must be public, because Gafaelfawr looks it up through the GitHub API without credentials.

A job that calls a reusable workflow presents that reusable workflow's path in its ID token, so a project that restricts the workflow must name the reusable workflow.

`pull_request` runs from forks never receive an ID token, so the action cannot run for them.
Skip the job for forks with a condition such as:

```yaml
    if: github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository
```

## Troubleshooting

| Error from the step | Cause and fix |
| ------------------- | ------------- |
| `GitHub did not make an OIDC ID token available to this job` | The job lacks `id-token: write`, or it is a `pull_request` run from a fork. |
| `<owner>/<repo> is not authorized to get a Gafaelfawr token …` | No enabled GitHub project in Gafaelfawr matches the run: the repository is not registered in that environment, or the project's workflow, ref, or environment constraints do not match. The message includes the values Gafaelfawr saw in the ID token; send it to the environment's administrators. |
| `… does not grant every scope requested by the scopes input` | The repository is registered, but its project lacks one of the requested scopes. The message names the refused scopes. Request fewer scopes or ask the administrators to add them. |
| `… rejected this job's GitHub OIDC ID token` | Gafaelfawr could not verify the ID token, most often because the environment expects a different audience. Set the `audience` input to the value the administrators configured. |
| `GitHub Actions token exchange is not available …` | `base-url` points at an environment whose Gafaelfawr does not have the token exchange enabled. |
| `Gafaelfawr … could not complete the token exchange (HTTP 5xx)` | Gafaelfawr or GitHub's signing-key endpoint was temporarily unavailable. Re-run the job. |

## Development

```bash
pnpm install
pnpm test             # vitest
pnpm typecheck        # tsc --noEmit
pnpm lint             # biome check .
pnpm build            # bundle to dist/ via esbuild (scripts/build.mjs)
```

The repository commits the bundled `dist/`, because GitHub runs the action straight from the repository. CI rebuilds it and runs `git diff --exit-code` to fail PRs that haven't been updated.

CI also runs an end-to-end smoke test (`token-smoke-test` in `ci.yml`): it executes the action from the checkout's committed `dist/` against roundtable-dev's Gafaelfawr, then presents the token to Gafaelfawr's `token-info` route to check that it authenticates as this repository's bot user with the scopes and expiration the action reported. It depends on a GitHub project for `lsst-sqre/gafaelfawr-token-action` registered in roundtable-dev's Gafaelfawr, but not on which scopes that project grants. Fork PRs skip the job because they never receive an ID token. Dependabot PRs skip it as well: their `dist/` has just been rebuilt from updated dependencies that nobody has reviewed, and the job can request an ID token. The updated bundle gets its end-to-end run on `main` after the merge, and again on the pull request that prepares the next release.

### Dist build GitHub App

One Dependabot automation workflow authenticates as a GitHub App rather than the default `GITHUB_TOKEN`. The App is dedicated to this repository: it is installed here only and holds the **Contents: Read and write** repository permission and nothing else. The workflow mints a short-lived App token via [`actions/create-github-app-token`](https://github.com/actions/create-github-app-token), limited to `contents: write` on this repository:

- **`dependabot-build.yml`** rebuilds `dist/` on a Dependabot PR that updates npm dependencies and pushes the result back to the PR branch. It does not run on `github-actions` updates, which cannot change `dist/`, so that an updated action is never run beside the App's private key before a maintainer has reviewed it. The push is made with the App token so that it re-triggers CI, which a `GITHUB_TOKEN` push would not. The build and the push are separate jobs: `rebuild-dist` runs the freshly bumped dependencies with a read-only token and no secrets, and `push-dist` mints the App token and commits the uploaded bundle without running any dependency code.

Dependabot PRs are not merged automatically. Once CI is green a maintainer reviews the update, including the rebuilt `dist/`, and merges it. `token-smoke-test` is skipped on these PRs, so check that it passes in the `CI` run on `main` after the merge: that is the first end-to-end run of the updated bundle.

**Required configuration.** The App is identified by a non-sensitive client ID and authenticated with a private key:

| Name | Kind | Used by |
| ---- | ---- | ------- |
| `DIST_BUILD_APP_CLIENT_ID` | Actions **variable** (`vars`) | `dependabot-build.yml` (variables are available in Dependabot-triggered runs) |
| `DIST_BUILD_APP_PRIVATE_KEY` | **Dependabot** secret | `dependabot-build.yml` (Dependabot `pull_request` context) |

The private key is stored only in the Dependabot secret store, which is the one a Dependabot-triggered workflow reads. No workflow reads it from the Actions secret store.

Keep the App to this one job. Do not install it on other repositories, do not give it further permissions, and do not add it to a ruleset's bypass list: the floating `vX` tag is moved by a separate release App whose key is held by the `release` environment (see [Release configuration](#release-configuration)), not by this App. Do not point the workflow at an App that is shared with other repositories or services.

To create the App (an organization owner does this once):

1. In the organization settings, open **Developer settings > GitHub Apps > New GitHub App**.
2. Give it a name that says what it is for, such as `gafaelfawr-token-action-dist-build`, and use this repository's URL as the homepage. Turn the webhook off.
3. Under **Repository permissions**, set **Contents** to **Read and write**. Leave everything else at **No access**.
4. Choose **Only on this account**, create the App, and generate a private key.
5. Install the App on the organization with **Only select repositories**, selecting this repository alone.
6. Store the configuration, then delete the downloaded key file:

   ```sh
   gh variable set DIST_BUILD_APP_CLIENT_ID --repo lsst-sqre/gafaelfawr-token-action --body '<client id from the App settings page>'
   gh secret set DIST_BUILD_APP_PRIVATE_KEY --repo lsst-sqre/gafaelfawr-token-action --app dependabot < <downloaded key>.pem
   ```

The `push-dist` job starts with a "Show App private key fingerprint" step that prints the SHA256 fingerprint of the key it read, in the log and the job summary. It is the same `SHA256:…` value that GitHub lists for each private key on the App's settings page, so a key can be matched there when it needs to be revoked or rotated. The fingerprint is a hash of the public half of the key and is not sensitive.

### Releasing

Changelog fragments accumulate in `changelog.d/` as work merges, and are collected into `CHANGELOG.md` with [scriv](https://scriv.readthedocs.io) as a prerequisite of each release. The scriv configuration lives in `changelog.d/scriv.ini`.

1. Each PR adds a `changelog.d/<date>_<topic>.md` fragment summarizing its change (`uvx scriv create` scaffolds one from the template). Dependabot PRs do not: their updates are written into the changelog when the release is prepared. `.claude/skills/release/scripts/unreleased.sh` lists each bundled package whose version changed since the last release.
2. When ready to release, on a branch run:

   ```sh
   uvx scriv collect --version X.Y.Z
   ```

   This moves the fragments into a new `## X.Y.Z (date)` section at the top of `CHANGELOG.md` and deletes them. Review and edit the section as needed, then open a pull request. Wait for its `token-smoke-test` check before merging to `main`: Dependabot PRs skip that job, so this is the end-to-end test of the dependency updates in the release.
3. Tag `vX.Y.Z` on `main` and push the tag with `git`, naming the commit so that it does not depend on what is checked out (`git fetch origin && git tag vX.Y.Z origin/main && git push origin vX.Y.Z`). The tag must have exactly that form and point to a commit on `main`, and only a repository administrator can create it. A version tag cannot be moved or deleted afterwards, so a tag on the wrong commit uses up that version. Do not create the tag by publishing a release from the Releases page: that release is public and permanent before `verify` or the approval has happened. The `Release` workflow then runs two jobs:
   - `verify` rebuilds and verifies that `dist/` matches `src/`, and verifies that no uncollected fragments remain in `changelog.d/` and that `CHANGELOG.md` has a non-empty `## X.Y.Z` section, failing the release otherwise;
   - `release` waits for approval in the `release` environment, then moves the floating `vX` tag to the tagged commit and creates a GitHub Release using the changelog section as the notes. It moves `vX` forward only: it stops if `vX` points to a commit that is not an ancestor of the tagged one, so approving an older release late, or re-running an old run, cannot take `vX` back. If a GitHub Release already exists for the tag, the job leaves it as it is and still moves `vX`.
4. Approve the `release` job from the workflow run page (**Review deployments**).
5. Update the pinned SHA in this README's examples to the new release, on a pull request. `.claude/skills/release/scripts/pin-readme.sh vX.Y.Z` rewrites them.

The `release` skill in `.claude/skills/release/` takes Claude Code through these steps, and its `check-release.sh X.Y.Z` script runs the changelog checks of the `verify` job before the tag is pushed.

Release tags are permanent: a tag ruleset blocks moving or deleting `vX.Y.Z` tags, and releases are immutable. If a release is wrong, fix it in a new version.

#### Release configuration

The `release` job runs no code from the repository or its dependencies; the build and the checks happen in `verify`, which has a read-only token and no secrets. The pieces it depends on are repository settings:

| Setting | Purpose |
| ------- | ------- |
| `release` environment | Required reviewer, no administrator bypass, deployments limited to `v*.*.*` tags. |
| `RELEASE_APP_CLIENT_ID` variable and `RELEASE_APP_PRIVATE_KEY` secret of the `release` environment | Client ID and private key of the release GitHub App, used only to push the floating `vX` tag. The key is readable only by a job running in the environment, so only after approval. |
| Release GitHub App | Dedicated to the `release` job: installed on this repository only, with the **Contents: Read and write** repository permission and nothing else. It is a different App from the [dist build App](#dist-build-github-app), whose key is readable without an approval. |
| Tag ruleset for `vX.Y.Z` | Blocks updating and deleting version tags, with no bypass. |
| Tag ruleset for creating `vX.Y.Z` | Restricts creating version tags to repository administrators. A tag selects the `release.yml` that runs and is what Dependabot offers to consumers, so no other credential with write access (the dist build App, the release App, a workflow's `GITHUB_TOKEN`) may add one. It is a separate ruleset so that its bypass does not extend to updating or deleting. |
| Tag ruleset for the floating major tags | Restricts creating, updating and deleting `vX` tags to its bypass list, which should hold the release App only so that the `release` job is the one way to move them. The `GITHUB_TOKEN` is not on it. |
| Tag ruleset for all other tags | Restricts creating any tag outside `v*` to repository administrators. Dependabot reads a bare version tag such as `1.9.9` as a release in the same series as `v1.0.0` and offers its commit to consumers that pin the action by SHA, so the credentials that cannot create a `v` tag must not be able to create one of these either. |

To create the release App (an organization owner does this once):

1. In the organization settings, open **Developer settings > GitHub Apps > New GitHub App**.
2. Name it `gafaelfawr-token-action-release` and use this repository's URL as the homepage. Turn the webhook off.
3. Under **Repository permissions**, set **Contents** to **Read and write**. Leave everything else at **No access**.
4. Choose **Only on this account**, create the App, and generate a private key.
5. Install the App on the organization with **Only select repositories**, selecting this repository alone.
6. Store the configuration in the `release` environment, then delete the downloaded key file:

   ```sh
   gh variable set RELEASE_APP_CLIENT_ID --repo lsst-sqre/gafaelfawr-token-action --env release --body '<client id from the App settings page>'
   gh secret set RELEASE_APP_PRIVATE_KEY --repo lsst-sqre/gafaelfawr-token-action --env release < <downloaded key>.pem
   ```

7. Add the App to the bypass list of the tag ruleset for the floating major tags (**Settings > Rules > Rulesets**), and to no other ruleset.

Do not reuse the dist build App for releases, and do not install the release App anywhere else: a ruleset bypass applies to the whole App, so every key of an App on the bypass list can move `vX`.

To rotate the key, generate a new private key on the App's settings page, store it with the `gh secret set` command above, then delete the old key on the same page and the downloaded file.
