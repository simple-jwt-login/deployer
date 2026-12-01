#!/bin/bash
# Runs entrypoint.sh against throwaway local SVN repositories.
set -euo pipefail

ENTRYPOINT="$(cd "$(dirname "$0")/.." && pwd)/entrypoint.sh"
ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT
CASE=0

# setup creates a repository holding a released plugin, and a workspace with the next version
setup() {
    CASE=$((CASE + 1))
    BASE="$ROOT/$CASE"
    URL="file://$BASE/repo"
    WS="$BASE/my workspace"
    mkdir -p "$BASE/seed/trunk/old dir" "$BASE/seed/tags/1.0" "$BASE/seed/assets" "$WS/plugin/sub"
    touch "$BASE/seed/trunk/"{readme.txt,gone.php,gone@2x.png,"old dir/x y.php"} "$BASE/seed/tags/1.0/readme.txt"
    svnadmin create "$BASE/repo"
    svn import -q --no-ignore -m seed "$BASE/seed" "$URL"
    touch "$WS/plugin/"{new.php,new@2x.png,lib.so,.env,doc.md,sub/doc.md,sub/ok.php}
    echo v2 > "$WS/plugin/readme.txt"
}

# deploy runs the entrypoint with the given extra variables
deploy() {
    env GITHUB_WORKSPACE="$WS" DEPLOYER_FOLDER="$BASE/deployer" DEPLOYER_SVN_URL="$URL" \
        INPUT_SLUG=demo INPUT_PLUGIN_FOLDER=/plugin/ INPUT_USERNAME=u INPUT_PASSWORD=p "$@" \
        "$ENTRYPOINT" > "$BASE/log" 2>&1
}

# TOTAL counts the pass and expect_reject calls in this file, one per scenario
TOTAL=$(grep -cE '^(pass|expect_reject) ' "$0")
PASSED=0
pass() { PASSED=$((PASSED + 1)); echo "[$PASSED/$TOTAL] [ok] $*"; }
die() { echo "[$((PASSED + 1))/$TOTAL] [FAIL] $*"; cat "$BASE/log"; exit 1; }
tree_of() { svn ls -R "$URL/$1"; }
revision() { svnlook youngest "$BASE/repo"; }
expect_reject() {
    local name=$1 reason=$2
    shift 2
    if deploy "$@"; then die "$name: expected a failure"; fi
    [[ $(revision) == 1 ]] || die "$name: repository was changed"
    if grep -q "Plugin deployed" "$BASE/log"; then die "$name: reported success"; fi
    grep -q "$reason" "$BASE/log" || die "$name: wrong failure reason"
    pass "$name"
}

EXPECTED=$(printf '%s\n' lib.so new.php new@2x.png readme.txt sub/ sub/ok.php | LC_ALL=C sort)

setup
mkdir "$WS/img"; touch "$WS/img/icon.png"
deploy INPUT_TAG=v2.0 INPUT_EXCLUDE=" .gitignore, *.md " INPUT_DRY_RUN=false INPUT_ASSETS_FOLDER=/img || die "release"
for dir in trunk tags/2.0; do
    [[ $(tree_of "$dir" | LC_ALL=C sort) == "$EXPECTED" ]] || die "release: unexpected $dir: $(tree_of "$dir")"
done
[[ $(tree_of assets) == icon.png ]] || die "release: assets not synced"
[[ $(tree_of tags/1.0) == readme.txt ]] || die "release: old tag changed"
pass "release"

setup
deploy INPUT_DRY_RUN=true INPUT_USERNAME= INPUT_PASSWORD= || die "dry run"
[[ $(revision) == 1 ]] || die "dry run committed"
pass "dry run"

setup
deploy || die "no tag, nothing optional"
[[ $(revision) == 2 ]] || die "empty dry_run did not commit"
deploy DEPLOYER_FOLDER="$BASE/again" || die "unchanged redeploy"
[[ $(revision) == 2 ]] || die "unchanged redeploy committed"
grep -q "skipping commit" "$BASE/log" || die "unchanged redeploy: no skip message"
deploy DEPLOYER_FOLDER="$BASE/tag-only" INPUT_TAG=2.0 || die "tag only"
[[ $(revision) == 3 && $(tree_of tags/2.0) ]] || die "tag only: not committed"
mkdir "$WS/img"; touch "$WS/img/icon.png"
deploy DEPLOYER_FOLDER="$BASE/assets-only" INPUT_ASSETS_FOLDER=/img || die "assets only"
[[ $(revision) == 4 && $(tree_of assets) == icon.png ]] || die "assets only: not committed"
echo v3 > "$WS/plugin/readme.txt"
deploy DEPLOYER_FOLDER="$BASE/trunk-only" INPUT_ASSETS_FOLDER=/img || die "trunk only"
[[ $(revision) == 5 && $(svn cat "$URL/trunk/readme.txt") == v3 ]] || die "trunk only: not committed"
pass "live without optional inputs, unchanged redeploy, tag/assets/trunk-only changes"

setup
deploy INPUT_TAG=v1.0 INPUT_OVERWRITE_TAG=true INPUT_EXCLUDE="*.md" || die "overwrite tag"
[[ $(tree_of tags/1.0 | LC_ALL=C sort) == "$EXPECTED" ]] || die "overwrite tag: unexpected tags/1.0: $(tree_of tags/1.0)"
[[ $(svn cat "$URL/tags/1.0/readme.txt") == v2 ]] || die "overwrite tag: readme not replaced"
deploy DEPLOYER_FOLDER="$BASE/again" INPUT_TAG=1.0 INPUT_OVERWRITE_TAG=true INPUT_EXCLUDE="*.md" || die "overwrite tag again"
[[ $(revision) == 2 ]] || die "unchanged overwrite committed"
pass "overwrite existing tag"

setup
expect_reject "bad overwrite_tag" "overwrite_tag must be" INPUT_OVERWRITE_TAG=yes
expect_reject "existing tag" "already exists" INPUT_TAG=1.0
expect_reject "bad dry_run" "dry_run must be" INPUT_DRY_RUN=maybe
expect_reject "bad tag" "tag is invalid" INPUT_TAG=../trunk
expect_reject "bad slug" "slug is missing" INPUT_SLUG=../x
expect_reject "no password" "password is empty" INPUT_PASSWORD=
expect_reject "missing folder" "No plugin found" INPUT_PLUGIN_FOLDER=nope

setup
rm -r "$WS/plugin"; mkdir "$WS/plugin"
expect_reject "empty folder" "No plugin found"

setup
rm -rf "$WS/plugin/readme.txt"; mkdir "$WS/plugin/gone.php"; echo "Plugin Name: x" > "$WS/plugin/new.php"
expect_reject "file replaced by folder" "replaced by a folder"

setup
printf '#!/bin/sh\nexit 1\n' > "$BASE/repo/hooks/pre-commit"; chmod +x "$BASE/repo/hooks/pre-commit"
expect_reject "rejected commit" "Commit blocked"

setup
expect_reject "checkout failure" "Unable to connect\|E[0-9]*:" DEPLOYER_SVN_URL="file://$BASE/none"

setup
deploy INPUT_DRY_RUN=true INPUT_TAG=2.0 INPUT_USERNAME= INPUT_PASSWORD= || die "dry run with tag"
[[ $(revision) == 1 ]] || die "dry run with tag committed"
grep -qE "^A +\+ +tags/2.0$" "$BASE/log" || die "dry run with tag: tag not staged"
deploy DEPLOYER_FOLDER="$BASE/dry-overwrite" INPUT_DRY_RUN=TRUE INPUT_TAG=1.0 INPUT_OVERWRITE_TAG=true || die "dry run overwrite"
[[ $(revision) == 1 ]] || die "dry run overwrite committed"
[[ $(svn cat "$URL/tags/1.0/readme.txt") == "" ]] || die "dry run overwrite changed the tag"
pass "dry run with new tag and with overwrite"

setup
deploy INPUT_TAG=2.0 INPUT_OVERWRITE_TAG=True INPUT_EXCLUDE="*.md" || die "overwrite missing tag"
[[ $(tree_of tags/2.0 | LC_ALL=C sort) == "$EXPECTED" ]] || die "overwrite missing tag: tag not created"
[[ $(tree_of tags/1.0) == readme.txt ]] || die "overwrite missing tag: old tag changed"
pass "overwrite_tag with a new tag creates it, case-insensitive flags"

setup
echo v1 > "$WS/plugin/readme.txt"
deploy INPUT_TAG=1.0 INPUT_OVERWRITE_TAG=true INPUT_EXCLUDE="*.md" || die "overwrite tag only"
[[ $(svn cat "$URL/tags/1.0/readme.txt") == v1 ]] || die "overwrite tag only: tag not updated"
[[ $(tree_of tags/1.0) == *"new@2x.png"* ]] || die "overwrite tag only: @ file missing"
pass "overwrite existing tag with special file names"

setup
deploy INPUT_TAG=2.0.1-beta.1 || die "prerelease tag"
tree_of tags/2.0.1-beta.1 > /dev/null || die "prerelease tag not created"
pass "prerelease tag"

setup
deploy INPUT_TAG=V2.0 || die "uppercase V tag"
tree_of tags/2.0 > /dev/null || die "uppercase V not stripped"
pass "uppercase V prefix stripped"

setup
mkdir "$WS/img"; touch "$WS/img/icon.png"
deploy INPUT_TARGETS=" Tag " INPUT_TAG=2.0 INPUT_ASSETS_FOLDER=/img INPUT_EXCLUDE="*.md" || die "targets tag"
[[ $(tree_of tags/2.0 | LC_ALL=C sort) == "$EXPECTED" ]] || die "targets tag: unexpected tag: $(tree_of tags/2.0)"
[[ $(tree_of trunk) == *gone.php* && -z $(tree_of assets) ]] || die "targets tag: trunk or assets changed"
pass "targets: tag only, built from the plugin folder"

setup
mkdir "$WS/img"; touch "$WS/img/icon.png"
deploy INPUT_TARGETS="trunk" INPUT_TAG=2.0 INPUT_ASSETS_FOLDER=/img || die "targets trunk"
[[ $(svn cat "$URL/trunk/readme.txt") == v2 && -z $(tree_of assets) ]] || die "targets trunk: wrong content"
if tree_of tags/2.0 > /dev/null 2>&1; then die "targets trunk: tag created"; fi
deploy DEPLOYER_FOLDER="$BASE/t2" INPUT_TARGETS="assets" INPUT_ASSETS_FOLDER=/img INPUT_PLUGIN_FOLDER=/img || die "targets assets"
[[ $(tree_of assets) == icon.png && $(revision) == 3 ]] || die "targets assets: not committed"
pass "targets: trunk only, then assets only"

setup
deploy INPUT_TARGETS="trunk,assets,tag" INPUT_TAG=2.0 || die "targets assets without folder"
grep -q "skipping assets" "$BASE/log" || die "targets assets without folder: no warning"
pass "targets: assets without assets_folder is skipped"

setup
deploy INPUT_TARGETS=$'TRUNK\n trunk ,tag' INPUT_TAG=2.0 INPUT_EXCLUDE="*.md" || die "targets newline"
for dir in trunk tags/2.0; do
    [[ $(tree_of "$dir" | LC_ALL=C sort) == "$EXPECTED" ]] || die "targets newline: unexpected $dir: $(tree_of "$dir")"
done
svn log -v -q "$URL/tags/2.0" | grep -q "from /trunk" || die "targets trunk,tag: tag not copied from trunk"
pass "targets: newlines, duplicates and case; trunk,tag copies the tag from trunk"

setup
echo v3 > "$WS/plugin/readme.txt"
deploy INPUT_TARGETS=tag INPUT_TAG=1.0 INPUT_OVERWRITE_TAG=true || die "targets tag overwrite"
[[ $(svn cat "$URL/tags/1.0/readme.txt") == v3 ]] || die "targets tag overwrite: tag not updated"
[[ -z $(svn cat "$URL/trunk/readme.txt") ]] || die "targets tag overwrite: trunk changed"
pass "targets: tag only overwrites an existing tag and leaves trunk alone"

setup
expect_reject "targets tag, existing tag" "already exists" INPUT_TARGETS=tag INPUT_TAG=1.0

setup
deploy INPUT_TARGETS=tag INPUT_TAG=2.0 INPUT_DRY_RUN=true || die "targets tag dry run"
[[ $(revision) == 1 ]] || die "targets tag dry run committed"
grep -q "A .*tags/2.0" "$BASE/log" || die "targets tag dry run: tag not staged"
pass "targets: tag only dry run stages the tag without committing"

setup
expect_reject "unknown target" "unknown target" INPUT_TARGETS="trunk,branch"

setup
expect_reject "tag target without tag" "tag is empty" INPUT_TARGETS="tag"

setup
expect_reject "empty targets list" "targets selects nothing" INPUT_TARGETS=" , "

setup
expect_reject "existing tag with v prefix" "already exists" INPUT_TAG=v1.0

setup
mkdir "$WS/img"; touch "$WS/img/"{icon.png,banner.png}
deploy INPUT_ASSETS_FOLDER=/img || die "assets add"
rm "$WS/img/banner.png"
deploy DEPLOYER_FOLDER="$BASE/a2" INPUT_ASSETS_FOLDER=/img || die "assets remove"
[[ $(tree_of assets) == icon.png ]] || die "assets remove: banner still there: $(tree_of assets)"
rm "$WS/img/icon.png"
deploy DEPLOYER_FOLDER="$BASE/a3" INPUT_ASSETS_FOLDER=/img || die "assets empty"
deploy DEPLOYER_FOLDER="$BASE/a4" INPUT_ASSETS_FOLDER=/missing || die "assets missing"
[[ $(tree_of assets) == icon.png ]] || die "empty or missing assets folder wiped assets"
grep -q "skipping asset copy" "$BASE/log" || die "assets missing: no skip message"
pass "assets add, remove, empty and missing folder"

setup
deploy INPUT_EXCLUDE=$'doc.md\n sub/doc.md ,lib.so' || die "newline exclude"
[[ $(tree_of trunk) != *lib.so* && $(tree_of trunk) != *doc.md* ]] || die "newline exclude: $(tree_of trunk)"
pass "exclude separated by newlines and commas"

setup
deploy INPUT_COMMIT_MESSAGE="Release 2.0" || die "commit message"
[[ $(svnlook log "$BASE/repo") == "Release 2.0" ]] || die "commit message not used"
pass "custom commit message"

setup
rm "$WS/plugin/readme.txt"; echo "<?php /* Plugin Name: Demo */" > "$WS/plugin/new.php"
deploy || die "plugin header only"
pass "plugin detected by header without readme.txt"

setup
expect_reject "no username" "username is empty" INPUT_USERNAME=

setup
deploy INPUT_DRY_RUN=true || die "dry run then unchanged"
deploy DEPLOYER_FOLDER="$BASE/d2" || die "first live"
deploy DEPLOYER_FOLDER="$BASE/d3" INPUT_DRY_RUN=true || die "unchanged dry run"
grep -q "skipping commit" "$BASE/log" || die "unchanged dry run: no skip message"
pass "unchanged dry run reports nothing to commit"

[[ $PASSED == "$TOTAL" ]] || { echo "Only $PASSED of $TOTAL scenarios ran"; exit 1; }
echo "All $TOTAL tests passed"
