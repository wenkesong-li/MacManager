#!/bin/bash
# App extensions use NSExtensionMain, not the normal executable entry point.
set -eu
bundle="$1"
version="$2"
number="$3"
shift 3
archs=()
sdk="$(xcrun --sdk macosx --show-sdk-path)"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --arch) archs+=("$2"); shift 2 ;;
        --sdk) sdk="$2"; shift 2 ;;
        *) shift ;;
    esac
done
if [ "${#archs[@]}" -eq 0 ]; then archs+=("$(uname -m)"); fi
out="$bundle/Contents/MacOS"
mkdir -p "$out"
slices=()
for arch in "${archs[@]}"; do
    file=".build/MacManagerFinder-$arch"
    xcrun swiftc -O -sdk "$sdk" -target "$arch-apple-macosx14" \
        -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain \
        -module-name MacManagerFinder Sources/MacClean/Services/FinderMenuMessage.swift \
        Extensions/MacManagerFinder/FinderSync.swift -o "$file"
    slices+=("$file")
done
xcrun lipo -create "${slices[@]}" -output "$out/MacManagerFinder"
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleIdentifier</key><string>com.wenkesongli.MacManager.Finder</string>
    <key>CFBundleName</key><string>Mac Manager Finder</string>
    <key>CFBundleDisplayName</key><string>Mac Manager</string>
    <key>CFBundleExecutable</key><string>MacManagerFinder</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundlePackageType</key><string>XPC!</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$number</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key><string>com.apple.FinderSync</string>
        <key>NSExtensionPrincipalClass</key><string>MacManagerFinder</string>
    </dict>
</dict>
</plist>
PLIST
