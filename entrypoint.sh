#!/bin/bash
set -euo pipefail

# Deployer version
VERSION=1.1.0

## UI Constants
YELLOW=🟨
GREEN=🟩
BLUE=🟦
PURPLE=🟪
SUCCESS=✅
ERROR=❌

PLUGIN_FOLDER=${INPUT_PLUGIN_FOLDER:-}
EXCLUDE=${INPUT_EXCLUDE:-}
SLUG=${INPUT_SLUG:-}
SVN_USERNAME=${INPUT_USERNAME:-}
SVN_PASSWORD=${INPUT_PASSWORD:-}
TAG=${INPUT_TAG:-}
TAG=${TAG#[vV]} # WordPress.org versions have no "v" prefix
ASSETS_FOLDER=${INPUT_ASSETS_FOLDER:-}
DRY_RUN=${INPUT_DRY_RUN:-}
OVERWRITE_TAG=${INPUT_OVERWRITE_TAG:-}
TARGETS=${INPUT_TARGETS:-}
COMMIT_MESSAGE=${INPUT_COMMIT_MESSAGE:-Plugin Update from GitHub actions}
WORKSPACE=${GITHUB_WORKSPACE:?GITHUB_WORKSPACE is not set}

# DEPLOYER_FOLDER and DEPLOYER_SVN_URL are overridden only by the tests
DEPLOYER_FOLDER=${DEPLOYER_FOLDER:-/deployer}
EXCLUDE_FILE="$DEPLOYER_FOLDER/exclude.txt"
SVN_DIR="$DEPLOYER_FOLDER/plugins/$SLUG"
SVN_URL=${DEPLOYER_SVN_URL:-https://plugins.svn.wordpress.org/$SLUG/}

# logLine does an echo and attaches the timestamp as a prefix
logLine() {
    echo "[$(date "+%F %T")] $*"
}

fail() {
    logLine "$ERROR $*" >&2
    exit 1
}

# workspacePath resolves a repository folder to an absolute path with a trailing slash
workspacePath() {
    echo "$WORKSPACE/$1/" | tr -s /
}

# isPlugin checks that a folder contains a WordPress plugin
isPlugin() {
    [[ -f "$1/readme.txt" ]] || grep -qs "Plugin Name:" "$1"/*.php
}

# splitList prints the trimmed, non-empty entries of a comma or newline separated list
splitList() {
    local entries entry
    IFS=',' read -ra entries <<< "${1//$'\n'/,}"
    for entry in "${entries[@]}"; do
        entry="${entry#"${entry%%[![:space:]]*}"}"
        entry="${entry%"${entry##*[![:space:]]}"}"
        if [[ -n "$entry" ]]; then
            printf '%s\n' "$entry"
        fi
    done
}

# writeExcludeFile lists the paths that must never be published, plus the user ones
writeExcludeFile() {
    printf '%s\n' .git .github .gitignore .env > "$EXCLUDE_FILE"
    splitList "$EXCLUDE" >> "$EXCLUDE_FILE"
}

# parseTargets sets DEPLOY_TRUNK, DEPLOY_TAG and DEPLOY_ASSETS from the targets input
parseTargets() {
    local target
    DEPLOY_TRUNK=false DEPLOY_TAG=false DEPLOY_ASSETS=false
    if [[ -z "$TARGETS" ]]; then
        DEPLOY_TRUNK=true
        [[ -z "$TAG" ]] || DEPLOY_TAG=true
        [[ -z "$ASSETS_FOLDER" ]] || DEPLOY_ASSETS=true
        return
    fi
    while IFS= read -r target; do
        case "${target,,}" in
            trunk) DEPLOY_TRUNK=true ;;
            tag) DEPLOY_TAG=true ;;
            assets) DEPLOY_ASSETS=true ;;
            *) fail "unknown target '$target' (use trunk, tag or assets)" ;;
        esac
    done < <(splitList "$TARGETS")
    [[ "$DEPLOY_TRUNK$DEPLOY_TAG$DEPLOY_ASSETS" == *true* ]] || fail "targets selects nothing: '$TARGETS'"
    [[ "$DEPLOY_TAG" == false || -n "$TAG" ]] || fail "targets includes tag but tag is empty"
    if [[ "$DEPLOY_ASSETS" == true && -z "$ASSETS_FOLDER" ]]; then
        logLine "$YELLOW targets includes assets but assets_folder is empty; skipping assets"
        DEPLOY_ASSETS=false
    fi
}

# syncFolder mirrors a source folder into a SVN folder
syncFolder() {
    rsync -rc --exclude-from="$EXCLUDE_FILE" --delete --delete-excluded "$1" "$2"
}

# svnStage schedules new files for addition and missing files for deletion
svnStage() {
    local status line
    status=$(svn status)
    if grep -q '^~' <<< "$status"; then
        fail "A file was replaced by a folder (or the reverse); remove it from SVN manually first"
    fi
    # --no-ignore: the svn default ignores would silently drop files like *.so
    svn add . --force --no-ignore
    while IFS= read -r line; do
        if [[ "$line" == '!'* ]]; then
            # the trailing @ keeps names containing @ from being read as a revision
            svn rm --force -- "${line:8}@"
        fi
    done <<< "$status"
}

# simple_jwt_header_header displayes an ASCII code for Simple-JWT-Login Deployer
simple_jwt_header_header()
{
    # Generateed with https://patorjk.com/software/taag
    local COLOR='\033[1;33m' # Yellow
    local NC='\033[0m' # No Color
    echo -e "$COLOR"
    echo " _____ _                 _             ___  _    _ _____      _                 _       "
    echo "/  ___(_)               | |           |_  || |  | |_   _|    | |               (_)      "
    echo "\ \`--. _ _ __ ___  _ __ | | ___ ______  | || |  | | | |______| |     ___   __ _ _ _ __  "
    echo " \`--. \ | '_ \` _ \| '_ \| |/ _ \______| | || |/\| | | |______| |    / _ \ / _\` | | '\ "
    echo "/\__/ / | | | | | | |_) | |  __/    /\__/ /\  /\  / | |      | |___| (_) | (_| | | | | |"
    echo "\____/|_|_| |_| |_| .__/|_|\___|    \____/  \/  \/  \_/      \_____/\___/ \__, |_|_| |_|"
    echo "                  | |                                                      __/ |        "
    echo "                  |_|                                                     |___/         "
    echo -e "$NC"

    echo "  ____             _                       "
    echo " |  _ \  ___ _ __ | | ___  _   _  ___ _ __ "
    echo " | | | |/ _ \ '_ \| |/ _ \| | | |/ _ \ '__|"
    echo " | |_| |  __/ |_) | | (_) | |_| |  __/ |   "
    echo " |____/ \___| .__/|_|\___/ \__, |\___|_|   "
    echo "            |_|            |___/           "
    echo ""
    echo " Version: $VERSION"
    echo ""
}

simple_jwt_header_header

# Validate inputs
case "${DRY_RUN,,}" in
    true) DRY_RUN=true ;;
    false|"") DRY_RUN=false ;;
    *) fail "dry_run must be true, false or empty" ;;
esac
case "${OVERWRITE_TAG,,}" in
    true) OVERWRITE_TAG=true ;;
    false|"") OVERWRITE_TAG=false ;;
    *) fail "overwrite_tag must be true, false or empty" ;;
esac
[[ "$SLUG" =~ ^[a-z0-9-]+$ ]] || fail "slug is missing or invalid: '$SLUG'"
if [[ -n "$TAG" && ! "$TAG" =~ ^[0-9]+(\.[0-9]+)*(-[0-9A-Za-z.]+)?$ ]]; then
    fail "tag is invalid: '$TAG' (expected a version like 1.2.3)"
fi
parseTargets
logLine "$BLUE Targets: trunk=$DEPLOY_TRUNK tag=$DEPLOY_TAG assets=$DEPLOY_ASSETS"
SOURCE=$(workspacePath "$PLUGIN_FOLDER")
[[ "$DEPLOY_TRUNK$DEPLOY_TAG" != *true* ]] || isPlugin "$SOURCE" || fail "No plugin found in $SOURCE (readme.txt or a PHP file with a 'Plugin Name:' header)"

if [[ "$DRY_RUN" == true ]]; then
    logLine "$YELLOW RUNNING IN DRY RUN MODE"
else
    logLine "$GREEN RUNNING IN LIVE MODE"
    [[ -n "$SVN_USERNAME" ]] || fail "username is empty/not available"
    [[ -n "$SVN_PASSWORD" ]] || fail "password is empty/not available"
fi

mkdir -p "$SVN_DIR"
writeExcludeFile

logLine "$BLUE Checking out .org repository..."
svn checkout -q --non-interactive --depth immediates "$SVN_URL" "$SVN_DIR"
cd "$SVN_DIR"
# only the selected folders are downloaded
[[ "$DEPLOY_ASSETS" == false ]] || svn update -q --non-interactive --set-depth infinity assets
[[ "$DEPLOY_TRUNK" == false ]] || svn update -q --non-interactive --set-depth infinity trunk
[[ "$DEPLOY_TAG" == false ]] || svn update -q --non-interactive --set-depth immediates tags
logLine "$GREEN svn checkout completed."

TAG_EXISTS=false
if [[ "$DEPLOY_TAG" == true && -e "tags/$TAG" ]]; then
    [[ "$OVERWRITE_TAG" == true ]] || fail "$SLUG version $TAG already exists (set overwrite_tag: true to republish it)"
    TAG_EXISTS=true
    svn update -q --non-interactive --set-depth infinity "tags/$TAG"
fi

if [[ "$DEPLOY_TRUNK" == true ]]; then
    logLine "$BLUE Copying files from $SOURCE to trunk/ ..."
    syncFolder "$SOURCE" trunk/
    logLine "$GREEN rsync for trunk/ completed"
fi

if [[ "$DEPLOY_ASSETS" == true ]]; then
    ASSETS_SOURCE=$(workspacePath "$ASSETS_FOLDER")
    if [[ -d "$ASSETS_SOURCE" && -n "$(ls -A "$ASSETS_SOURCE")" ]]; then
        logLine "$BLUE Syncing assets directory $ASSETS_SOURCE to assets/ ..."
        syncFolder "$ASSETS_SOURCE" assets/
    else
        logLine "$YELLOW $ASSETS_SOURCE is missing or empty; skipping asset copy"
    fi
fi

# a tag is copied from trunk when trunk is deployed too, otherwise built from the plugin folder
if [[ "$TAG_EXISTS" == true ]]; then
    logLine "$YELLOW Overwriting existing tags/$TAG ..."
    syncFolder "$SOURCE" "tags/$TAG/"
elif [[ "$DEPLOY_TAG" == true && "$DEPLOY_TRUNK" == false ]]; then
    logLine "$BLUE Copying files from $SOURCE to tags/$TAG ..."
    mkdir "tags/$TAG"
    syncFolder "$SOURCE" "tags/$TAG/"
fi

logLine "$BLUE Staging changes ..."
svnStage

if [[ "$DEPLOY_TAG" == true && "$DEPLOY_TRUNK" == true && "$TAG_EXISTS" == false ]]; then
    logLine "$BLUE Copying trunk to tags/$TAG ..."
    svn cp trunk "tags/$TAG"
fi

if [[ "$DEPLOY_TRUNK" == true ]]; then
    logLine "$PURPLE List trunk content"
    find trunk
fi

logLine "$PURPLE Running svn status:"
svn status

logLine "$PURPLE Running svn diff ..."
svn diff

if [[ -z "$(svn status -q)" ]]; then
    logLine "$GREEN Nothing changed in trunk, assets or tags; skipping commit."
    exit 0
fi

if [[ "$DRY_RUN" == true ]]; then
    logLine "$BLUE Dry run: Files not committed."
    exit 0
fi

logLine "$BLUE Committing files..."
printf '%s' "$SVN_PASSWORD" | svn commit -m "$COMMIT_MESSAGE" --no-auth-cache --non-interactive \
    --username "$SVN_USERNAME" --password-from-stdin
logLine "$SUCCESS Plugin deployed to wordpress.org!"
