# release-docs

Checks that a pull request is ready to release:

- **Commit messages and PR title** use the semantic-release format `type(<ticket>): description`. The ticket is required for the internal team (author association `OWNER`, `MEMBER`, `COLLABORATOR`) and optional for external contributors, who may use `type(<scope>): description`. A breaking change is `type(<ticket>)!: …` under the `conventionalcommits` preset, or a `BREAKING CHANGE:` footer.
- **Changelog** (module/package repositories): `CHANGELOG.md` in Keep a Changelog format gets a new entry under `## [Unreleased]` (or under the version section the pull request cuts) when consumer-facing package files change: Terraform (`*.tf`, `modules/`), Helm charts (`Chart.yaml`, `values*.yaml`, `values.schema.json`, `templates/`, `crds/`), action metadata (`action.yml`), plus `changelog-paths`. A breaking change has a new `**BREAKING:**` entry and an upgrade guide under `docs/upgrades/` that exists after the change and is indexed; `README.md` holds no version history.

The rules come from the DasMeta release documentation contract (`skills/terraform-module-developer/references/release-documentation.md` in `dasmeta/infra-governance`), which is also the source of the bundled scripts in `scripts/`. The checks never fetch, install, or change anything.

## Usage

Module or package repository, `.github/workflows/release-docs.yaml`:

```yaml
name: release-docs
on:
  pull_request:
    types: [opened, synchronize, reopened, edited, labeled, unlabeled]
permissions:
  contents: read
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
          ref: ${{ github.event.pull_request.head.sha }}
      - uses: dasmeta/reusable-actions-workflows/release-docs@<release tag>
```

The preset matches this repository's `semantic-release` action: the repository's own release config when it has one, `conventionalcommits` otherwise.

Delivery or configuration repository (client applications, client infrastructure built from `dasmeta/boilerplate-infrastructure`): no changelog is expected, so check commit messages only:

```yaml
      - uses: dasmeta/reusable-actions-workflows/release-docs@<release tag>
        with:
          checks: commit-messages
```

Pin a release tag, never `@main`. Make the job a required status check.

## Inputs

| Input | Default | Description |
|-------|---------|-------------|
| `checks` | `all` | `all`, `commit-messages`, or `changelog` |
| `base-ref` | `origin/<PR base branch>` | Ref to compare against |
| `pr-title` | event title | Checked like a commit header; a squash merge uses it as the commit subject |
| `pr-body` | event body | Searched for a `BREAKING CHANGE:` footer. With the title, it forms the squash-merge message, the only place a breaking marker counts in a pull request |
| `pr-labels` | event labels | `no-changelog` skips the changelog-required check for changes consumers cannot see; it never skips the upgrade guide for a breaking change |
| `ticket-required` | `auto` | `auto` from the PR author association, or `true` / `false` |
| `release-preset` | detected | `conventionalcommits` or `angular`. Detected from the config semantic-release loads (`package.json` `release` key, `.releaserc[.json|.yaml|.yml|.js|.cjs|.mjs|.ts]`, `release.config.[js|cjs|mjs|ts]`); with no config, `conventionalcommits`, as the `semantic-release` action generates |
| `changelog-paths` | `""` | Extended regex of extra consumer-facing paths that need a changelog entry, e.g. `^src/` for a library |

## Run locally

The same scripts run as pre-commit hooks (`commit-msg` and `pre-push` stages); see the hook template in the contract.

```bash
bash release-docs/scripts/check-commit-messages.sh --message-file .git/COMMIT_EDITMSG
BASE_REF=origin/main bash release-docs/scripts/check-release-docs.sh
```
