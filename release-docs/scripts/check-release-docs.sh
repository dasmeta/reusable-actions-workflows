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
#   PR_TITLE        pull request title (squash-merge subject); "type(...)!:" marks a breaking change with the
#                   conventionalcommits preset
#   PR_BODY         pull request body (squash-merge body); a "BREAKING CHANGE:" footer marks a breaking change
#                   When PR_TITLE or PR_BODY is set (CI), only this squash message decides whether the change is
#                   breaking: a marker found only in branch commits fails, because the squash merge drops it.
#   RELEASE_PRESET  angular | conventionalcommits (default: detected from the semantic-release config)
#   DEFAULT_RELEASE_PRESET  preset when the repository has no semantic-release config (default: angular)
#   CHANGELOG_PATHS extended regex of extra consumer-facing paths that need a changelog entry
#                   (default set: Terraform, Helm chart files, GitHub action metadata)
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
        -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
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

# Entries this change adds: bullets under [Unreleased], plus bullets in version sections
# that are new on this branch (the manual release flow runs cut-changelog.sh in the same
# pull request, which moves the entries from [Unreleased] to the new version).
# Sections are matched by their "[X.Y.Z]" token, so editing a released heading (its date)
# does not turn its old entries into new ones.
pending_sections() { # $1 changelog text; $2 version tokens ("[X.Y.Z]") that already existed on the base
    SKIP="$2" awk 'BEGIN { n = split(ENVIRON["SKIP"], a, "\n"); for (i = 1; i <= n; i++) s[a[i]] = 1 }
        /^## / { v = $2; f = (v == "[Unreleased]") || !(v in s); next } f' <<<"$1"
}
entry_lines() { grep -E '^[[:space:]]*[-*] +[^[:space:]]' <<<"$1" || true; }
head_changelog=""
[[ -f CHANGELOG.md ]] && head_changelog="$(cat CHANGELOG.md)"
base_changelog="$(git show "$merge_base:CHANGELOG.md" 2>/dev/null || true)"
base_versions="$(awk '/^## \[/ && $2 != "[Unreleased]" { print $2 }' <<<"$base_changelog")"
base_entries="$(entry_lines "$(pending_sections "$base_changelog" "$base_versions")")"
new_entries="$(entry_lines "$(pending_sections "$head_changelog" "$base_versions")")"
if [[ -n "$base_entries" && -n "$new_entries" ]]; then
    new_entries="$(grep -vxF -f <(printf '%s\n' "$base_entries") <<<"$new_entries" || true)"
fi

# 2. Consumer-facing package changes need a changelog entry: Terraform (*.tf, modules/), Helm
# charts (Chart.yaml, values*.yaml, values.schema.json, templates/, crds/), GitHub action
# metadata (action.yml), plus CHANGELOG_PATHS. examples/ and tests/ are exempt, and so are the
# files directly in a Helm chart's ci/ folder (the folder next to a Chart.yaml); other ci/
# folders, such as modules/ci/, are not.
package_re='(^|/)[^/]+\.tf$|^modules/|(^|/)Chart\.(yaml|lock)$|(^|/)values[^/]*\.ya?ml$|(^|/)values\.schema\.json$|(^|/)(templates|crds)/|(^|/)action\.ya?ml$'
if [[ -n "${CHANGELOG_PATHS:-}" ]]; then
    # grep exits 2 on an invalid pattern; never let a typo silently match nothing.
    rc=0; grep -Eq -- "$CHANGELOG_PATHS" <<<"" || rc=$?
    if [[ "$rc" -gt 1 ]]; then
        echo "check-release-docs: CHANGELOG_PATHS is not a valid extended regex: $CHANGELOG_PATHS" >&2
        exit 2
    fi
    package_re="$package_re|$CHANGELOG_PATHS"
fi
is_chart_ci_file() { # <dir>/ci/<file> where <dir>/Chart.yaml exists before or after the change
    [[ "$1" =~ ^(.*/)?ci/[^/]+$ ]] || return 1
    local chart="${BASH_REMATCH[1]}Chart.yaml"
    [[ -f "$chart" ]] || git cat-file -e "$merge_base:$chart" 2>/dev/null
}
module_impacting=""
while IFS= read -r path; do
    [[ -z "$path" ]] && continue
    grep -Eq -- "$package_re" <<<"$path" || continue
    grep -Eq '(^|/)(examples|tests?)/' <<<"$path" && continue
    is_chart_ci_file "$path" && continue
    module_impacting+="$path"$'\n'
done <<<"$changed"
module_impacting="${module_impacting%$'\n'}"
skip_changelog=0
[[ "${SKIP_CHANGELOG:-0}" == "1" ]] && skip_changelog=1
[[ ",${PR_LABELS:-}," == *",no-changelog,"* ]] && skip_changelog=1

if [[ -n "$module_impacting" && -z "$new_entries" ]]; then
    if [[ "$skip_changelog" == "1" ]]; then
        echo "check-release-docs: changelog check skipped by no-changelog opt-out."
    else
        err "Package files changed but CHANGELOG.md has no new entry. Add a '- ...' entry under '## [Unreleased]', or apply the 'no-changelog' label when there is no consumer-visible change. Changed: $(tr '\n' ' ' <<<"$module_impacting")"
    fi
fi

# 3. Breaking changes need an upgrade guide.
entry_breaking=0
grep -q '\*\*BREAKING' <<<"$new_entries" && entry_breaking=1
# semantic-release cuts a major version from a "BREAKING CHANGE:" footer (any preset; with
# squash merges the pull request body becomes the commit body) or, with the
# conventionalcommits preset, from a "type(...)!:" header in a commit or the PR title.
# Resolve the preset the way semantic-release does: load the config from the places it searches
# (package.json "release" key, .releaserc[.json|.yaml|.yml|.js|.cjs|.mjs|.ts],
# release.config.[js|cjs|mjs|ts]) and take the "preset" of the @semantic-release/commit-analyzer
# plugin, then the top-level "preset", then "angular". Only the commit analyzer decides the
# version: a conventionalcommits preset on the release-notes generator or in devDependencies
# does not count. JavaScript configs are loaded with node, YAML with PyYAML. When the config
# cannot be read (or extends a shareable config) the check stops and asks for RELEASE_PRESET.
# With no config at all, semantic-release uses DEFAULT_RELEASE_PRESET: "angular" for plain
# semantic-release; the shared DasMeta semantic-release action generates a conventionalcommits
# config, so its release-docs action sets DEFAULT_RELEASE_PRESET=conventionalcommits.
release_preset="${RELEASE_PRESET:-}"
if [[ -z "$release_preset" ]]; then
    preset_resolver='import json, os, subprocess, sys
root, default = sys.argv[1], sys.argv[2]
ANALYZER = "@semantic-release/commit-analyzer"
PLACES = [".releaserc", ".releaserc.json", ".releaserc.yaml", ".releaserc.yml", ".releaserc.js",
          ".releaserc.cjs", ".releaserc.mjs", ".releaserc.ts", "release.config.js", "release.config.cjs",
          "release.config.mjs", "release.config.ts"]
def fail(msg):
    sys.stderr.write("release preset: " + msg + "; set RELEASE_PRESET explicitly.\n")
    sys.exit(3)
def load(path):
    name = os.path.basename(path)
    if name.endswith((".js", ".cjs", ".mjs", ".ts")):
        js = ("import(require(\"url\").pathToFileURL(process.argv[1]).href)"
              ".then(m => process.stdout.write(JSON.stringify(m.default ?? m)))"
              ".catch(e => { console.error(e.message); process.exit(1); })")
        try:
            out = subprocess.run(["node", "-e", js, path], capture_output=True, text=True, timeout=60)
        except (OSError, subprocess.TimeoutExpired):
            fail("node is needed to read " + name)
        if out.returncode != 0:
            fail("cannot load " + name + ": " + out.stderr.strip()[:300])
        return json.loads(out.stdout)
    with open(path) as f:
        text = f.read()
    try:
        return json.loads(text)
    except ValueError:
        if name.endswith(".json"):
            fail(name + " is not valid JSON")
    try:
        import yaml
    except ImportError:
        fail("PyYAML is needed to read " + name)
    return yaml.safe_load(text)
cfg = None
package_json = os.path.join(root, "package.json")
if os.path.isfile(package_json):
    data = load(package_json)
    cfg = data.get("release") if isinstance(data, dict) else None
if cfg is None:
    for place in PLACES:
        path = os.path.join(root, place)
        if os.path.isfile(path):
            cfg = load(path)
            break
    else:
        print(default)
        sys.exit(0)
if not isinstance(cfg, dict):
    fail("the release config is not an object")
top = cfg.get("preset")
plugins = cfg.get("plugins")
if plugins is None and cfg.get("extends") and not top:
    fail("the release config extends a shareable config, which this check cannot read")
preset = top
if plugins is not None:
    preset = None
    for plugin in plugins:
        if isinstance(plugin, str):
            name, opts = plugin, {}
        elif isinstance(plugin, list) and plugin:
            name = plugin[0]
            opts = plugin[1] if len(plugin) > 1 and isinstance(plugin[1], dict) else {}
        else:
            continue
        if name == ANALYZER:
            preset = opts.get("preset") or top
            break
print("conventionalcommits" if "conventionalcommits" in str(preset or "angular") else "angular")'
    release_preset="$(python3 -I -c "$preset_resolver" "." "${DEFAULT_RELEASE_PRESET:-angular}")" || exit 2
fi
bang_re='^[a-zA-Z]+(\([^)]*\))?!: '
footer_re='^BREAKING[ -]CHANGE:'

# Breaking markers on the branch commits.
# Read the whole log first: piping git log into "grep -q" lets grep exit early, git log
# then dies of SIGPIPE, and with pipefail the match is lost on large branches.
branch_breaking=0
branch_bodies="$(git log --format='%B' "$merge_base..HEAD")"
grep -Eq "$footer_re" <<<"$branch_bodies" && branch_breaking=1
if [[ "$release_preset" == "conventionalcommits" ]]; then
    branch_subjects="$(git log --format='%s' "$merge_base..HEAD")"
    grep -Eq "$bang_re" <<<"$branch_subjects" && branch_breaking=1
fi

# Pull request mode (CI): the contract squash-merges with PR_TITLE as the subject and
# PR_BODY as the body, so only that message reaches the default branch and decides the
# release. Markers that exist only in branch commits are dropped by the squash.
pr_mode=0
[[ -n "${PR_TITLE+x}" || -n "${PR_BODY+x}" ]] && pr_mode=1
squash_breaking=0
if [[ "$pr_mode" == "1" ]]; then
    grep -Eq "$footer_re" <<<"${PR_BODY:-}" && squash_breaking=1
    if [[ "$release_preset" == "conventionalcommits" ]]; then
        grep -Eq "$bang_re" <<<"${PR_TITLE:-}" && squash_breaking=1
    fi
    commit_breaking="$squash_breaking"
    if [[ "$branch_breaking" == "1" && "$squash_breaking" == "0" ]]; then
        err "A branch commit marks a breaking change, but the squash-merge message (pull request title and description) does not, so the squash drops it and semantic-release cuts a minor or patch release. Mark the pull request itself: 'type(<ticket>)!:' in the title (conventionalcommits preset) or a 'BREAKING CHANGE:' footer in the description."
    fi
else
    # Local (pre-push): no pull request yet, so the branch commits are the best signal.
    commit_breaking="$branch_breaking"
fi

if [[ "$commit_breaking" == "1" && "$entry_breaking" == "0" ]]; then
    err "A commit or the pull request marks a breaking change ('!' or 'BREAKING CHANGE:') but this change adds no '**BREAKING:**' entry to CHANGELOG.md (under '## [Unreleased]', or the version section it cuts)."
fi
if [[ "$entry_breaking" == "1" && "$squash_breaking" == "0" && "$pr_mode" == "1" ]]; then
    err "CHANGELOG.md has a '**BREAKING:**' entry but the squash-merge message does not mark a breaking change ('type(<ticket>)!:' in the pull request title with the conventionalcommits preset, or a 'BREAKING CHANGE:' footer in the description), so semantic-release will not cut a major version."
fi
if [[ "$entry_breaking" == "1" || "$commit_breaking" == "1" ]]; then
    # Only guides that exist after the change count; deleting the guide is not updating it.
    guides=""
    while IFS= read -r guide; do
        [[ -n "$guide" && -f "$guide" ]] && guides+="$guide"$'\n'
    done < <(grep -E '^docs/upgrades/v[0-9]+-to-v[0-9]+\.md$' <<<"$changed" || true)
    guides="${guides%$'\n'}"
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
