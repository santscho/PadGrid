//
//  AppDirectoryWatcher.swift
//  PadGrid
//
//  Watches the app folders and reports when something in them changes, so the
//  grid can show an app that arrived or drop one that left, while it is open.
//

import CoreServices
import Foundation

final class AppDirectoryWatcher {

    /// Folders to watch. Missing folders are skipped.
    private let paths: [String]

    /// Called on the main queue after a folder changed and settled.
    private let onChange: () -> Void

    private var stream: FSEventStreamRef?

    /// Seconds to wait until the folder stops changing. Finder writes a new app
    /// in many small steps, and one refresh is enough for all of them.
    private static let latency: CFTimeInterval = 0.4

    init(paths: [URL], onChange: @escaping () -> Void) {
        self.paths = paths
            .map(\.path)
            .filter { FileManager.default.fileExists(atPath: $0) }
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    // MARK: - Watching

    func start() {
        guard stream == nil, !paths.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<AppDirectoryWatcher>.fromOpaque(info).takeUnretainedValue()
            watcher.onChange()
        }

        stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            Self.latency,
            UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        )

        guard let stream else {
            NSLog("PadGrid: could not watch the app folders")
            return
        }

        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}
