#!/bin/sh
# Releases the next version, worked out from the Conventional Commits since the last tag:
# commits and tags it, pushes to main, creates the GitHub release and imports it into Galaxy.
#
#   scripts/release.sh --dry-run   print the next version and its changelog entry
#   scripts/release.sh             release; run by .github/workflows/release.yml
#
# Safe to run again after a failure: it finishes the steps that are missing.
set -eu

cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Prints the changelog entry for version $1.
changelog_entry() {
    git-cliff --unreleased --tag "v$1"
}

next_version() {
    next=$(git-cliff --bumped-version)
    echo "${next#v}"
}

# A standalone role has no version file: its versions are the tags. Prints nothing before the first.
current_version() {
    git tag --list 'v[0-9]*' --sort=-v:refname | sed -n '1s/^v//p'
}

# The version a "chore: release X" commit on HEAD names.
released_version() {
    git log -1 --format=%s | sed -n 's/^chore: release //p'
}

if [ "${1:-}" = --dry-run ]; then
    version=$(next_version)
    if [ "$version" = "$(current_version)" ]; then
        echo "Nothing to release since $version."
    else
        changelog_entry "$version"
    fi
    exit 0
fi

: "${GH_TOKEN:?is not set}" "${GALAXY_API_KEY:?is not set}"

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"

head=$(git rev-parse HEAD)
git fetch --quiet --tags origin main
tip=$(git rev-parse FETCH_HEAD)

if [ "$tip" != "$head" ]; then
    # Either an earlier attempt of this run already pushed the release, or main has moved on.
    subject=$(git log -1 --format=%s "$tip")
    case $subject in
        "chore: release "*) parent=$(git rev-parse "$tip^") ;;
        *) parent= ;;
    esac
    if [ "$parent" != "$head" ]; then
        echo "main has moved since this pipeline started. Start a new release run." >&2
        exit 1
    fi
    git checkout --quiet "$tip"
    version=$(released_version)
else
    case $(git log -1 --format=%s) in
        "chore: release "*) version=$(released_version) ;;
        *) version=$(next_version) ;;
    esac
fi

if ! git rev-parse --quiet --verify "refs/tags/v$version" >/dev/null; then
    if [ "$version" = "$(current_version)" ]; then
        echo "Nothing to release since $version."
        exit 0
    fi
    changelog_entry "$version" >"$work/entry"
    {
        printf '# Changelog\n\n'
        cat "$work/entry"
        echo
        tail -n +3 CHANGELOG.md
    } >"$work/changelog"
    cp "$work/changelog" CHANGELOG.md

    # The install example in the README.
    sed "s/^\(    version: \)v[0-9][0-9.]*$/\1v$version/" README.md >"$work/README.md"
    cp "$work/README.md" README.md

    git add CHANGELOG.md README.md
    git commit --quiet --message "chore: release $version"
    git tag --annotate "v$version" --message "v$version"
    git push --atomic origin HEAD:refs/heads/main "refs/tags/v$version"
elif [ "$(git rev-parse "v$version^{commit}")" != "$(git rev-parse HEAD)" ]; then
    echo "Nothing to release since $version."
    exit 0
fi

# The release notes are this version's changelog section, without its heading.
awk -v heading="## $version" '
    $0 == heading { found = 1; next }
    /^## / { found = 0 }
    found
' CHANGELOG.md >"$work/notes"

if gh release view "v$version" >/dev/null 2>&1; then
    echo "GitHub release v$version already exists."
else
    gh release create "v$version" --verify-tag --title "v$version" --notes-file "$work/notes"
fi

# Galaxy reads the role and its tags from GitHub. Importing again is harmless.
ansible-galaxy role import --token "$GALAXY_API_KEY" --branch main lwojcik ansible-role-github-action-runner
