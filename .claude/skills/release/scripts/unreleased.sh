#!/usr/bin/env bash
# Show what has changed since the last release.
#
# Usage: unreleased.sh [ref]              a summary for a person
#        unreleased.sh --packages [ref]   only "name old new" lines
#
# `ref` defaults to origin/main. The last release is the highest vX.Y.Z tag
# on origin.
#
# The summary lists the changelog fragments, whether the shipped action
# (`action.yml` and `dist/`) differs from the release, and each bundled
# package whose version changed. Dependabot pull requests add no changelog
# fragment, so that list is how a dependency update gets into the release
# notes. The versions come from the package paths in the committed
# `dist/main.js.map`: they are what is in the bundle, transitive packages
# included, and no install is needed to read them.
set -euo pipefail

mode=summary
if [ "${1:-}" = "--packages" ]; then
  mode=packages
  shift
fi
ref="${1:-origin/main}"

cd "$(git rev-parse --show-toplevel)"
# Origin's tags are read into a namespace of their own. The clone's own tags
# are not used: a local tag can be stale or hand-made, and `git fetch --tags`
# fails once the floating major tag has moved on origin.
git fetch --quiet origin
git fetch --quiet --prune origin '+refs/tags/v*:refs/origin-tags/v*'
commit="$(git rev-parse --verify --quiet "${ref}^{commit}")" || {
  echo "::FAIL:: '$ref' is not a commit." >&2
  exit 1
}
last="$(git for-each-ref --format='%(refname:strip=2)' refs/origin-tags/ |
  grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sed 's/^v//' |
  sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
if [ -z "$last" ]; then
  echo "::FAIL:: origin has no vX.Y.Z tag to compare with." >&2
  exit 1
fi
last_ref="refs/origin-tags/v$last"
last="v$last"

# "name version" for each package in the bundle at a commit. pnpm names a
# package directory `name@version`, with `+` for the `/` of a scope and a
# `_…` or `(…)` suffix for peer dependencies.
bundled() {
  git show "$1:dist/main.js.map" |
    grep -oE 'node_modules/\.pnpm/[^/"]+' | sort -u |
    sed -E -e 's|^node_modules/\.pnpm/||' \
      -e 's/^((@[^+@]+\+)?[^@]+)@([^_(]+).*$/\1 \3/' -e 's/\+/\//' | sort -u
}

# Join the two lists by package name. A package can be bundled in more than
# one version, so versions are compared as sets.
changes="$(
  {
    bundled "$last_ref" | sed 's/^/old /'
    bundled "$commit" | sed 's/^/new /'
  } | awk '
    $1 == "old" { old[$2] = old[$2] (old[$2] ? "," : "") $3 }
    $1 == "new" { new[$2] = new[$2] (new[$2] ? "," : "") $3 }
    END {
      for (name in old) names[name] = 1
      for (name in new) names[name] = 1
      for (name in names) {
        before = (name in old) ? old[name] : "-"
        after = (name in new) ? new[name] : "-"
        if (before != after) print name, before, after
      }
    }' | sort
)"

if [ "$mode" = packages ]; then
  [ -z "$changes" ] || printf '%s\n' "$changes"
  exit 0
fi

fragments="$(git ls-tree --name-only "$commit" changelog.d/ |
  grep -Ev '^changelog\.d/(_.*|scriv\.ini)$' || true)"
shipped="$(git diff --name-only "$last_ref" "$commit" -- action.yml dist)"

echo "=== $ref ($commit) since $last ==="
echo "Changelog fragments:"
if [ -n "$fragments" ]; then printf '%s\n' "$fragments" | sed 's/^/  /'; else echo "  none"; fi
echo "Shipped files that differ from $last:"
if [ -n "$shipped" ]; then printf '%s\n' "$shipped" | sed 's/^/  /'; else echo "  none"; fi
echo "Bundled packages that changed (- means not bundled):"
if [ -n "$changes" ]; then
  printf '%s\n' "$changes" | awk '{printf "  %s: %s -> %s\n", $1, $2, $3}'
else
  echo "  none"
fi
if [ -z "$fragments" ] && [ -z "$shipped" ]; then
  echo "Nothing to release: no fragments, and the shipped action is the one in $last."
fi
