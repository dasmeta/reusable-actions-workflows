# release-docs

Checks that a pull request is ready to release:

- **Commit messages and PR title** use the semantic-release format `type(<ticket>): description`. The ticket is required for the internal team (author association `OWNER`, `MEMBER`, `COLLABORATOR`) and optional for external contributors, who may use `type(<scope>): description`. A breaking change is `type(<ticket>)!: …` under the `conventionalcommits` preset, or a `BREAKING CHANGE:` footer.
- **Changelog** (module/package repositories): `CHANGELOG.md` in Keep a Changelog format gets a new entry under `## [Unreleased]` (or under the version section the pull request cuts) when module files change; a breaking change has a `**BREAKING:**` entry and an indexed upgrade guide under `docs/upgrades/`; `README.md` holds no version history.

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
        with:
          # Match the publisher. The semantic-release action uses conventionalcommits when the
          # repository has no release config, but this check falls back to angular, which
          # rejects a valid "type(<ticket>)!:" title. Drop this line once the repository has
          # its own .releaserc with the conventionalcommits preset.
          release-preset: conventionalcommits
```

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
| `release-preset` | detected | `conventionalcommits` or `angular`; detected from `.releaserc*`, `release.config.*`, or `package.json`, else `angular`. Set `conventionalcommits` when releasing with this repository's `semantic-release` action and no release config |

## Run locally

The same scripts run as pre-commit hooks (`commit-msg` and `pre-push` stages); see the hook template in the contract.

```bash
bash release-docs/scripts/check-commit-messages.sh --message-file .git/COMMIT_EDITMSG
BASE_REF=origin/main bash release-docs/scripts/check-release-docs.sh
```
