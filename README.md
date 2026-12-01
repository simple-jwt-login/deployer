# 🚀 WordPress Plugin Deployer

[![Tests](https://github.com/simple-jwt-login/deployer/actions/workflows/test.yml/badge.svg)](https://github.com/simple-jwt-login/deployer/actions/workflows/test.yml)
[![Release](https://img.shields.io/github/v/release/simple-jwt-login/deployer)](https://github.com/simple-jwt-login/deployer/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://github.com/simple-jwt-login/deployer/blob/main/LICENSE)

**Push a git tag. Your plugin is live on WordPress.org.**

Stop wrestling with SVN by hand. This GitHub Action publishes your WordPress plugin to the WordPress.org Plugin Repository on every release - `trunk`, `tags` and `assets`, all in one step.

## ⚡ Quick start

1. Add `SVN_USERNAME` and `SVN_PASSWORD` to your repository secrets.
2. Create `.github/workflows/deploy.yml`:

```yaml
on:
  push:
    tags: ["v*"]

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: simple-jwt-login/deployer@main
        with:
          slug: your-plugin-slug
          username: ${{ secrets.SVN_USERNAME }}
          password: ${{ secrets.SVN_PASSWORD }}
          tag: ${{ github.ref_name }}
```

3. `git tag v1.0.0 && git push origin v1.0.0` - done. 🎉

## ✨ Why use it

- **Zero SVN knowledge needed** - updates `trunk`, creates the version tag and syncs your banners and icons.
- **Safe by default** - refuses to overwrite an existing tag, checks for `readme.txt` and a `Plugin Name:` header before publishing.
- **Clean releases** - never ships `.git`, `.github`, `.gitignore` or `.env`, plus anything you `exclude`.
- **Deleted files stay deleted** - files removed from your plugin are removed from `trunk` too.
- **Dry run** - see exactly what would be committed before going live.
- **Fix a bad release** - republish an existing tag with `overwrite_tag: true`.
- **Deploy only what you need** - push just `trunk`, just a `tag`, or just new `assets` with `targets`.
- **Battle-tested** - used to ship [Simple JWT Login](https://wordpress.org/plugins/simple-jwt-login/).

## 🔑 Required Secrets

- `SVN_USERNAME` - Your WordPress.org username.
- `SVN_PASSWORD` - Your WordPress.org password.

## 🛠 Full example

```yaml
name: Deploy WordPress Plugin

on:
  push:
    tags:
      - "v*"  # Deploy on versioned tags

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout repository
        uses: actions/checkout@v7
        
      - name: Deploy to WordPress.org
        uses: simple-jwt-login/deployer@main
        with:
          plugin_folder: "simple-jwt-login"
          exclude: "tests/"
          slug: "simple-jwt-login"
          username: ${{ secrets.SVN_USERNAME }}
          password: ${{ secrets.SVN_PASSWORD }}
          tag: ${{ github.ref_name }}
          assets_folder: "wordpress.org/assets"
          commit_message: "Release plugin"
          dry_run: true  # Set to false, or remove, to execute svn commit
```

## 📂 Inputs

| Name             | Description                                                | Required  |               Default             |
| ---------------- | ---------------------------------------------------------- | --------  | --------------------------------- |
| `plugin_folder`  | The directory of your WordPress plugin.                    | ✅ Yes    | /                                 |
| `exclude`        | Comma separated files or folders to exclude.               | ❌ No     | -                                 |
| `slug`           | The plugin's slug on WordPress.org.                        | ✅ Yes    | -                                 |
| `username`       | Your WordPress.org username (from secrets).                | ❌ No     | -                                 |
| `password`       | Your WordPress.org password (from secrets).                | ❌ No     | -                                 |
| `tag`            | New version, e.g. `1.2.3`. A leading `v` or `V` is removed.        | ❌ No     | -                                 |
| `assets_folder`  | Directory for WordPress.org assets (e.g., banners, icons). | ❌ No     | -                                 |
| `targets`        | What to deploy: comma separated `trunk`, `tag`, `assets`. Empty deploys trunk, plus the tag and assets when `tag` and `assets_folder` are set. | ❌ No | trunk, tag, assets |
| `overwrite_tag`  | `true` republishes a tag that already exists (its files are replaced). | ❌ No | false |
| `dry_run`        | `true` skips the commit. Only `true`, `false` or empty.    | ❌ No     | false                             |  
| `commit_message` | A custom commit message                                    | ❌ No     | Plugin Update from GitHub actions | 

## 🎯 Choosing what to deploy

Use `targets` to pick which parts of the WordPress.org repository are updated:

```yaml
      - name: Update banners and icons only
        uses: simple-jwt-login/deployer@main
        with:
          slug: your-plugin-slug
          username: ${{ secrets.SVN_USERNAME }}
          password: ${{ secrets.SVN_PASSWORD }}
          assets_folder: "wordpress.org/assets"
          targets: assets
```

| `targets`          | Result                                                        |
| ------------------ | ------------------------------------------------------------- |
| `trunk`            | Updates `trunk` only. `tag` is ignored.                       |
| `tag`              | Creates the tag from your plugin folder. `trunk` is untouched. |
| `assets`           | Updates banners, icons and screenshots only.                  |
| `trunk,tag,assets` | Full release (same as leaving it empty).                      |

Only the selected folders are downloaded from SVN, so partial deploys are faster.

## ♻️ Republishing a tag

If a release went out with a mistake, fix it, recreate the git tag and run the action again with `overwrite_tag: true`:

```yaml
      - name: Deploy to WordPress.org
        uses: simple-jwt-login/deployer@main
        with:
          plugin_folder: /
          slug: your-plugin-slug
          username: ${{ secrets.SVN_USERNAME }}
          password: ${{ secrets.SVN_PASSWORD }}
          tag: ${{ github.ref_name }}
          overwrite_tag: true
```

To recreate the git tag:

```bash
git tag -d v1.2.3 && git push origin --delete v1.2.3
git tag v1.2.3 && git push origin v1.2.3
```

The files in `tags/1.2.3` are replaced with your plugin folder content. Only changed files are committed, and files you removed are deleted from the tag.

> Sites that already installed `1.2.3` keep the old files: WordPress only offers an update when the version number changes. For a fix that must reach existing installs, release a new version instead.

## 🔄 How It Works

1. Checks out the repository.
2. Copies the plugin files to a temporary directory.
3. Removes excluded files.
4. Updates `trunk` and creates the tag (or, with `overwrite_tag: true`, updates an existing tag), as selected by `targets`.
5. Updates plugin assets if provided and selected.
6. Commits changes unless `dry_run` is enabled or nothing changed.

## 📝 Notes

- Make sure your plugin follows WordPress.org [plugin guidelines](https://developer.wordpress.org/plugins/wordpress-org/).
- Always test your deployment using `dry_run: true` before a real release.
- `.git`, `.github`, `.gitignore` and `.env` are never published.
- The deployment fails if the tag already exists (unless `overwrite_tag: true`), or if `plugin_folder` has no `readme.txt` or PHP file with a `Plugin Name:` header.
- Files removed from your plugin are also removed from `trunk`.
- This action receives your SVN credentials: pin it to a commit SHA instead of `main`.

## 🤝 Contributing

Issues and pull requests are welcome. If this action saves you time, please give it a ⭐ - it helps other plugin authors find it.

## 📜 License

This project is licensed under the [MIT License](https://github.com/simple-jwt-login/deployer/blob/main/LICENSE).

