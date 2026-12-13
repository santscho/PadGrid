//
//  AppDelegate.swift
//  Launchpad
//
//  Owns the overlay window and the app list. Shows the overlay at launch and
//  again on every Dock icon click.
//

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var windowController: LaunchpadWindowController?
    private var apps: [AppItem] = []
    private var appFolderWatcher: AppDirectoryWatcher?

    // MARK: - Lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        buildMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        apps = AppScanner().scan()

        let controller = LaunchpadWindowController(items: apps) { [weak self] item in
            self?.launch(item)
        }
        windowController = controller

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleApplicationResignActive(_:)),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )

        presentOverlay()

        appFolderWatcher = AppDirectoryWatcher(paths: AppScanner.searchFolders) { [weak self] in
            self?.appFoldersChanged()
        }
        appFolderWatcher?.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        appFolderWatcher?.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Covers every way back into the app (Dock click, Cmd+Tab): if the overlay
    /// is not on screen, put it on the cursor screen.
    func applicationDidBecomeActive(_ notification: Notification) {
        guard let controller = windowController, !controller.isPresented else { return }
        presentOverlay()
    }

    /// Clicking the pinned Dock icon brings the overlay back, moves it to the
    /// screen under the mouse and clears the previous search.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        presentOverlay()
        return false
    }

    // MARK: - Overlay

    private func presentOverlay() {
        reloadApps()
        windowController?.present()
    }

    /// An app arrived or left in a watched folder. The grid shows the change
    /// while it is open. A hidden grid reads the folders again when it opens.
    private func appFoldersChanged() {
        guard let controller = windowController, controller.isPresented else { return }
        reloadApps()
    }

    /// Reads the app folders again, so apps that arrived or left show up the
    /// next time the overlay opens. A scan without changes keeps the old list.
    private func reloadApps() {
        let scanned = AppScanner().scan()

        func signature(_ items: [AppItem]) -> [String] {
            items.map { "\($0.url.path)|\($0.name)" }
        }

        let hasChanged = signature(scanned) != signature(apps)
        apps = scanned
        if hasChanged {
            windowController?.updateItems(scanned)
        }
    }


    @objc private func handleApplicationResignActive(_ notification: Notification) {
        guard let controller = windowController, controller.isPresented else { return }
        controller.dismiss()
    }

    // MARK: - Launch

    private func launch(_ item: AppItem) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true

        NSWorkspace.shared.openApplication(at: item.url, configuration: configuration) { _, error in
            if let error {
                NSLog("PadGrid: could not open \(item.url.path): \(error.localizedDescription)")
            }
        }

        windowController?.dismiss()
    }

    // MARK: - Menu

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()

        appMenu.addItem(withTitle: "Hide PadGrid", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit PadGrid", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
