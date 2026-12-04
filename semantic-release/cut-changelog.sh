#!/usr/bin/env bash
# cut-changelog.sh - move "## [Unreleased]" entries under a released version heading.
#
# Contract: https://github.com/dasmeta/infra-governance/blob/main/skills/terraform-module-developer/references/release-documentation.md
# Copy to scripts/cut-changelog.sh in the module repository.
#
# Usage: scripts/cut-changelog.sh <version> [YYYY-MM-DD]
#   <version>  semantic version without prefix, e.g. 2.1.0 (semantic-release: ${nextRelease.version})
#
# Keeps an empty "## [Unreleased]" section on top, adds "## [<version>] - <date>",
# and rewrites the compare links, reusing the tag prefix ("v" or none) already in use.
# Idempotent: does nothing when the version heading already exists.

set -euo pipefail

version="${1:?usage: cut-changelog.sh <version> [YYYY-MM-DD]}"
date="${2:-$(date -u +%Y-%m-%d)}"
file="${CHANGELOG_FILE:-CHANGELOG.md}"

[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+ ]] || { echo "cut-changelog: '$version' is not X.Y.Z" >&2; exit 2; }
[[ -f "$file" ]] || { echo "cut-changelog: $file not found" >&2; exit 1; }
grep -q '^## \[Unreleased\]' "$file" || { echo "cut-changelog: no '## [Unreleased]' heading in $file" >&2; exit 1; }

if grep -Fq "## [$version]" "$file"; then
    echo "cut-changelog: $version already present in $file; nothing to do"
    exit 0
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

awk -v ver="$version" -v day="$date" '
    BEGIN { cut = 0 }
    /^## \[Unreleased\]/ && !cut {
        print
        print ""
        print "## [" ver "] - " day
        cut = 1
        next
    }
    # [Unreleased]: <repo>/compare/<prev>...HEAD  ->  points at the new tag, plus a link for the new version
    /^\[Unreleased\]: / && match($0, /\/compare\/[^.]+(\.[^.]+)*\.\.\.HEAD$/) {
        url = $0
        sub(/^\[Unreleased\]: /, "", url)
        repo = url
        sub(/\/compare\/.*$/, "", repo)
        prev = url
        sub(/^.*\/compare\//, "", prev)
        sub(/\.\.\.HEAD$/, "", prev)
        prefix = (prev ~ /^v/) ? "v" : ""
        print "[Unreleased]: " repo "/compare/" prefix ver "...HEAD"
        print "[" ver "]: " repo "/compare/" prev "..." prefix ver
        next
    }
    { print }
' "$file" >"$tmp"

# Collapse the blank line pair between an empty Unreleased section and the new heading.
cat -s "$tmp" >"$file"
echo "cut-changelog: released $version ($date) in $file"
