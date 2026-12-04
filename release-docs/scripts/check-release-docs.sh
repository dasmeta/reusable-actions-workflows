#!/usr/bin/env bash
# check-release-docs.sh - enforce the module release documentation contract.
#
# Contract: https://github.com/dasmeta/infra-governance/blob/main/skills/terraform-module-developer/references/release-documentation.md
# Copy to scripts/check-release-docs.sh in the module repository.
#
# Usage: scripts/check-release-docs.sh [--base <git-ref>]
#
# Environment:
#   BASE_REF        ref to compare against (default: origin/HEAD, then origin/main)
#   PR_TITLE        pull request title; "type(...)!:" marks a breaking change with the conventionalcommits preset
#   RELEASE_PRESET  angular | conventionalcommits (default: detected from .releaserc*/release.config.*/package.json)
#   PR_BODY         pull request body; a "BREAKING CHANGE:" footer marks a breaking change (squash-merge body).
#                   When set (CI), a BREAKING changelog entry also requires that footer somewhere.
#   PR_LABELS       comma-separated pull request labels; "no-changelog" skips the changelog-required check
#   SKIP_CHANGELOG  set to 1 to skip the changelog-required check locally
#   CI              when "true", a missing base ref is an error instead of a skip
#
# Never fetches, installs, or modifies anything.

set -euo pipefail

base_ref="${BASE_REF:-}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --base) shift; base_ref="${1:-}" ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) echo "check-release-docs: unknown argument: $1" >&2; exit 2 ;;
    esac
    shift
done

root="$(git rev-parse --show-toplevel)"
cd "$root"

errors=()
err() { errors+=("$1"); }

# Resolve the comparison base without network access.
if [[ -z "$base_ref" ]]; then
    for candidate in origin/HEAD origin/main origin/master; do
        if git rev-parse --verify --quiet "$candidate" >/dev/null; then
            base_ref="$candidate"
            break
        fi
    done
fi
if [[ -z "$base_ref" ]] || ! git rev-parse --verify --quiet "$base_ref" >/dev/null; then
    if [[ "${CI:-}" == "true" ]]; then
        echo "check-release-docs: base ref '${base_ref:-<none>}' not found; fetch it before running (actions/checkout with fetch-depth: 0)." >&2
        exit 1
    fi
    echo "check-release-docs: base ref '${base_ref:-<none>}' not found locally; skipping (CI remains the gate)." >&2
    exit 0
fi

merge_base="$(git merge-base "$base_ref" HEAD)"
changed="$(git diff --name-only "$merge_base" HEAD)"

changed_has() { grep -Eq -- "$1" <<<"$changed"; }

allowed_categories='^### (Added|Changed|Deprecated|Removed|Fixed|Security)$'

# 1. CHANGELOG.md shape.
if [[ ! -f CHANGELOG.md ]]; then
    err "CHANGELOG.md is missing at the repository root. Start from templates/CHANGELOG.template.md."
else
    grep -Eq '^## \[Unreleased\]' CHANGELOG.md \
        || err "CHANGELOG.md has no '## [Unreleased]' heading."
    while IFS= read -r heading; do
        [[ -z "$heading" ]] && continue
        [[ "$heading" =~ $allowed_categories ]] \
            || err "CHANGELOG.md uses non-standard category '$heading'. Allowed: Added, Changed, Deprecated, Removed, Fixed, Security."
    done < <(grep -E '^### ' CHANGELOG.md || true)
    while IFS= read -r heading; do
        [[ -z "$heading" ]] && continue
        [[ "$heading" =~ ^##\ \[Unreleased\]$ || "$heading" =~ ^##\ \[[0-9]+\.[0-9]+\.[0-9]+[^]]*\]\ -\ [0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] \
            || err "CHANGELOG.md version heading '$heading' must be '## [X.Y.Z] - YYYY-MM-DD'."
    done < <(grep -E '^## ' CHANGELOG.md || true)
fi

# 2. Module-impacting changes need a changelog entry.
module_impacting="$(grep -E '(^|/)[^/]+\.tf$|^modules/' <<<"$changed" \
    | grep -Ev '(^|/)(examples|tests)/' || true)"
skip_changelog=0
[[ "${SKIP_CHANGELOG:-0}" == "1" ]] && skip_changelog=1
[[ ",${PR_LABELS:-}," == *",no-changelog,"* ]] && skip_changelog=1

if [[ -n "$module_impacting" ]] && ! changed_has '^CHANGELOG\.md$'; then
    if [[ "$skip_changelog" == "1" ]]; then
        echo "check-release-docs: changelog check skipped by no-changelog opt-out."
    else
        err "Module files changed but CHANGELOG.md did not. Add an entry under '## [Unreleased]', or apply the 'no-changelog' label when there is no consumer-visible change. Changed: $(tr '\n' ' ' <<<"$module_impacting")"
    fi
fi

# 3. Breaking changes need an upgrade guide.
unreleased=""
if [[ -f CHANGELOG.md ]]; then
    unreleased="$(awk '/^## \[Unreleased\]/{f=1; next} /^## /{f=0} f' CHANGELOG.md)"
fi
entry_breaking=0
grep -q '\*\*BREAKING' <<<"$unreleased" && entry_breaking=1
# semantic-release cuts a major version from a "BREAKING CHANGE:" footer (any preset; with
# squash merges the pull request body becomes the commit body) or, with the
# conventionalcommits preset, from a "type(...)!:" header in a commit or the PR title.
release_preset="${RELEASE_PRESET:-}"
if [[ -z "$release_preset" ]]; then
    release_preset="angular"
    for cfg in .releaserc .releaserc.json .releaserc.yaml .releaserc.yml release.config.js release.config.cjs release.config.mjs package.json; do
        if [[ -f "$cfg" ]] && grep -q 'conventionalcommits' "$cfg"; then
            release_preset="conventionalcommits"
            break
        fi
    done
fi
bang_re='^[a-zA-Z]+(\([^)]*\))?!: '
commit_breaking=0
if git log --format='%B' "$merge_base..HEAD" | grep -Eq '^BREAKING[ -]CHANGE:' \
    || grep -Eq '^BREAKING[ -]CHANGE:' <<<"${PR_BODY:-}"; then
    commit_breaking=1
fi
if [[ "$release_preset" == "conventionalcommits" ]]; then
    if git log --format='%s' "$merge_base..HEAD" | grep -Eq "$bang_re" \
        || grep -Eq "$bang_re" <<<"${PR_TITLE:-}"; then
        commit_breaking=1
    fi
fi

if [[ "$commit_breaking" == "1" && "$entry_breaking" == "0" ]]; then
    err "A commit or the pull request marks a breaking change ('!' or 'BREAKING CHANGE:') but no '**BREAKING:**' entry exists under '## [Unreleased]' in CHANGELOG.md."
fi
if [[ "$entry_breaking" == "1" && "$commit_breaking" == "0" && -n "${PR_BODY+x}" ]]; then
    err "CHANGELOG.md has a '**BREAKING:**' entry but no commit, pull request title, or body marks a breaking change ('type(<ticket>)!:' with the conventionalcommits preset, or a 'BREAKING CHANGE:' footer), so semantic-release will not cut a major version."
fi
if [[ "$entry_breaking" == "1" || "$commit_breaking" == "1" ]]; then
    guides="$(grep -E '^docs/upgrades/v[0-9]+-to-v[0-9]+\.md$' <<<"$changed" || true)"
    if [[ -z "$guides" ]]; then
        err "Breaking change without an upgrade guide. Add or update docs/upgrades/v<FROM>-to-v<TO>.md (templates/upgrade-guide.template.md)."
    else
        while IFS= read -r guide; do
            name="$(basename "$guide")"
            grep -q "($name)" docs/upgrades/README.md 2>/dev/null \
                || err "docs/upgrades/README.md does not link $name."
        done <<<"$guides"
    fi
fi

# 4. Upgrade guide shape.
required_keys=(from to breaking state_changes)
required_sections=("## Summary" "## Who is affected" "## Before you start" "## Upgrade steps" "## State changes" "## Validate" "## Rollback" "## Removed and renamed reference" "## Known issues")
if [[ -d docs/upgrades ]]; then
    for guide in docs/upgrades/v*-to-v*.md; do
        [[ -e "$guide" ]] || continue
        [[ "$(head -n 1 "$guide")" == "---" ]] \
            || { err "$guide must start with YAML front matter ('---')."; continue; }
        front="$(awk 'NR==1{next} /^---$/{exit} {print}' "$guide")"
        for key in "${required_keys[@]}"; do
            grep -Eq "^${key}:" <<<"$front" || err "$guide front matter is missing '$key'."
        done
        for section in "${required_sections[@]}"; do
            grep -Fxq "$section" "$guide" || err "$guide is missing section '$section'."
        done
    done
fi

# 5. README.md must not hold version history or migration steps.
if [[ -f README.md ]]; then
    bad_headings="$(grep -Ein '^#{1,6} +(changelog|change log|what.?s new|release notes|upgrad|migrat)' README.md || true)"
    [[ -z "$bad_headings" ]] \
        || err "README.md contains version history or migration headings; move them to CHANGELOG.md or docs/upgrades/: $(tr '\n' ' ' <<<"$bad_headings")"
fi

if [[ ${#errors[@]} -gt 0 ]]; then
    echo "check-release-docs: FAILED" >&2
    for e in "${errors[@]}"; do echo "  - $e" >&2; done
    echo "  contract: https://github.com/dasmeta/infra-governance/blob/main/skills/terraform-module-developer/references/release-documentation.md" >&2
    exit 1
fi
echo "check-release-docs: OK (base: $base_ref)"
