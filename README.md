# PadGrid

PadGrid is a native Launchpad replacement for macOS, written in Swift and
AppKit. It shows a full-screen grid of your apps on the screen with the
cursor, so one click or one keystroke gets you to any app.

- Apple Silicon only, macOS 13 or newer
- No dependencies, no private APIs, no network access
- Built with `./build.sh` to `build/PadGrid.app`

## Install

Download the disk image from the
[latest release](https://github.com/santscho/PadGrid/releases/latest), open it,
and drag **PadGrid** to **Applications**. The disk image also holds
`Install.command`, which installs to `~/Applications` for you.

The build is ad-hoc signed, not notarized by Apple. On first launch, open
System Settings > Privacy & Security and click **Open Anyway** if macOS
blocks the app.

PadGrid works best from the Dock. To keep it in the Dock, start it once,
then select **Keep in Dock** in its Dock menu.

## Use

| Action | Result |
| --- | --- |
| Click the PadGrid Dock icon | Shows the overlay on the cursor screen |
| Click an app | Launches it and hides the overlay |
| Type | Searches apps by name |
| Arrow keys, then Return | Selects and launches an app |
| Page Up / Page Down | Changes page |
| Esc | Closes an open folder, then hides the overlay |
| Click empty space | Hides the overlay |

Right-click an app for **Open** and **Move to Category**. Right-click empty
space for a new category and for **Preferences…**.

## Categories and folders

You can group apps into categories, which appear as chips above the grid.
The preferences window switches between chips (`bar`) and folders
(`folders`). In folder mode, a category is a folder with its own icon and
colour:

- Click the folder to open it. Esc goes back.
- Right-click a folder for **Icon & Colour…**, rename and delete.
- Drag apps onto a folder or a chip to put them inside.

The folder editor gives you a grid of icons plus eight folder colours.
The icon set is drawn from simple line glyphs that ship with the app.

## Look and feel

The preferences window holds:

- **Screen mode**: Automatic, Light or Dark.
- **Category view**: chips or folders.
- **Folder colours**: eight colour slots, set with the macOS colour picker,
  plus named presets.
- **Folder icon colour**: Automatic, White or Black. Automatic picks black
  symbols on light folders and white symbols on dark folders.

## Settings

PadGrid saves its settings in `~/Library/Application Support/PadGrid`:
`preferences.json`, `categories.json` and `order.json`. Delete that folder to
start again.

## Build from source

You need the Xcode Command Line Tools. No other tools, packages or accounts.

```sh
./build.sh
open build/PadGrid.app
```

To make a release disk image:

```sh
./make-dmg.sh
```

This writes `dist/PadGrid-<version>-arm64.dmg` and its SHA-256 checksum.

Releases are built by GitHub Actions. Push a tag such as `v1.1` and the
workflow builds the app and the disk image, then attaches both the image and
its checksum to the release for that tag.

## Layout

| Path | Contents |
| --- | --- |
| `Sources/` | Swift sources: overlay window, grid, folders, settings |
| `Resources/Icons/` | Glyphs for folder icons |
| `Categories/` | Category starter lists |
| `Tools/IconMaker.swift` | Draws the app icon during the build |
| `installer/` | Files that go into the disk image |
| `build.sh` | Builds the app bundle |
| `make-dmg.sh` | Builds the release disk image |

## Licence

MIT. See [LICENSE](LICENSE).
