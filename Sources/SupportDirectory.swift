//
//  SupportDirectory.swift
//  PadGrid
//
//  Where PadGrid keeps its saved settings: ~/Library/Application Support/PadGrid.
//  Older builds used a folder named Launchpad; that folder is moved across once,
//  so no saved categories, order or preferences are lost.
//

import Foundation

enum SupportDirectory {

    static let folderName = "PadGrid"
    private static let oldFolderName = "Launchpad"

    /// The settings folder. It exists after this call when the old folder could
    /// be moved.
    static func url() -> URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)

        let folder = base.appendingPathComponent(folderName, isDirectory: true)
        moveOldFolderIfNeeded(to: folder, base: base)
        return folder
    }

    static func fileURL(_ name: String) -> URL {
        url().appendingPathComponent(name, isDirectory: false)
    }

    /// Moves .../Launchpad to .../PadGrid, once. A PadGrid folder that already
    /// exists is left alone.
    private static func moveOldFolderIfNeeded(to folder: URL, base: URL) {
        let fileManager = FileManager.default
        let old = base.appendingPathComponent(oldFolderName, isDirectory: true)

        guard !fileManager.fileExists(atPath: folder.path),
              fileManager.fileExists(atPath: old.path)
        else { return }

        do {
            try fileManager.moveItem(at: old, to: folder)
        } catch {
            NSLog("PadGrid: could not move the old settings folder: \(error.localizedDescription)")
        }
    }
}
