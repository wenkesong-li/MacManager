#!/bin/bash
# Build, sign, notarize, and package Mac Manager as a DMG.
#
# Usage:
#   ./scripts/build-dmg.sh                    # Build with the configured local identity, otherwise ad hoc
#   ./scripts/build-dmg.sh --notarize         # Sign with Developer ID + notarize + staple
#   ./scripts/build-dmg.sh --app-only         # Stop after the signed .app bundle (no DMG);
#                                             # used by scripts/dev-install.sh for fast local installs
#
# Environment variables for the build:
#   BUILD_ARCHS         — swift build arch flags (default: "--arch arm64 --arch x86_64").
#                         Override with "--arch $(uname -m)" for a fast native-only dev build.
#
# Optional update configuration:
#   BUILD_NUMBER:           monotonically increasing CFBundleVersion (defaults to VERSION's numeric part)
#   SPARKLE_FEED_URL:       HTTPS appcast URL; requires SPARKLE_PUBLIC_ED_KEY
#   SPARKLE_PUBLIC_ED_KEY:  base64 Ed25519 PUBLIC key (never the private key)
#   UPDATE_CHANNEL_NAME:   optional visible channel label for test/distribution builds
#   SWIFT_BUILD_SYSTEM:     optional SwiftPM build system (e.g. native)
#   LOCAL_SIGNING_IDENTITY: optional stable local identity for non-notarized test builds
#   DMG_STAGING_ROOT:       existing parent for a fresh staging dir (e.g. /private/tmp)
#                           to avoid file-provider FinderInfo stamping in synced folders
#
# Environment variables for proper signing/notarization:
#   APPLE_DEVELOPER_ID  — "Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE      — Keychain profile name (created via `xcrun notarytool store-credentials`)

set -euo pipefail

APP_NAME="Mac Manager"
BUNDLE_ID="com.wenkesongli.MacManager"
VERSION="${VERSION:-$(cat VERSION 2>/dev/null | tr -d '[:space:]' || echo '1.0.0')}"
BUILD_NUMBER="${BUILD_NUMBER:-${VERSION%%-*}}"
if [[ ! "$BUILD_NUMBER" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
    echo "ERROR: BUILD_NUMBER must have one to three numeric components"
    exit 1
fi
SWIFT_BUILD_OPTIONS=()
if [[ -n "${SWIFT_BUILD_SYSTEM:-}" ]]; then
    SWIFT_BUILD_OPTIONS+=(--build-system "$SWIFT_BUILD_SYSTEM")
fi
# BUILD_DIR is resolved AFTER the build via `swift build --show-bin-path`:
# multi-arch builds emit to .build/apple/Products/Release/ while single-arch
# (BUILD_ARCHS override) emits to .build/<triple>/release/. Hardcoding one of
# them silently bundles stale binaries from the other (a 1.9.0 app shipped in
# a 1.10.0 wrapper during dev-install testing — binary and Info.plist drift).
DMG_DIR=".build/dmg"
if [[ -n "${DMG_STAGING_ROOT:-}" ]]; then
    DMG_DIR=$(mktemp -d "${DMG_STAGING_ROOT%/}/macmanager-staging.XXXXXX")
fi
DMG_NAME="MacManager-${VERSION}.dmg"

# Detect signing capability
APP_ONLY=false
if [[ "${1:-}" == "--app-only" ]]; then
    APP_ONLY=true
fi
NOTARIZE=false
SIGNING_IDENTITY="${LOCAL_SIGNING_IDENTITY:--}"  # ad-hoc unless explicitly configured
if [[ "${1:-}" == "--notarize" ]]; then
    NOTARIZE=true
    if [[ -z "${APPLE_DEVELOPER_ID:-}" ]]; then
        echo "ERROR: --notarize requires APPLE_DEVELOPER_ID env var"
        echo "Example: export APPLE_DEVELOPER_ID='Developer ID Application: John Doe (ABC123XYZ)'"
        exit 1
    fi
    if [[ -z "${NOTARY_PROFILE:-}" ]]; then
        echo "ERROR: --notarize requires NOTARY_PROFILE env var"
        echo "Set it up first: xcrun notarytool store-credentials 'MacManager' --apple-id YOU@example.com --team-id TEAMID"
        exit 1
    fi
    SIGNING_IDENTITY="$APPLE_DEVELOPER_ID"
fi

LOCAL_KEYCHAIN=""
LOCAL_SIGNING_DIR="$HOME/Library/Application Support/Mac Manager/Signing"
if [[ "$NOTARIZE" == false && -z "${LOCAL_SIGNING_IDENTITY:-}" && -f "$LOCAL_SIGNING_DIR/identity.sha1" ]]; then
    # This opt-in keychain is local to the developer, outside the checkout.
    # Never silently revert to an ad-hoc signature if a configured key fails.
    LOCAL_KEYCHAIN="$LOCAL_SIGNING_DIR/local.keychain-db"
    SIGNING_IDENTITY=$(tr -d '[:space:]' < "$LOCAL_SIGNING_DIR/identity.sha1")
    [[ "$SIGNING_IDENTITY" =~ ^[A-Fa-f0-9]{40}$ && -f "$LOCAL_KEYCHAIN" ]] || { echo "Invalid local signing configuration"; exit 1; }
fi

# Rebuilds signed by the local Mac Manager identity should stay on the
# repository's signed update channel. Unconfigured ad-hoc builds stay isolated.
if [[ -n "$LOCAL_KEYCHAIN" && -z "${SPARKLE_FEED_URL:-}" && -z "${SPARKLE_PUBLIC_ED_KEY:-}" ]]; then
    source "$(dirname "$0")/macmanager-channel.sh"
fi

# Stapling and validating fetch the ticket from Apple's CloudKit service,
# which sometimes drops the connection ("-1005 The network connection was
# lost", error 68) after notarization already succeeded. Retry instead of
# failing the whole release.
stapler_with_retry() {
    local attempt
    for attempt in 1 2 3 4; do
        if xcrun stapler "$@"; then
            return 0
        fi
        if [[ $attempt -lt 4 ]]; then
            echo "  stapler $1 failed (attempt ${attempt}/4), retrying in $((attempt * 15))s..."
            sleep $((attempt * 15))
        fi
    done
    echo "ERROR: stapler $1 failed after 4 attempts"
    return 1
}

echo "=== Building Mac Manager v${VERSION} ==="
echo "Signing identity: $SIGNING_IDENTITY"
echo "Notarize: $NOTARIZE"
echo ""

# Step 1: Build release as a universal (arm64 + x86_64) binary
BUILD_ARCHS="${BUILD_ARCHS:---arch arm64 --arch x86_64}"
echo "[1/7] Building release binaries (${BUILD_ARCHS})..."
# Bash 3.2 treats an empty array as unset under nounset; expand it only when set.
swift build ${SWIFT_BUILD_OPTIONS[@]+"${SWIFT_BUILD_OPTIONS[@]}"} -c release ${BUILD_ARCHS} --product MacManager
swift build ${SWIFT_BUILD_OPTIONS[@]+"${SWIFT_BUILD_OPTIONS[@]}"} -c release ${BUILD_ARCHS} --product MacManagerMenu
swift build ${SWIFT_BUILD_OPTIONS[@]+"${SWIFT_BUILD_OPTIONS[@]}"} -c release ${BUILD_ARCHS} --product MacManagerBrowser
swift build ${SWIFT_BUILD_OPTIONS[@]+"${SWIFT_BUILD_OPTIONS[@]}"} -c release ${BUILD_ARCHS} --product MacManagerLid
BUILD_DIR=$(swift build ${SWIFT_BUILD_OPTIONS[@]+"${SWIFT_BUILD_OPTIONS[@]}"} -c release ${BUILD_ARCHS} --product MacManager --show-bin-path)
echo "  → Binaries: ${BUILD_DIR}"

# Step 2: Create .app bundle
echo "[2/7] Creating app bundle..."
APP_BUNDLE="${DMG_DIR}/${APP_NAME}.app"
rm -rf "${DMG_DIR}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BUILD_DIR}/MacManager" "${APP_BUNDLE}/Contents/MacOS/"
cp assets/mark.svg "${APP_BUNDLE}/Contents/Resources/mark.svg"
echo "  → Compiling local PP-OCRv5 models"
swift scripts/compile-ocr.swift Resources/PaddleOCR "${APP_BUNDLE}/Contents/Resources/PaddleOCR"
bash scripts/package-licenses.sh "${APP_BUNDLE}/Contents/Resources"

cat > "${APP_BUNDLE}/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>ru</string>
        <string>de</string>
        <string>zh-Hans</string>
        <string>zh-Hant</string>
        <string>fr</string>
        <string>it</string>
        <string>es</string>
        <string>pt-BR</string>
        <string>ja</string>
        <string>ko</string>
        <string>tr</string>
        <string>fa</string>
        <string>nl</string>
        <string>sv</string>
        <string>pl</string>
        <string>ar</string>
        <string>hi</string>
        <string>th</string>
        <string>vi</string>
        <string>id</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>MacManager</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>NSHumanReadableCopyright</key>
    <string>Mac Manager 3.0 · 文可颂 · github.com/wenkesong-li/MacManager</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSUIElement</key>
    <true/>
    <key>LSMultipleInstancesProhibited</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>用于在优化工具中查看和管理登录项。Allow System Events to show and manage login items in Optimization.</string>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict><key>default</key><string>Mac Manager · 访达增强</string></dict>
            <key>NSPortName</key><string>Mac Manager</string>
            <key>NSMessage</key><string>browseSelection</string>
            <key>NSSendTypes</key><array><string>public.file-url</string></array>
            <key>NSSendFileTypes</key><array><string>public.item</string></array>
            <key>NSRequiredContext</key>
            <dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
        </dict>
    </array>
    <key>NSScreenCaptureUsageDescription</key>
    <string>用于截图、识别文字和录屏，录屏可选系统声音。实时菜单栏打开时只预览顶部菜单栏区域，预览图不会保存。</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>仅在你选择麦克风作为录屏音源时录制声音。</string>
    <key>NSDesktopFolderUsageDescription</key>
    <string>Show screenshots from the screenshot folder you selected.</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Image</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.png</string>
                <string>public.jpeg</string>
                <string>public.heic</string>
                <string>org.webmproject.webp</string>
                <string>com.compuserve.gif</string>
                <string>public.tiff</string>
                <string>com.microsoft.bmp</string>
            </array>
        </dict>
    </array>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.wenkesongli.MacManager.deeplink</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>macmanager</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

python3 scripts/configure-updates.py "${APP_BUNDLE}/Contents/Info.plist"
SPARKLE_SOURCE="${BUILD_DIR}/Sparkle.framework"
if [[ ! -d "$SPARKLE_SOURCE" ]]; then
    SPARKLE_SOURCE=".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
fi
if [[ ! -d "$SPARKLE_SOURCE" ]]; then
    echo "ERROR: Sparkle.framework missing after build"
    exit 1
fi
mkdir -p "${APP_BUNDLE}/Contents/Frameworks"
ditto "$SPARKLE_SOURCE" "${APP_BUNDLE}/Contents/Frameworks/Sparkle.framework"

if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/"
fi

# Step 2.5: Nest the menu bar widget inside the main app as a LoginItem.
# SMAppService.loginItem(identifier:) expects the helper at this exact path
# (Contents/Library/LoginItems/<helper>.app), and the helper's bundle id
# is what gets passed to register(). LSUIElement=true keeps it off the
# Dock; it lives in the menu bar only.
echo "[2.5/7] Bundling MacManagerMenu widget..."
MENU_APP="${APP_BUNDLE}/Contents/Library/LoginItems/MacManagerMenu.app"
mkdir -p "${MENU_APP}/Contents/MacOS"
mkdir -p "${MENU_APP}/Contents/Resources"

cp "${BUILD_DIR}/MacManagerMenu" "${MENU_APP}/Contents/MacOS/"
cp assets/mark.svg "${MENU_APP}/Contents/Resources/mark.svg"

cat > "${MENU_APP}/Contents/Info.plist" << MENU_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>ru</string>
        <string>de</string>
        <string>zh-Hans</string>
        <string>zh-Hant</string>
        <string>fr</string>
        <string>it</string>
        <string>es</string>
        <string>pt-BR</string>
        <string>ja</string>
        <string>ko</string>
        <string>tr</string>
        <string>fa</string>
        <string>nl</string>
        <string>sv</string>
        <string>pl</string>
        <string>ar</string>
        <string>hi</string>
        <string>th</string>
        <string>vi</string>
        <string>id</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>MacManagerMenu</string>
    <key>CFBundleIdentifier</key>
    <string>com.wenkesongli.MacManager.menu</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Mac Manager Menu</string>
    <key>CFBundleDisplayName</key>
    <string>Mac Manager Menu</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
MENU_PLIST

if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "${MENU_APP}/Contents/Resources/"
fi

# The Finder launcher is a regular Dock app, not a separately registered login item.
BROWSER_APP="${APP_BUNDLE}/Contents/Helpers/MacManagerBrowser.app"
mkdir -p "${BROWSER_APP}/Contents/MacOS" "${BROWSER_APP}/Contents/Resources/"{en,zh-Hans,zh-Hant}.lproj
cp "${BUILD_DIR}/MacManagerBrowser" "${BROWSER_APP}/Contents/MacOS/"
LID_HELPER="${APP_BUNDLE}/Contents/Helpers/MacManagerLid"
cp "${BUILD_DIR}/MacManagerLid" "$LID_HELPER"
cat > "${BROWSER_APP}/Contents/Info.plist" << BROWSER_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>MacManagerBrowser</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}.browser</string>
    <key>CFBundleName</key><string>MacManagerBrowser</string>
    <key>CFBundleDisplayName</key><string>MacManagerBrowser</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
BROWSER_PLIST
for locale in en zh-Hans zh-Hant; do
    case "$locale" in
        en) browser_name="File Browser" ;;
        zh-Hans) browser_name="访达增强" ;;
        zh-Hant) browser_name="訪達增強" ;;
    esac
    printf '"CFBundleName" = "%s";\n"CFBundleDisplayName" = "%s";\n' "$browser_name" "$browser_name" > "${BROWSER_APP}/Contents/Resources/${locale}.lproj/InfoPlist.strings"
done

FINDER_EXTENSION="${APP_BUNDLE}/Contents/PlugIns/MacManagerFinder.appex"
bash scripts/build-finder-extension.sh "$FINDER_EXTENSION" "$VERSION" "$BUILD_NUMBER" ${BUILD_ARCHS}

# Step 3: Entitlements (needed for notarization with hardened runtime).
# Keep this OUTSIDE the DMG staging folder — it is codesign input only and
# must not appear as a loose file on the mounted disk image (issue #149).
echo "[3/7] Creating entitlements..."
ENTITLEMENTS_FILE=".build/entitlements.plist"
mkdir -p .build
cat > "${ENTITLEMENTS_FILE}" << ENTITLEMENTS
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.automation.apple-events</key>
    <true/>
</dict>
</plist>
ENTITLEMENTS

# Step 4: Sign the app
echo "[4/7] Signing app bundle..."
# Only remove resource-fork/Finder metadata from our generated staging copy.
# Never remove quarantine from downloads or modify the installed application.
xattr -r -d com.apple.FinderInfo "${APP_BUNDLE}" 2>/dev/null || true
xattr -r -d com.apple.ResourceFork "${APP_BUNDLE}" 2>/dev/null || true
SIGN_OPTIONS=(--force --sign "$SIGNING_IDENTITY")
if [[ -n "$LOCAL_KEYCHAIN" ]]; then
    security unlock-keychain -p "$(security find-generic-password -a MacManager -s "$BUNDLE_ID.local-signing" -w)" "$LOCAL_KEYCHAIN"
    trap 'security lock-keychain "$LOCAL_KEYCHAIN"' EXIT
    SIGN_OPTIONS+=(--keychain "$LOCAL_KEYCHAIN" --timestamp=none)
fi
if [[ "$NOTARIZE" == "true" ]]; then
    SIGN_OPTIONS+=(--options runtime --timestamp)
fi
SPARKLE_BUNDLE="${APP_BUNDLE}/Contents/Frameworks/Sparkle.framework"
SPARKLE_VERSION="${SPARKLE_BUNDLE}/Versions/B"
# Sign nested executable bundles inside out. Do not rely on --deep to infer
# entitlements or the identity of Sparkle's installer components.
for component in \
    "${SPARKLE_VERSION}/Autoupdate" \
    "${SPARKLE_VERSION}/Updater.app" \
    "${SPARKLE_VERSION}/XPCServices/Installer.xpc" \
    "${SPARKLE_VERSION}/XPCServices/Downloader.xpc" \
    "${SPARKLE_BUNDLE}" \
    "${BROWSER_APP}" \
    "${MENU_APP}"; do
    codesign "${SIGN_OPTIONS[@]}" "$component"
done
LID_SIGN_OPTIONS=("${SIGN_OPTIONS[@]}" --identifier "$BUNDLE_ID.LidHelper")
if [[ "$NOTARIZE" != "true" ]]; then
    LID_SIGN_OPTIONS+=(--options runtime)
fi
codesign "${LID_SIGN_OPTIONS[@]}" "$LID_HELPER"
codesign "${SIGN_OPTIONS[@]}" --entitlements Extensions/MacManagerFinder/Finder.entitlements "$FINDER_EXTENSION"
codesign "${SIGN_OPTIONS[@]}" --entitlements "${ENTITLEMENTS_FILE}" "${APP_BUNDLE}"

if [[ -n "$LOCAL_KEYCHAIN" ]]; then
    security lock-keychain "$LOCAL_KEYCHAIN"
    trap - EXIT
fi

# Verify signature
codesign --verify --deep --strict --verbose=1 "${APP_BUNDLE}" 2>&1 | head -3
# Inspect the packaged app and every nested Sparkle/menu executable, rather
# than trusting a scan of the main SwiftPM product alone.
bash scripts/check-network-surface.sh "${APP_BUNDLE}"

# --app-only: stop here with the signed bundle (dev-install path).
if [[ "$APP_ONLY" == "true" ]]; then
    echo ""
    echo "=== App bundle ready (skipped DMG/notarization) ==="
    echo "App: ${APP_BUNDLE}"
    printf '%s\n' "${APP_BUNDLE}" > .build/last-app-path
    exit 0
fi

# Step 4.5: Notarize + STAPLE the app itself, BEFORE packaging it into the DMG.
# Stapling embeds the notarization ticket in the app bundle, so the copied-out
# app (Homebrew/DMG installs put a fresh copy in /Applications) verifies
# OFFLINE. Previously only the DMG was stapled and the app relied on an online
# Gatekeeper check on first launch; when that check didn't complete, macOS
# showed "Apple could not verify Mac Manager..." and blocked it. Stapling the app
# removes that online dependency. This is a separate submission from the DMG
# below, but it is the only way to ship a DMG that contains a stapled app.
if [[ "$NOTARIZE" == "true" ]]; then
    echo "[5/7] Notarizing + stapling the app bundle..."
    # Keep the zip outside the DMG staging folder so it can never leak into
    # the image even if a later step forgets to delete it (issue #149).
    APP_ZIP=".build/${APP_NAME}-notarize.zip"
    ditto -c -k --keepParent "${APP_BUNDLE}" "${APP_ZIP}"
    xcrun notarytool submit "${APP_ZIP}" \
        --keychain-profile "${NOTARY_PROFILE}" \
        --wait
    rm -f "${APP_ZIP}"
    stapler_with_retry staple "${APP_BUNDLE}"
    stapler_with_retry validate "${APP_BUNDLE}"
    echo "  → App notarized and stapled (verifies offline)"
fi

# Step 6: Create DMG (now containing the stapled app + Applications link).
# Strip build-only junk and add the /Applications drop target first so the
# mounted image is a normal drag-to-install disk (issue #149).
echo "[6/7] Creating DMG..."
bash "$(dirname "$0")/prepare-dmg-staging.sh" "${DMG_DIR}"
hdiutil create -volname "${APP_NAME}" \
    -srcfolder "${DMG_DIR}" \
    -ov -format UDZO \
    ".build/${DMG_NAME}" > /dev/null

# Sign the DMG
if [[ "$NOTARIZE" == "true" ]]; then
    codesign --force --sign "$SIGNING_IDENTITY" --timestamp ".build/${DMG_NAME}"
    echo "  → DMG signed with Developer ID"
fi

# Step 7: Notarize + staple the DMG so opening the downloaded disk image itself
# is clean. The app inside was already notarized AND stapled in Step 5, so it
# verifies offline once copied out; this step just covers the DMG wrapper.
if [[ "$NOTARIZE" == "true" ]]; then
    echo "[7/7] Notarizing DMG..."
    xcrun notarytool submit ".build/${DMG_NAME}" \
        --keychain-profile "${NOTARY_PROFILE}" \
        --wait
    stapler_with_retry staple ".build/${DMG_NAME}"
    stapler_with_retry validate ".build/${DMG_NAME}"
    echo "  → Notarization complete (DMG stapled; app inside stapled too)"
else
    echo "[7/7] Skipping notarization (no --notarize flag)"
fi

# Compute SHA256 for Homebrew Cask
SHA256=$(shasum -a 256 ".build/${DMG_NAME}" | awk '{print $1}')

echo ""
echo "=== Build complete ==="
echo "DMG:    .build/${DMG_NAME}"
echo "Size:   $(du -h ".build/${DMG_NAME}" | cut -f1)"
echo "SHA256: ${SHA256}"
