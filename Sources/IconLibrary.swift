//
//  IconLibrary.swift
//  Launchpad
//
//  The bundled open-source icon set (Lucide, ISC licence) that is shown when
//  the user picks an icon for a category folder. Icons are SVG files inside
//  the app bundle, drawn white.
//

import AppKit

struct LibraryIcon {
    let name: String
    let title: String
    let url: URL
}

final class IconLibrary {

    static let shared = IconLibrary()

    private(set) var icons: [LibraryIcon] = []
    private var cache: [String: NSImage] = [:]
    private var tintedCache: [String: NSImage] = [:]
    private var loaded = false

    private let directoryOverride: URL?

    init(directory: URL? = nil) {
        directoryOverride = directory
    }

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true

        let directory = directoryOverride
            ?? Bundle.main.resourceURL?.appendingPathComponent("Icons", isDirectory: true)

        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
              )
        else { return }

        icons = files
            .filter { $0.pathExtension.lowercased() == "svg" }
            .map { url in
                let name = url.deletingPathExtension().lastPathComponent
                return LibraryIcon(
                    name: name,
                    title: name.replacingOccurrences(of: "-", with: " ").capitalized,
                    url: url
                )
            }
            .sorted { $0.name < $1.name }
    }

    func image(named name: String) -> NSImage? {
        loadIfNeeded()

        if let cached = cache[name] { return cached }
        guard let icon = icons.first(where: { $0.name == name }),
              let image = NSImage(contentsOf: icon.url)
        else { return nil }

        image.size = NSSize(width: 24, height: 24)
        cache[name] = image
        return image
    }

    /// The icon with its white strokes in the given colour. A nil colour keeps
    /// the white icon.
    func image(named name: String, tint color: NSColor?) -> NSImage? {
        guard let base = image(named: name) else { return nil }
        guard let color else { return base }

        let key = name + "|" + PreferencesStore.hex(from: color)
        if let cached = tintedCache[key] { return cached }

        let tinted = Self.tinted(base, color: color)
        tintedCache[key] = tinted
        return tinted
    }

    /// A copy of a white icon with its strokes in the given colour.
    static func tinted(_ image: NSImage, color: NSColor) -> NSImage {
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(
                in: rect,
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0,
                respectFlipped: false,
                hints: [.interpolation: NSImageInterpolation.high]
            )
            color.setFill()
            rect.fill(using: .sourceIn)
            return true
        }
    }
}
