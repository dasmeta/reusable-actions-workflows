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
    release_preset="$(python3 -I -c "$preset_resolver" "$repo_root" "${DEFAULT_RELEASE_PRESET:-angular}")" || exit 2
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
