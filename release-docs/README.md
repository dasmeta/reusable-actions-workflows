# release-docs

Checks that a pull request is ready to release:

- **Commit messages and PR title** use the semantic-release format `type(<ticket>): description`. The ticket is required for the internal team (author association `OWNER`, `MEMBER`, `COLLABORATOR`) and optional for external contributors, who may use `type(<scope>): description`. A breaking change is `type(<ticket>)!: …` under the `conventionalcommits` preset, or a `BREAKING CHANGE:` footer.
- **Changelog** (module/package repositories): `CHANGELOG.md` in Keep a Changelog format gets an entry under `## [Unreleased]` when module files change; a breaking change has a `**BREAKING:**` entry and an indexed upgrade guide under `docs/upgrades/`; `README.md` holds no version history.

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
| `pr-body` | event body | Searched for a `BREAKING CHANGE:` footer |
| `pr-labels` | event labels | `no-changelog` skips the changelog-required check for changes consumers cannot see; it never skips the upgrade guide for a breaking change |
| `ticket-required` | `auto` | `auto` from the PR author association, or `true` / `false` |
| `release-preset` | detected | `conventionalcommits` or `angular`; detected from `.releaserc*`, `release.config.*`, or `package.json` |

## Run locally

The same scripts run as pre-commit hooks (`commit-msg` and `pre-push` stages); see the hook template in the contract.

```bash
bash release-docs/scripts/check-commit-messages.sh --message-file .git/COMMIT_EDITMSG
BASE_REF=origin/main bash release-docs/scripts/check-release-docs.sh
```
