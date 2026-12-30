#!/usr/bin/env bash
# Check that a commit is ready to be released as vX.Y.Z.
#
# Usage: check-release.sh X.Y.Z [ref]
#
# `ref` is the commit to check and defaults to origin/main, the commit that
# gets tagged. Pass HEAD on the branch that collects the changelog. The
# changelog checks are the ones the `verify` job of
# .github/workflows/release.yml runs after the tag is pushed, when it is too
# late to fix anything: keep the two in step. It also checks that the tag is
# new, that the notes name each bundled package that changed with its new
# version, and CI.
#
# Prints the release notes and exits 0 if every check passes. Otherwise it
# prints each failure as a ::FAIL:: line and exits 1.
set -uo pipefail

version="${1:-}"
ref="${2:-origin/main}"
if ! printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "usage: check-release.sh X.Y.Z [ref]" >&2
  exit 2
fi
tag="v$version"

cd "$(git rev-parse --show-toplevel)" || exit 2
# Origin's tags are read into a namespace of their own. The clone's own tags
# are not used: a local tag can be stale or hand-made, and `git fetch --tags`
# fails once the floating major tag has moved on origin.
if ! git fetch --quiet origin ||
  ! git fetch --quiet --prune origin '+refs/tags/v*:refs/origin-tags/v*'; then
  echo "::FAIL:: git fetch origin failed." >&2
  exit 1
fi
commit="$(git rev-parse --verify --quiet "${ref}^{commit}")" || {
  echo "::FAIL:: '$ref' is not a commit." >&2
  exit 1
}
main="$(git rev-parse --verify --quiet 'origin/main^{commit}')"

failures=0
fail() {
  echo "::FAIL:: $*" >&2
  failures=$((failures + 1))
}

echo "=== $tag at $ref ($commit) ==="

# The tag is new, and is the highest version. A version tag cannot be moved
# or deleted, so neither can be put right afterwards.
tags="$(git for-each-ref --format='%(refname:strip=2)' refs/origin-tags/ |
  grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -u)"
if printf '%s\n' "$tags" | grep -Fxq "$tag"; then
  fail "$tag already exists on origin."
fi
latest="$(printf '%s\n' "$tags" | sed 's/^v//' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
if [ -n "$latest" ]; then
  highest="$(printf '%s\n%s\n' "$latest" "$version" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
  if [ "$highest" != "$version" ] || [ "$latest" = "$version" ]; then
    fail "$version is not higher than the latest release, $latest."
  else
    echo "latest release: $latest"
  fi
fi

# No fragments are left to collect.
fragments="$(git ls-tree --name-only "$commit" changelog.d/ |
  grep -Ev '^changelog\.d/(_.*|scriv\.ini)$' || true)"
if [ -n "$fragments" ]; then
  fail "Uncollected changelog fragments remain: $(printf '%s' "$fragments" | tr '\n' ' ')"
fi

# CHANGELOG.md starts with this version, dated today.
changelog="$(git show "$commit:CHANGELOG.md")"
heading="$(printf '%s\n' "$changelog" | grep -m1 '^## ')"
today="$(date +%F)"
if ! printf '%s\n' "$changelog" | grep -Eq "^## ${version//./\\.}( |\$)"; then
  fail "CHANGELOG.md has no '## $version' section."
elif [ "$heading" != "## $version ($today)" ]; then
  fail "The first section of CHANGELOG.md is '$heading', expected '## $version ($today)'. The date is the day the tag is pushed."
fi

# The section is not empty. This is the extraction release.yml does.
notes="$(printf '%s\n' "$changelog" | awk -v ver="$version" '
  $0 ~ "^## "ver"( |$)" {flag=1; next}
  flag && (/^## / || /^<a id=.changelog-/) {exit}
  flag && /^[ \t\r]*$/ {blank++; next}
  flag {
    if (started) for (; blank > 0; blank--) print ""
    blank = 0; started = 1
    print
  }
')"
if ! printf '%s' "$notes" | grep -q '[^[:space:]]'; then
  fail "The '## $version' section of CHANGELOG.md is empty."
fi

# Each bundled package that changed since the last release is named in the
# notes, on a line that also gives its new version. Dependabot pull requests
# add no changelog fragment, so their updates reach the notes only if someone
# writes them in.
packages="$("$(dirname "$0")/unreleased.sh" --packages "$commit")" || {
  fail "unreleased.sh could not list the bundled packages that changed."
  packages=''
}
while read -r name before after; do
  [ -n "$name" ] || continue
  lines="$(printf '%s\n' "$notes" | grep -F "\`$name\`" || true)"
  if [ -z "$lines" ]; then
    fail "The bundled package \`$name\` changed ($before -> $after) but the '## $version' section does not mention it."
    continue
  fi
  # A package that is no longer bundled (-) has no new version to name. A
  # package can be bundled in more than one version: each version that is
  # new in the bundle is named, and one that did not change need not be.
  [ "$after" != "-" ] || continue
  for wanted in ${after//,/ }; do
    case ",$before," in *",$wanted,"*) continue ;; esac
    if ! printf '%s\n' "$lines" | grep -Eq "(^|[^0-9.])v?${wanted//./\\.}([^0-9.]|\\.?\$|\\.[^0-9])"; then
      fail "The '## $version' section mentions \`$name\` but not its new version, $wanted ($before -> $after)."
    fi
  done
done <<EOF
$packages
EOF

# CI on the commit to tag. `token-smoke-test` is the only end-to-end run of
# the bundled action, and Dependabot pull requests skip it.
if [ "$commit" = "$main" ]; then
  repo="$(git remote get-url origin | sed -E 's|^.*github\.com[:/]||; s|\.git$||')"
  runs="$(gh api "repos/$repo/commits/$commit/check-runs" \
    --jq '.check_runs[] | "\(.name) \(.status) \(.conclusion)"' 2>/dev/null)" || runs=''
  for check in build token-smoke-test; do
    line="$(printf '%s\n' "$runs" | grep -m1 "^$check " || true)"
    if [ "$line" != "$check completed success" ]; then
      fail "CI check '$check' on origin/main is '${line:-not found}', expected success."
    else
      echo "CI: $line"
    fi
  done
else
  echo "CI: $ref is not origin/main; read the pull request's checks instead."
fi

echo "=== release notes ==="
printf '%s\n' "$notes"
echo "====================="
if [ "$failures" -gt 0 ]; then
  echo "$failures check(s) failed. Do not tag." >&2
  exit 1
fi
echo "ALL GREEN — $ref is ready for $tag."
