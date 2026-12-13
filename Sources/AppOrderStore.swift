//
//  AppOrderStore.swift
//  Launchpad
//
//  The user's own order for the grid. It keeps the ids of the items the user
//  moved, in the order they chose. Stored as JSON in Application Support.
//  No network access.
//

import Foundation

final class AppOrderStore {

    private struct Stored: Codable {
        var order: [String]
    }

    private let fileURL: URL

    /// Item ids in the user's order. An id is "app:<key>" or "folder:<uuid>",
    /// so apps and folders share one list.
    private(set) var order: [String] = []

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        load()
    }

    static func defaultFileURL() -> URL {
        SupportDirectory.fileURL("order.json")
    }

    // MARK: - Reading

    /// Puts items in the saved order. Items without a saved place get one
    /// first: folders join the front, apps the end.
    func sorted<T>(_ items: [T], id: (T) -> String) -> [T] {
        adoptMissing(items.map(id))
        guard !order.isEmpty else { return items }

        var rank: [String: Int] = [:]
        for (index, key) in order.enumerated() where rank[key] == nil {
            rank[key] = index
        }

        return items.enumerated()
            .sorted { lhs, rhs in
                let left = rank[id(lhs.element)] ?? Int.max
                let right = rank[id(rhs.element)] ?? Int.max
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    // MARK: - Editing

    private func adoptMissing(_ ids: [String]) {
        let known = Set(order)
        let missing = ids.filter { !known.contains($0) }
        guard !missing.isEmpty else { return }

        let folders = missing.filter { $0.hasPrefix("folder:") }
        let apps = missing.filter { !$0.hasPrefix("folder:") }

        order = folders + order + apps
        save()
    }

    /// Saves the order of a visible list. Items that are not in the list keep
    /// their place, so filtering the grid does not shuffle the rest.
    func setOrder(_ entries: [GridEntry]) {
        let visible = entries.map(\.id)
        guard !visible.isEmpty else { return }

        var result = order
        for key in visible where !result.contains(key) {
            result.append(key)
        }

        let visibleSet = Set(visible)
        let slots = result.indices.filter { visibleSet.contains(result[$0]) }
        guard slots.count == visible.count else { return }

        for (slot, key) in zip(slots, visible) {
            result[slot] = key
        }

        guard result != order else { return }
        order = result
        save()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return }
        order = stored.order
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(Stored(order: order)).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("PadGrid: could not save the grid order: \(error.localizedDescription)")
        }
    }
}
