//
//  Preferences.swift
//  Launchpad
//
//  User settings for the overlay: category view mode and folder colours.
//  Stored as JSON in Application Support. No network access.
//

import AppKit

enum CategoryViewMode: String, Codable {
    /// Category chips below the search bar.
    case bar
    /// Categories as folders inside the app grid.
    case folders
}

/// Dark or light overlay. Automatic follows the macOS setting.
enum ScreenMode: String, Codable, CaseIterable {
    case auto
    case light
    case dark

    var title: String {
        switch self {
        case .auto: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    /// The appearance to put on the overlay window. A nil value follows macOS.
    var appearance: NSAppearance? {
        switch self {
        case .auto: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Colours for the overlay chrome. They flip with the screen mode, so text
/// stays readable on the light and the dark blur.
enum OverlayTone {

    static func isDark(in appearance: NSAppearance? = nil) -> Bool {
        let resolved = appearance ?? NSAppearance.currentDrawing()
        return resolved.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Text, lines and icons.
    static func ink(_ alpha: CGFloat = 1, in appearance: NSAppearance? = nil) -> NSColor {
        let base: NSColor = isDark(in: appearance) ? .white : .black
        return base.withAlphaComponent(alpha)
    }

    /// Panel fills behind controls.
    static func backdrop(_ alpha: CGFloat, in appearance: NSAppearance? = nil) -> NSColor {
        let base: NSColor = isDark(in: appearance) ? .black : .white
        return base.withAlphaComponent(alpha)
    }

    /// Shadows and glows.
    static func shadow(_ alpha: CGFloat, in appearance: NSAppearance? = nil) -> NSColor {
        let base: NSColor = isDark(in: appearance) ? .black : .white
        return base.withAlphaComponent(alpha)
    }
}

/// Colour of the symbol drawn on a category folder. Automatic picks black on
/// light folders and white on dark folders, so the symbol stays readable.
enum FolderIconTint: String, Codable, CaseIterable {
    case auto
    case white
    case black

    var title: String {
        switch self {
        case .auto: return "Automatic"
        case .white: return "White"
        case .black: return "Black"
        }
    }

    /// The colour for the symbol on a folder of the given colour.
    func color(onFolder color: NSColor) -> NSColor {
        switch self {
        case .white: return .white
        case .black: return .black
        case .auto:
            let rgb = color.usingColorSpace(.sRGB) ?? .black
            let luminance = 0.2126 * rgb.redComponent
                + 0.7152 * rgb.greenComponent
                + 0.0722 * rgb.blueComponent
            return luminance > 0.6 ? .black : .white
        }
    }
}

/// Eight folder colours, saved under a name.
struct FolderTheme: Codable, Equatable {
    var name: String
    var colors: [String]
}

final class PreferencesStore {

    static let didChange = Notification.Name("LaunchpadPreferencesDidChange")

    /// Default palette: blue, teal, green, yellow, orange, red, purple, pink.
    static let defaultColors: [String] = [
        "#4C8DFF", "#2EC5B6", "#57C15C", "#F5C542",
        "#F59E42", "#EF5B5B", "#A66BF5", "#F06BAE"
    ]

    static let builtInThemes: [FolderTheme] = [
        FolderTheme(
            name: "Neon",
            colors: ["#FF2E97", "#B026FF", "#00E5FF", "#39FF88",
                     "#EFFF3C", "#FF8A00", "#FF3B3B", "#FF6BF0"]
        ),
        FolderTheme(
            name: "Pastel",
            colors: ["#A8C7FA", "#A7E8D6", "#B7E4A0", "#F7E4A0",
                     "#F9CBA7", "#F7B0B0", "#D6BCF2", "#F4C0DC"]
        ),
        FolderTheme(
            name: "Grayscale",
            colors: ["#F5F5F5", "#D9D9D9", "#BFBFBF", "#A6A6A6",
                     "#8C8C8C", "#737373", "#595959", "#404040"]
        ),
        FolderTheme(
            name: "Earth",
            colors: ["#8D6E63", "#A1887F", "#BCAAA4", "#6D4C41",
                     "#7CB342", "#9CCC65", "#C0CA33", "#FDD835"]
        ),
        FolderTheme(
            name: "Ocean",
            colors: ["#0B3954", "#087E8B", "#14B8A6", "#22D3EE",
                     "#38BDF8", "#60A5FA", "#818CF8", "#A78BFA"]
        )
    ]

    private struct Stored: Codable {
        var viewMode: CategoryViewMode
        var presetColors: [String]
        var savedThemes: [FolderTheme]
        /// Added later, so older files do not have it.
        var hiddenApps: [String]?
        /// Added later, so older files do not have it.
        var screenMode: ScreenMode?
        /// Added later, so older files do not have it.
        var iconTint: FolderIconTint?
    }

    private let fileURL: URL

    private(set) var viewMode: CategoryViewMode = .bar
    private(set) var screenMode: ScreenMode = .auto
    private(set) var iconTint: FolderIconTint = .auto
    private(set) var presetColors: [String] = PreferencesStore.defaultColors
    private(set) var savedThemes: [FolderTheme] = []
    /// Storage keys of the apps the user hid from the grid.
    private(set) var hiddenApps: [String] = []

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        load()
    }

    static func defaultFileURL() -> URL {
        SupportDirectory.fileURL("preferences.json")
    }

    // MARK: - Editing

    func setViewMode(_ mode: CategoryViewMode) {
        guard mode != viewMode else { return }
        viewMode = mode
        save()
        notify()
    }

    func setScreenMode(_ mode: ScreenMode) {
        guard mode != screenMode else { return }
        screenMode = mode
        save()
        notify()
    }

    func setIconTint(_ tint: FolderIconTint) {
        guard tint != iconTint else { return }
        iconTint = tint
        save()
        notify()
    }

    func setColor(_ hex: String, at index: Int) {
        guard presetColors.indices.contains(index) else { return }
        presetColors[index] = hex
        save()
        notify()
    }

    func setPresetColors(_ colors: [String]) {
        var resolved = Array(colors.prefix(8))
        while resolved.count < 8 {
            resolved.append(Self.defaultColors[resolved.count])
        }
        presetColors = resolved
        save()
        notify()
    }

    func applyTheme(_ theme: FolderTheme) {
        setPresetColors(theme.colors)
    }

    @discardableResult
    func saveTheme(named name: String) -> FolderTheme {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let theme = FolderTheme(
            name: cleaned.isEmpty ? "My colours" : cleaned,
            colors: presetColors
        )

        savedThemes.removeAll { $0.name.caseInsensitiveCompare(theme.name) == .orderedSame }
        savedThemes.append(theme)
        save()
        notify()
        return theme
    }

    func deleteTheme(named name: String) {
        savedThemes.removeAll { $0.name == name }
        save()
        notify()
    }

    func isHidden(_ key: String) -> Bool {
        hiddenApps.contains(key)
    }

    func setHidden(_ hidden: Bool, for key: String) {
        guard isHidden(key) != hidden else { return }

        if hidden {
            hiddenApps.append(key)
        } else {
            hiddenApps.removeAll { $0 == key }
        }

        save()
        notify()
    }

    // MARK: - Colours

    static func nsColor(hex: String) -> NSColor {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else {
            return .systemBlue
        }
        return NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    static func hex(from color: NSColor) -> String {
        let rgb = color.usingColorSpace(.sRGB) ?? .black
        return String(
            format: "#%02X%02X%02X",
            Int(round(rgb.redComponent * 255)),
            Int(round(rgb.greenComponent * 255)),
            Int(round(rgb.blueComponent * 255))
        )
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return }

        viewMode = stored.viewMode
        screenMode = stored.screenMode ?? .auto
        iconTint = stored.iconTint ?? .auto
        if stored.presetColors.count == 8 {
            presetColors = stored.presetColors
        }
        savedThemes = stored.savedThemes
        hiddenApps = stored.hiddenApps ?? []
    }

    private func save() {
        let stored = Stored(
            viewMode: viewMode,
            presetColors: presetColors,
            savedThemes: savedThemes,
            hiddenApps: hiddenApps,
            screenMode: screenMode,
            iconTint: iconTint
        )
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(stored).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("PadGrid: could not save preferences: \(error.localizedDescription)")
        }
    }

    private func notify() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}
