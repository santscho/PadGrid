//
//  AppScanner.swift
//  Launchpad
//
//  Finds installed application bundles and loads their icons. Local only.
//

import AppKit

// MARK: - Model

struct AppItem: Identifiable, Equatable {
    let url: URL
    let name: String
    let bundleIdentifier: String?
    let icon: NSImage

    var id: String { url.path }

    /// Stable key for saved categories: the bundle identifier, or the path.
    var storageKey: String { bundleIdentifier ?? url.path }

    static func == (lhs: AppItem, rhs: AppItem) -> Bool {
        lhs.url == rhs.url
    }

    func matches(_ query: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if name.range(of: query, options: options) != nil { return true }
        if let bundleIdentifier, bundleIdentifier.range(of: query, options: options) != nil { return true }
        return false
    }
}

// MARK: - Scanner

final class AppScanner {

    private let fileManager = FileManager.default

    /// Names that belong to helpers and background agents, not to launchable apps.
    private static let blockedNameFragments = [
        "helper", "updater", "uninstaller", "installer", "crashpad", "reporter"
    ]

    /// The folders PadGrid reads for apps. The watcher uses the same list.
    static var searchFolders: [URL] {
        [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications", isDirectory: true)
        ]
    }

    private var roots: [URL] { Self.searchFolders }

    func scan() -> [AppItem] {
        var items: [AppItem] = []
        var seenPaths = Set<String>()
        var seenIdentifiers = Set<String>()

        for root in roots {
            for url in applicationURLs(in: root) {
                let resolvedPath = url.resolvingSymlinksInPath().standardizedFileURL.path
                if seenPaths.contains(resolvedPath) { continue }

                guard let item = makeItem(from: url) else { continue }

                if let identifier = item.bundleIdentifier?.lowercased() {
                    if seenIdentifiers.contains(identifier) { continue }
                    seenIdentifiers.insert(identifier)
                }

                seenPaths.insert(resolvedPath)
                items.append(item)
            }
        }

        return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Filesystem

    /// App bundles directly in `root`, plus one level of subfolders.
    private func applicationURLs(in root: URL) -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey]
        guard let entries = try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: []
        ) else { return [] }

        var urls: [URL] = []

        for entry in entries {
            guard !entry.lastPathComponent.hasPrefix(".") else { continue }

            let values = try? entry.resourceValues(forKeys: keys)
            let isHidden = values?.isHidden ?? false
            let isSymbolicLink = values?.isSymbolicLink ?? false

            if entry.pathExtension.lowercased() == "app" {
                // Some system apps are hidden symlinks, for example
                // /Applications/Safari.app -> /System/Cryptexes/...
                let allowed = !isHidden || isSymbolicLink
                if allowed, isDirectory(entry) {
                    urls.append(entry)
                }
                continue
            }

            guard !isHidden, isDirectory(entry) else { continue }

            // One level of subfolders only (for example vendor folders).
            guard let children = try? fileManager.contentsOfDirectory(
                at: entry,
                includingPropertiesForKeys: Array(keys),
                options: []
            ) else { continue }

            for child in children {
                guard child.pathExtension.lowercased() == "app",
                      !child.lastPathComponent.hasPrefix(".")
                else { continue }

                let childValues = try? child.resourceValues(forKeys: keys)
                let childHidden = childValues?.isHidden ?? false
                let childLink = childValues?.isSymbolicLink ?? false

                if childHidden && !childLink { continue }
                guard isDirectory(child) else { continue }
                urls.append(child)
            }
        }

        return urls
    }

    /// True when the path is a folder, also when it is a symlink to a folder.
    private func isDirectory(_ url: URL) -> Bool {
        let resolved = url.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: resolved.path, isDirectory: &isDirectory) else { return false }
        return isDirectory.boolValue
    }

    private func makeItem(from url: URL) -> AppItem? {
        guard let bundle = Bundle(url: url), let info = bundle.infoDictionary else { return nil }

        // A Safari web app (File > Add to Dock) is a real app in
        // ~/Applications. Current macOS says AAPL for it; the identifier
        // starts with com.apple.Safari.WebApp. in every version. Other bundle
        // types (plug-ins, frameworks) are not apps.
        let isSafariWebApp = bundle.bundleIdentifier?.hasPrefix("com.apple.Safari.WebApp.") == true

        if let packageType = (info["CFBundlePackageType"] as? String)?.uppercased(),
           !isSafariWebApp,
           packageType != "APPL",
           packageType != "AAPL" {
            return nil
        }
        if (info["LSBackgroundOnly"] as? Bool) == true { return nil }
        if (info["LSUIElement"] as? Bool) == true { return nil }

        let displayName = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }

        let lowercasedName = name.lowercased()
        if Self.blockedNameFragments.contains(where: { lowercasedName.contains($0) }) { return nil }
        if url.path.contains(".app/") { return nil }

        let icon = (NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage)
            ?? NSImage(named: NSImage.applicationIconName)
            ?? NSImage(size: NSSize(width: 256, height: 256))
        icon.size = NSSize(width: 256, height: 256)

        return AppItem(
            url: url,
            name: name,
            bundleIdentifier: bundle.bundleIdentifier,
            icon: icon
        )
    }
}
