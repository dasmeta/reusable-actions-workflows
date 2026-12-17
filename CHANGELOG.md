# Changelog

All notable changes to these actions are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this repository adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `release-docs` action: checks semantic-release commit messages and the PR title (ticket required for the internal team, optional for external contributors), the `CHANGELOG.md` entry, and the upgrade guide for breaking changes. ([DMVP-11137](https://tutorbot.atlassian.net/browse/DMVP-11137))
- `semantic-release` action: releases with the `conventionalcommits` preset, so `type(<ticket>)!:` cuts a major version, and moves `CHANGELOG.md` Unreleased entries under the released version. ([DMVP-11137](https://tutorbot.atlassian.net/browse/DMVP-11137))

## [4.4.0] - 2026-08-26

Changes before this version are recorded in the Git tag history.

[Unreleased]: https://github.com/dasmeta/reusable-actions-workflows/compare/4.4.0...HEAD
[4.4.0]: https://github.com/dasmeta/reusable-actions-workflows/releases/tag/4.4.0
