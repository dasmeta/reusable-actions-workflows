# Here we have common GitHub actions/workflows

## Available reusable actions

- `terraform`
- `terraform-test`
- `pre-commit`
- `checkov`
- `tfsec`
- `tflint`
- `trivy`
- `infracost`
- `release-docs`: semantic-release commit message, changelog, and upgrade guide checks for pull requests
- `semantic-release`: releases with the `conventionalcommits` preset and changelog cut

## For usage details

Please check the README in each action folder (for example `./trivy`, `./terraform`, `./pre-commit`).

## Versioning

Releases are tagged with plain semantic versions (for example `4.5.0`). Pin consumers to a release tag, never `@main`. Changes per version are listed in [CHANGELOG.md](CHANGELOG.md).

## Examples

Examples are available under `./examples`.
