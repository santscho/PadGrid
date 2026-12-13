#!/bin/bash
#
# make-dmg.sh - builds PadGrid.app and packs it into a release disk image
#
# Usage:  ./make-dmg.sh
# Result: dist/PadGrid-<version>-arm64.dmg
#         dist/PadGrid-<version>-arm64.dmg.sha256
#
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

APP_NAME="PadGrid"
# The version comes from PADGRID_VERSION when it is set (release builds),
# then from the built app, then from the fallback.
VERSION="${PADGRID_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' build/PadGrid.app/Contents/Info.plist 2>/dev/null || echo 1.0)}"
export PADGRID_VERSION="${VERSION}"

./build.sh

DMG_NAME="${APP_NAME}-${VERSION}-arm64.dmg"
DIST_DIR="dist"
STAGING_DIR="build/dmg-staging"
VOLUME_NAME="${APP_NAME} ${VERSION}"

echo "==> Staging ${STAGING_DIR}"
rm -rf "${STAGING_DIR}" "${DIST_DIR}/${DMG_NAME}" "${DIST_DIR}/${DMG_NAME}.sha256"
mkdir -p "${STAGING_DIR}" "${DIST_DIR}"

/usr/bin/ditto "build/${APP_NAME}.app" "${STAGING_DIR}/${APP_NAME}.app"
/usr/bin/ditto installer/Install.command "${STAGING_DIR}/Install.command"
/usr/bin/ditto installer/README.txt "${STAGING_DIR}/README.txt"
chmod +x "${STAGING_DIR}/Install.command"
ln -s /Applications "${STAGING_DIR}/Applications"

echo "==> Creating ${DIST_DIR}/${DMG_NAME}"
hdiutil create \
    -volname "${VOLUME_NAME}" \
    -srcfolder "${STAGING_DIR}" \
    -fs HFS+ \
    -format UDZO \
    -quiet \
    "${DIST_DIR}/${DMG_NAME}"

echo "==> Writing checksum"
(cd "${DIST_DIR}" && shasum -a 256 "${DMG_NAME}" > "${DMG_NAME}.sha256")

rm -rf "${STAGING_DIR}"

echo ""
echo "Built ${DIST_DIR}/${DMG_NAME}"
cat "${DIST_DIR}/${DMG_NAME}.sha256"
