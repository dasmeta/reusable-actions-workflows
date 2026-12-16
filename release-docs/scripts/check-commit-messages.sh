#!/usr/bin/env bash
# check-commit-messages.sh - enforce the shared commit message format so semantic-release
# computes the right version and every change is traceable to a ticket.
#
# Format (docs/repo-governance/commit-and-documentation-rules.md in dasmeta/infra-governance):
#   type(<ticket>): description            internal team, ticket always required
#   type(<optional scope>): description    external contributors (TICKET_REQUIRED=0)
#   type   = fix | feat | chore | docs | refactor | test
#   ticket = <abbr>-<number> (e.g. dmvp-1234) or <number>
#   breaking change = "type(<ticket>)!: description" with the conventionalcommits preset
#     (DasMeta standard), or a "BREAKING CHANGE: <migration>" footer with any preset.
#     The default "angular" preset ignores "!" and cuts no release, so "!" is rejected there.
#
# Copy to scripts/check-commit-messages.sh in the module repository.
#
# Usage:
#   scripts/check-commit-messages.sh --message-file <path>   # commit-msg hook
#   scripts/check-commit-messages.sh [--base <git-ref>]      # every commit on the branch (CI)
#
# Environment:
#   BASE_REF  ref to compare against (default: origin/HEAD, then origin/main)
#   PR_TITLE  pull request title; checked too, since a squash merge uses it as the commit subject
#   CI        when "true", a missing base ref is an error instead of a skip
#   RELEASE_PRESET   angular | conventionalcommits (default: detected from the semantic-release config)
#   DEFAULT_RELEASE_PRESET  preset when the repository has no semantic-release config (default: angular)
#   TICKET_REQUIRED  1 (default, internal team) requires the ticket; 0 (external contributors)
#                    accepts an optional scope instead. CI sets it from the PR author association.
#
# Never fetches, installs, or modifies anything.

set -euo pipefail

types='fix|feat|chore|docs|refactor|test'

# Release preset: "conventionalcommits" (DasMeta standard) parses "type(...)!:" as breaking;
# the semantic-release default "angular" does not, and cuts no release for such a header.
repo_root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
# Detect the preset from the same config files semantic-release loads (package.json "release"
# key, .releaserc[.json|.yaml|.yml|.js|.cjs|.mjs|.ts], release.config.[js|cjs|mjs|ts]). With no
# config at all, semantic-release uses DEFAULT_RELEASE_PRESET: "angular" for plain
# semantic-release; the shared DasMeta semantic-release action generates a conventionalcommits
# config, so its release-docs action sets DEFAULT_RELEASE_PRESET=conventionalcommits.
release_preset="${RELEASE_PRESET:-}"
if [[ -z "$release_preset" ]]; then
    release_config=""
    release_text=""
    # package.json counts only through its top-level "release" object, and only that object
    # is searched: a conventionalcommits devDependency does not configure the publisher.
    if [[ -f "$repo_root/package.json" ]]; then
        release_text="$(python3 -I -c 'import json, sys
d = json.load(open(sys.argv[1]))
r = d.get("release") if isinstance(d, dict) else None
print("" if r is None else json.dumps(r))' "$repo_root/package.json")" \
            || { echo "release preset: cannot read the release key of $repo_root/package.json (python3 and valid JSON required); set RELEASE_PRESET." >&2; exit 2; }
        [[ -n "$release_text" ]] && release_config="$repo_root/package.json"
    fi
    for cfg in .releaserc .releaserc.json .releaserc.yaml .releaserc.yml .releaserc.js .releaserc.cjs .releaserc.mjs .releaserc.ts \
        release.config.js release.config.cjs release.config.mjs release.config.ts; do
        [[ -z "$release_config" && -f "$repo_root/$cfg" ]] && release_config="$repo_root/$cfg"
    done
    if [[ -z "$release_config" ]]; then
        release_preset="${DEFAULT_RELEASE_PRESET:-angular}"
    elif [[ -n "$release_text" ]]; then
        grep -q 'conventionalcommits' <<<"$release_text" && release_preset="conventionalcommits" || release_preset="angular"
    elif grep -q 'conventionalcommits' "$release_config"; then
        release_preset="conventionalcommits"
    else
        release_preset="angular"
    fi
fi
bang='!?'
[[ "$release_preset" == "conventionalcommits" ]] || bang=''

# Internal changes always carry a ticket; external contributors may omit it (TICKET_REQUIRED=0).
if [[ "${TICKET_REQUIRED:-1}" == "0" ]]; then
    header_re="^(${types})(\([^\)]+\))?${bang}: [^ ].*$"
    format_hint="type(<optional scope>): description"
else
    header_re="^(${types})\(([A-Za-z]+-[0-9]+|[0-9]+)\)${bang}: [^ ].*$"
    format_hint="type(<ticket>): description, ticket such as dmvp-1234"
fi

message_file=""
base_ref="${BASE_REF:-}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --message-file) shift; message_file="${1:-}" ;;
        --base) shift; base_ref="${1:-}" ;;
        -h|--help) sed -n '2,29p' "$0"; exit 0 ;;
        *) message_file="$1" ;;  # pre-commit passes the message file as a positional argument
    esac
    shift
done

errors=()

# check_header <label> <header>
check_header() {
    local label="$1" header="$2"
    if [[ -z "$bang" && "$header" =~ ^(${types})(\([^\)]*\))?!: ]]; then
        errors+=("$label: '$header' uses '!', but this repository releases with the default 'angular' preset, which ignores it and cuts no release. Adopt the 'conventionalcommits' preset, or use a 'BREAKING CHANGE: …' footer.")
    elif [[ ! "$header" =~ $header_re ]]; then
        errors+=("$label: '$header' does not match '${format_hint}' (type: ${types//|/, }).")
    fi
}

# is_exempt <header> <author-email>
is_exempt() {
    [[ "$1" =~ ^Merge\  || "$1" =~ ^Revert\ \" || "$1" =~ ^(fixup|squash|amend)! ]] && return 0
    [[ "$2" == *"[bot]@"* || "$2" == *"+dependabot"* ]] && return 0
    return 1
}

if [[ -n "$message_file" ]]; then
    header="$(grep -v '^#' "$message_file" | sed -n '/[^[:space:]]/{p;q;}')"
    is_exempt "$header" "" || check_header "commit message" "$header"
else
    root="$(git rev-parse --show-toplevel)"
    cd "$root"
    if [[ -z "$base_ref" ]]; then
        for candidate in origin/HEAD origin/main origin/master; do
            git rev-parse --verify --quiet "$candidate" >/dev/null && { base_ref="$candidate"; break; }
        done
    fi
    if [[ -z "$base_ref" ]] || ! git rev-parse --verify --quiet "$base_ref" >/dev/null; then
        if [[ "${CI:-}" == "true" ]]; then
            echo "check-commit-messages: base ref '${base_ref:-<none>}' not found; fetch it first (actions/checkout with fetch-depth: 0)." >&2
            exit 1
        fi
        echo "check-commit-messages: base ref '${base_ref:-<none>}' not found locally; skipping (CI remains the gate)." >&2
        exit 0
    fi
    while IFS=$'\t' read -r sha email header; do
        [[ -z "$sha" ]] && continue
        is_exempt "$header" "$email" || check_header "commit ${sha:0:8}" "$header"
    done < <(git log --format='%H%x09%ae%x09%s' "$(git merge-base "$base_ref" HEAD)..HEAD")
    [[ -n "${PR_TITLE:-}" ]] && check_header "pull request title" "$PR_TITLE"
fi

if [[ ${#errors[@]} -gt 0 ]]; then
    echo "check-commit-messages: FAILED" >&2
    for e in "${errors[@]}"; do echo "  - $e" >&2; done
    echo "  fix: reword with 'git commit --amend' or 'git rebase', and update the pull request title to match." >&2
    exit 1
fi
echo "check-commit-messages: OK"
