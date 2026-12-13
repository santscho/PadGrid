//
//  CategoryStore.swift
//  Launchpad
//
//  User-made categories and their apps. Stored as JSON in Application
//  Support. No network access.
//

import Foundation

struct AppCategory: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var appKeys: [String]
    /// Icon name from the bundled library. nil draws the folder with app icons.
    var iconName: String?
    /// A fixed folder colour as #RRGGBB. Old saved folders have this.
    var colorHex: String?
    /// Place in the eight theme colours, 0...7. The colours follow the theme,
    /// so the folder keeps its place when the theme changes.
    var colorSlot: Int?
}

final class CategoryStore {

    private(set) var categories: [AppCategory] = []
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        load()
    }

    static func defaultFileURL() -> URL {
        SupportDirectory.fileURL("categories.json")
    }

    // MARK: - Reading

    func category(with id: UUID?) -> AppCategory? {
        guard let id else { return nil }
        return categories.first { $0.id == id }
    }

    func categoryID(forAppKey key: String) -> UUID? {
        categories.first { $0.appKeys.contains(key) }?.id
    }

    // MARK: - Editing

    @discardableResult
    func create(name: String, appKeys: [String] = []) -> AppCategory {
        let category = AppCategory(
            id: UUID(),
            name: Self.cleanName(name),
            appKeys: appKeys
        )

        for key in appKeys {
            removeFromOtherCategories(key, keeping: category.id)
        }

        categories.append(category)
        save()
        return category
    }

    func rename(_ id: UUID, to name: String) {
        guard let index = categories.firstIndex(where: { $0.id == id }) else { return }
        let cleaned = Self.cleanName(name)
        guard categories[index].name != cleaned else { return }
        categories[index].name = cleaned
        save()
    }

    func delete(_ id: UUID) {
        let before = categories.count
        categories.removeAll { $0.id == id }
        if categories.count != before { save() }
    }

    /// An app belongs to one category at most.
    func assign(appKey: String, to id: UUID) {
        guard let index = categories.firstIndex(where: { $0.id == id }) else { return }

        removeFromOtherCategories(appKey, keeping: id)
        guard !categories[index].appKeys.contains(appKey) else { return }

        categories[index].appKeys.append(appKey)
        save()
    }

    func setIcon(_ name: String?, for id: UUID) {
        guard let index = categories.firstIndex(where: { $0.id == id }) else { return }
        guard categories[index].iconName != name else { return }
        categories[index].iconName = name
        save()
    }

    /// Sets the place in the theme colours. The folder then follows the theme.
    func setColorSlot(_ slot: Int?, for id: UUID) {
        guard let index = categories.firstIndex(where: { $0.id == id }) else { return }

        let changed = categories[index].colorSlot != slot
            || (slot != nil && categories[index].colorHex != nil)
        guard changed else { return }

        categories[index].colorSlot = slot
        if slot != nil { categories[index].colorHex = nil }
        save()
    }

    func remove(appKey: String) {
        var changed = false

        for index in categories.indices {
            if let position = categories[index].appKeys.firstIndex(of: appKey) {
                categories[index].appKeys.remove(at: position)
                changed = true
            }
        }

        if changed { save() }
    }

    private func removeFromOtherCategories(_ key: String, keeping id: UUID) {
        for index in categories.indices where categories[index].id != id {
            categories[index].appKeys.removeAll { $0 == key }
        }
    }

    private static func cleanName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    // MARK: - Persistence

    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([AppCategory].self, from: data)
        else {
            categories = []
            return
        }
        categories = decoded
    }

    func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(categories).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("PadGrid: could not save categories: \(error.localizedDescription)")
        }
    }
}
