#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_SOURCE="$SCRIPT_DIR/PadGrid.app"
INSTALL_DIR="$HOME/Applications"
DESTINATION="$INSTALL_DIR/PadGrid.app"
STAGING="$INSTALL_DIR/.PadGrid.installing.$$"
BACKUP="$INSTALL_DIR/.PadGrid.previous.$$"

if [[ ! -d "$APP_SOURCE" ]]; then
    echo "PadGrid.app was not found next to this installer." >&2
    echo "Run this script from the mounted PadGrid disk image." >&2
    exit 1
fi

cleanup() {
    /bin/rm -rf "$STAGING"
    if [[ -d "$BACKUP" && ! -d "$DESTINATION" ]]; then
        /bin/mv "$BACKUP" "$DESTINATION" 2>/dev/null || true
    fi
}
trap cleanup EXIT

echo "Installing PadGrid for $(whoami)..."
echo "Destination: $DESTINATION"

/bin/mkdir -p "$INSTALL_DIR"
/bin/rm -rf "$STAGING" "$BACKUP"
/usr/bin/ditto "$APP_SOURCE" "$STAGING"

# Remove the download quarantine from the copied app.
/usr/bin/xattr -dr com.apple.quarantine "$STAGING" 2>/dev/null || true

# The app is ad-hoc signed. This checks bundle integrity; it is not Apple
# notarization and does not replace the user's one-time Gatekeeper approval.
/usr/bin/codesign --verify --deep --strict "$STAGING"

if [[ -d "$DESTINATION" ]]; then
    /bin/mv "$DESTINATION" "$BACKUP"
fi

if ! /bin/mv "$STAGING" "$DESTINATION"; then
    echo "Could not move the new app into place." >&2
    exit 1
fi

/bin/rm -rf "$BACKUP"
trap - EXIT

echo "Installed: $DESTINATION"
echo
if [[ "${PADGRID_SKIP_LAUNCH:-0}" == "1" ]]; then
    echo "Launch skipped (PADGRID_SKIP_LAUNCH=1)."
else
    /usr/bin/open "$DESTINATION"
fi

echo "Done. Add PadGrid to your Dock to keep it one click away."
