PadGrid 1.0 - macOS installer

Requirements: macOS 13 or newer, Apple Silicon.

AUTOMATED INSTALL

1. Open the PadGrid disk image.
2. Double-click Install.command.
3. If macOS blocks the script, open Terminal and run:

   bash "/Volumes/PadGrid 1.0/Install.command"

   Adjust the volume name if you renamed the mounted disk image.
4. The script installs to ~/Applications, removes the download quarantine
   and checks the ad-hoc signature.

MANUAL INSTALL

1. Drag PadGrid.app to Applications or to ~/Applications.
2. Open it.
3. If macOS blocks it, open System Settings > Privacy & Security, scroll to
   Security, click Open Anyway, then confirm.
   On macOS 13 and 14, you can also Control-click the app and choose Open.

NOTES

- This build is ad-hoc signed, not notarized by Apple. The first launch needs
  your approval; macOS remembers that approval afterward.
- PadGrid keeps its settings in ~/Library/Application Support/PadGrid.
- To uninstall, quit the app and delete ~/Applications/PadGrid.app.
- No administrator password is required for the automated install.
