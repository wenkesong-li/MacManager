#!/bin/bash
# One-time setup: creates the homebrew-macmanager tap repo and a workflow
# that keeps it in sync with Casks/mac-manager.rb in this repo.
#
# Requires: gh CLI authenticated
# Usage: bash scripts/setup-homebrew-tap.sh

set -euo pipefail
SOURCE_CASK="$(cd "$(dirname "$0")/.." && pwd)/Casks/mac-manager.rb"

GH_USER=$(gh api user --jq .login)
TAP_REPO="homebrew-macmanager"

echo "=== Setting up Homebrew tap for ${GH_USER}/${TAP_REPO} ==="

# Check if already exists
if gh repo view "${GH_USER}/${TAP_REPO}" &>/dev/null; then
    echo "Tap repo ${GH_USER}/${TAP_REPO} already exists."
    exit 0
fi

TMP=$(mktemp -d)
cd "$TMP"

mkdir -p Casks
cp "$SOURCE_CASK" Casks/mac-manager.rb

cat > README.md <<EOF
# homebrew-macmanager

Homebrew tap for [Mac Manager](https://github.com/${GH_USER}/MacManager), the open-source Mac cleaner.

## Install

\`\`\`bash
brew tap ${GH_USER}/macmanager && brew install --cask mac-manager
\`\`\`

This tap is automatically updated when new versions of Mac Manager are released.
EOF

git init -b main >/dev/null
git add .
git commit -m "Initial tap with Mac Manager cask" >/dev/null

gh repo create "${TAP_REPO}" --public --source . --description "Homebrew tap for Mac Manager" --push

echo ""
echo "✅ Tap created at https://github.com/${GH_USER}/${TAP_REPO}"
echo ""
echo "Users can now install with:"
echo "  brew tap ${GH_USER}/macmanager && brew install --cask mac-manager"
echo ""
echo "Next: the release workflow will keep the cask in sync via auto-commits."

cd /
rm -rf "$TMP"
