# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.1.0] - 2026-12-01

### Added
- `overwrite_tag` input to republish a tag that already exists on WordPress.org.
- `targets` input to choose what to deploy: `trunk`, `tag`, `assets`, or any combination.
- A leading uppercase `V` is now stripped from the tag, like `v` (e.g. `V1.2.3` becomes `1.2.3`).

### Changed
- The commit is skipped when nothing changed in `trunk`, `assets` or `tags`.
- Only the SVN folders that will be deployed are downloaded.
- The action is no longer marked as beta, and the README has a quick start section.

## [1.0.1] - 2026-11-27

### Changed
- SVN updates run quietly to keep the action logs short.

## [1.0.0] - 2026-11-26

### Added
- First stable release: deploys `trunk`, version tags and assets to WordPress.org via SVN.
- `exclude`, `dry_run` and `commit_message` inputs.
- Validation of inputs, credentials, slug, tag format, `readme.txt` and the `Plugin Name:` header.
- Test suite running against a local SVN repository.

[Unreleased]: https://github.com/simple-jwt-login/deployer/compare/1.1.0...HEAD
[1.1.0]: https://github.com/simple-jwt-login/deployer/compare/1.0.1...1.1.0
[1.0.1]: https://github.com/simple-jwt-login/deployer/compare/1.0.0...1.0.1
[1.0.0]: https://github.com/simple-jwt-login/deployer/releases/tag/1.0.0
