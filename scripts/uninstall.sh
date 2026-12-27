#!/bin/bash
# Completely remove Mac Manager and its support files.
# Usage: curl -fsSL https://raw.githubusercontent.com/wenkesong-li/MacManager/main/scripts/uninstall.sh | bash
#
# Homebrew users can instead run:  brew uninstall --zap --cask mac-manager
# (the --zap flag removes the same support files via the cask's zap stanza).

set -euo pipefail

APP_NAME="Mac Manager.app"
INSTALL_DIR="/Applications"

cyan() { printf "\033[36m%s\033[0m\n" "$1"; }
green() { printf "\033[32m%s\033[0m\n" "$1"; }
red() { printf "\033[31m%s\033[0m\n" "$1"; }

# Guard: HOME must be set so the explicit paths below never expand to "/...".
if [ -z "${HOME:-}" ]; then
  red "HOME is not set; aborting to avoid removing unintended paths."
  exit 1
fi

# A privileged power helper can only be removed with administrator approval.
# Keep the UI available until the user has removed the job and restored sleep.
lid_job="com.wenkesongli.MacManager.LidHelper"
if [ -e "/Library/PrivilegedHelperTools/$lid_job" ] || [ -e "/Library/LaunchDaemons/$lid_job.plist" ]; then
  red "Open Mac Manager → Keep Awake → Uninstall helper before removing the app."
  exit 1
fi

# Exact, explicit paths only (no globs, no wildcards) so this can never delete
# more than Mac Manager's own files.
SUPPORT_PATHS=(
  "$HOME/Library/Application Support/MacManager"
  "$HOME/Library/Caches/com.wenkesongli.MacManager"
  "$HOME/Library/HTTPStorages/com.wenkesongli.MacManager"
  "$HOME/Library/Logs/MacManager"
  "$HOME/Library/Preferences/com.wenkesongli.MacManager.plist"
  "$HOME/Library/Preferences/com.wenkesongli.MacManager.shared.plist"
  "$HOME/Library/Saved Application State/com.wenkesongli.MacManager.savedState"
)

cyan "Quitting Mac Manager if it is running..."
osascript -e 'tell application "Mac Manager" to quit' >/dev/null 2>&1 || true
# The menu-bar helper is a separate process.
pkill -f "MacManagerMenu" >/dev/null 2>&1 || true

# Prefer Homebrew's own uninstall when the cask is installed, so brew's receipt
# stays consistent. --zap removes the support files too, so we're done after it.
if command -v brew >/dev/null 2>&1 && brew list --cask mac-manager >/dev/null 2>&1; then
  cyan "Removing the Homebrew cask (with --zap to clear support files)..."
  brew uninstall --zap --cask mac-manager
  green "✓ Mac Manager and its support files were removed via Homebrew."
  exit 0
fi

cyan "Removing $INSTALL_DIR/$APP_NAME..."
rm -rf "$INSTALL_DIR/$APP_NAME"

cyan "Removing support files..."
for path in "${SUPPORT_PATHS[@]}"; do
  if [ -e "$path" ]; then
    rm -rf "$path"
    echo "  removed $path"
  fi
done

# Clear any cached preferences held by cfprefsd so they don't get rewritten.
defaults delete com.wenkesongli.MacManager >/dev/null 2>&1 || true
defaults delete com.wenkesongli.MacManager.shared >/dev/null 2>&1 || true

green ""
green "✓ Mac Manager has been uninstalled."
echo ""
echo "If Mac Manager still appears under System Settings → General → Login Items,"
echo "remove the leftover entry there; macOS clears it once the app is gone."
