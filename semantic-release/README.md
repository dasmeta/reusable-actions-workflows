# semantic-release

Publishes a release with [semantic-release](https://semantic-release.gitbook.io/) using the DasMeta defaults:

- **`conventionalcommits` preset**, so `type(<ticket>)!: …` cuts a major version. With semantic-release's default `angular` preset that header is ignored and no release is cut at all; only a `BREAKING CHANGE:` footer gives a major there.
- semantic-release **24** through `cycjimmy/semantic-release-action@v4`, with `conventional-changelog-conventionalcommits@8`, `@semantic-release/exec@6`, and `@semantic-release/git@10`.
- Tags `v<version>` on `main`, `master`, or `next`.
- When `CHANGELOG.md` exists and `changelog: auto`, moves `## [Unreleased]` entries under the released version with the bundled `cut-changelog.sh` and commits `CHANGELOG.md` with `[skip ci]`.

| Commit header | Release |
|---------------|---------|
| `fix(dmvp-1234): …` | patch |
| `feat(dmvp-1234): …` | minor |
| `feat(dmvp-1234)!: …` or a `BREAKING CHANGE:` footer | major |
| `chore`, `docs`, `refactor`, `test`, or `DMVP-1234: …` | none |

If the repository has its own semantic-release config (`.releaserc*`, `release.config.*`, or a `release` key in `package.json`), the action uses it unchanged; set `"preset": "conventionalcommits"` on the commit analyzer and release notes generator there. Otherwise it generates the default config for the run and removes it afterwards.

## Usage

`.github/workflows/semantic-release.yaml`:

```yaml
name: semantic-release
on:
  push:
    branches: [main, master, next]
concurrency:
  group: semantic-release-${{ github.ref }}
  cancel-in-progress: false
permissions:
  contents: write
  issues: write
  pull-requests: write
jobs:
  publish:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
      - uses: dasmeta/reusable-actions-workflows/semantic-release@<release tag>
        with:
          github-token: ${{ secrets.GITHUB_TOKEN }}
```

Run it on pushes to release branches only, not on pull requests, so each release is published once. Pin a release tag, never `@main`.

Committing `CHANGELOG.md` needs the token to be allowed to push to the release branch. Where branch protection blocks that, set `changelog: "false"` and cut the changelog in the releasing pull request (`cut-changelog.sh <version>`).

## Inputs

| Input | Default | Description |
|-------|---------|-------------|
| `github-token` | required | Token for tags and GitHub releases |
| `semantic-version` | `24` | semantic-release version range |
| `changelog` | `auto` | `auto` cuts `CHANGELOG.md` when it exists; `false` never touches it |
| `dry-run` | `false` | No tag, release, or commit |

## Outputs

`new-release-published`, `new-release-version`.
