#!/bin/bash
# Builds a universal (Apple Silicon + Intel) ClipStash.app into ./build and signs it.
#   VERSION        version string for Info.plist (default: the value in Info.plist); also accepted as $1
#   SIGN_IDENTITY  codesigning identity (default: a "* Local Signing" certificate if present, else ad hoc)
# Needs Xcode (its SDK brings Liquid Glass and compiles the String Catalog) and XcodeGen (`brew install xcodegen`).
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:-${VERSION:-}}"

# Use Xcode even when xcode-select still points at the Command Line Tools.
if ! xcodebuild -version >/dev/null 2>&1; then
    if [[ -d /Applications/Xcode.app ]]; then
        export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    else
        echo "Xcode is required to build the app. (The Command Line Tools are enough for 'swift test'.)" >&2
        exit 1
    fi
fi
command -v xcodegen >/dev/null || { echo "XcodeGen is required: brew install xcodegen" >&2; exit 1; }

xcodegen generate --quiet
xcodebuild -project ClipStash.xcodeproj -scheme ClipStash -configuration Release \
    -destination "generic/platform=macOS" -derivedDataPath .build/xcodebuild ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO -quiet build

# Add strings that are new in the code to the String Catalog, as Xcode's editor does (existing
# translations and plural forms are kept; strings no longer used are marked stale).
xcrun xcstringstool sync Resources/Localizable.xcstrings \
    --stringsdata $(find .build/xcodebuild/Build/Intermediates.noindex -path "*Release*/arm64/*.stringsdata")

APP=build/ClipStash.app
rm -rf "$APP"
mkdir -p build
ditto .build/xcodebuild/Build/Products/Release/ClipStash.app "$APP"
if [[ -n "$VERSION" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

# Sign with a stable certificate when available so macOS keeps granted permissions across rebuilds
# (an ad-hoc signature changes on every build, which makes macOS ask again).
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -p codesigning 2>/dev/null | awk -F'"' '/Local Signing"/ {print $2; exit}')}"
# Hardened runtime: required for notarization. The app needs no entitlements (no JIT, no plug-ins).
codesign --force --deep --options runtime --sign "${IDENTITY:--}" --identifier dev.clipstash.ClipStash "$APP"
echo "Built $(pwd)/$APP ($(lipo -archs "$APP/Contents/MacOS/ClipStash"), version $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist"), signed by ${IDENTITY:-ad hoc})"
