#!/bin/bash
# Fast local install for development: build the app bundle (native arch only,
# local signing, no DMG/notarization) and replace /Applications/Mac Manager.app
# with it. For checking a branch build on your own machine in about a minute;
# real releases still go through build-dmg.sh --notarize in CI.
#
# Usage: ./scripts/dev-install.sh

set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Mac Manager"
APP_BUNDLE=".build/dmg/${APP_NAME}.app"
DEST="/Applications/${APP_NAME}.app"

# Show exactly what is being installed: the current checkout (unmerged
# work and uncommitted edits included), compiled with -c release
# (optimization level, not the published GitHub release).
BRANCH=$(git branch --show-current 2>/dev/null || echo "detached")
DIRTY=$(git status --porcelain 2>/dev/null | head -1 | grep -q . && echo " + uncommitted changes" || true)
echo "=== Dev install: building current checkout [${BRANCH}${DIRTY}] v$(tr -d '[:space:]' < VERSION) ($(uname -m), local signing) ==="
# Let build-dmg.sh sign once, using the same identity as the DMG build.
if [[ -z "${LOCAL_SIGNING_IDENTITY:-}" && ! -e "$HOME/Library/Application Support/Mac Manager/Signing/identity.sha1" ]]; then
    LOCAL_SIGNING_IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ && !printed {print $2; printed=1}')
    export LOCAL_SIGNING_IDENTITY
fi
BUILD_ARCHS="--arch $(uname -m)" ./scripts/build-dmg.sh --app-only

# Quit the running app and its menu bar helper before swapping the bundle.
osascript -e "tell application \"${APP_NAME}\" to quit" >/dev/null 2>&1 || true
pkill -x MacManagerMenu 2>/dev/null || true
pkill -x MacManager 2>/dev/null || true
sleep 1

echo "Installing to ${DEST}..."
rm -rf "${DEST}"
ditto "${APP_BUNDLE}" "${DEST}"

echo "Launching..."
open "${DEST}"

echo ""
echo "Done. Notes:"
echo "  - This build is ad-hoc signed; its signature differs from the notarized"
echo "    release, so macOS may ask you to re-grant Full Disk Access"
echo "    (System Settings -> Privacy & Security -> Full Disk Access)."
echo "  - A later 'brew upgrade --cask mac-manager' will overwrite this dev build."
