#!/bin/bash
#
# build.sh - compiles the Swift sources and assembles PadGrid.app
#
# Usage:  ./build.sh
# Result: ./build/PadGrid.app
#
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

APP_NAME="PadGrid"
EXECUTABLE_NAME="PadGrid"
BUNDLE_ID="com.padgrid.launchpad"
VERSION="${PADGRID_VERSION:-1.0}"
BUILD_NUMBER="1"
MIN_MACOS="13.0"
TARGET="arm64-apple-macos${MIN_MACOS}"

BUILD_DIR="build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> Target: ${TARGET} (Apple Silicon)"

if ! command -v swiftc >/dev/null 2>&1; then
    echo "error: swiftc not found. Install Xcode or the Command Line Tools." >&2
    exit 1
fi

echo "==> Preparing bundle at ${APP_BUNDLE}"
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

echo "==> Compiling Swift sources"
swiftc \
    -O \
    -target "${TARGET}" \
    -framework AppKit \
    -o "${MACOS_DIR}/${EXECUTABLE_NAME}" \
    Sources/main.swift \
    Sources/AppDelegate.swift \
    Sources/LaunchpadWindow.swift \
    Sources/AppScanner.swift \
    Sources/AppDirectoryWatcher.swift \
    Sources/SupportDirectory.swift \
    Sources/CategoryStore.swift \
    Sources/AppOrderStore.swift \
    Sources/CategoryBarView.swift \
    Sources/Preferences.swift \
    Sources/IconLibrary.swift \
    Sources/PreferencesSheet.swift \
    Sources/FolderEditorSheet.swift \
    Sources/LaunchpadGridView.swift \
    Sources/LaunchpadView.swift

echo "==> Copying icon library"
if [ -d "Resources/Icons" ]; then
    mkdir -p "${RESOURCES_DIR}/Icons"
    cp -R Resources/Icons/. "${RESOURCES_DIR}/Icons/"
else
    echo "    warning: Resources/Icons is missing, the folder icon picker will be empty"
fi

echo "==> Rendering app icon"
ICON_TOOL="${BUILD_DIR}/iconmaker"
swiftc -O -parse-as-library -target "${TARGET}" -o "${ICON_TOOL}" Tools/IconMaker.swift
rm -rf "${BUILD_DIR}/AppIcon.iconset"
"${ICON_TOOL}" "${BUILD_DIR}/AppIcon.iconset"
iconutil -c icns "${BUILD_DIR}/AppIcon.iconset" -o "${RESOURCES_DIR}/AppIcon.icns"

echo "==> Writing Info.plist"
cat > "${CONTENTS_DIR}/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${EXECUTABLE_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS}</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
</dict>
</plist>
PLIST

plutil -lint "${CONTENTS_DIR}/Info.plist" >/dev/null

printf 'APPL????' > "${CONTENTS_DIR}/PkgInfo"

echo "==> Signing (ad hoc)"
if codesign --force --sign - "${APP_BUNDLE}" >/dev/null 2>&1; then
    echo "    signed"
else
    echo "    skipped (codesign unavailable)"
fi

xattr -cr "${APP_BUNDLE}" 2>/dev/null || true

# The app was called Launchpad before. Remove that old build, so only one
# PadGrid.app is left.
echo "==> Telling Launch Services about the app"
if [ -d "${BUILD_DIR}/Launchpad.app" ]; then
    rm -rf "${BUILD_DIR}/Launchpad.app" 2>/dev/null || true
    echo "    removed the old build/Launchpad.app"
fi

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [ -x "${LSREGISTER}" ]; then
    if "${LSREGISTER}" -f "${APP_BUNDLE}" >/dev/null 2>&1; then
        echo "    registered ${APP_NAME} with Launch Services"
    fi
fi

echo ""
echo "Built ${APP_BUNDLE}"
echo "Drag ${APP_BUNDLE} into your Dock, or open it with: open ${APP_BUNDLE}"
