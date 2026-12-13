//
//  LaunchpadWindow.swift
//
//  Borderless full-screen overlay window and its controller.
//

import AppKit

final class LaunchpadWindow: NSWindow {

    /// The overlay must take keyboard input right away, without a first click.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class LaunchpadWindowController: NSWindowController {

    private let launchpadView: LaunchpadView
    private let launchItem: (AppItem) -> Void

    var isPresented: Bool {
        guard let window else { return false }
        return window.isVisible && window.alphaValue > 0
    }

    init(items: [AppItem], onLaunch: @escaping (AppItem) -> Void) {
        self.launchItem = onLaunch

        let frame = Self.screenUnderMouse()?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window = LaunchpadWindow(
            contentRect: frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.title = "PadGrid"
        window.isMovable = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.acceptsMouseMovedEvents = true
        window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.setFrame(frame, display: false)

        launchpadView = LaunchpadView(frame: frame)
        window.contentView = launchpadView

        super.init(window: window)

        launchpadView.onActivate = { [weak self] item in
            self?.launchItem(item)
        }
        launchpadView.onDismiss = { [weak self] in
            self?.dismiss()
        }
        launchpadView.configure(items: items)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("LaunchpadWindowController does not support NSCoder.")
    }

    /// Shows a new app list, for example after an app arrived or left.
    func updateItems(_ items: [AppItem]) {
        launchpadView.configure(items: items)
    }

    /// Hides the overlay. The window turns transparent and leaves the screen
    /// before the app hides. macOS puts the window back when the app is shown
    /// again, so the window stays invisible until `present()` has it in place
    /// on the cursor screen.
    func dismiss() {
        window?.alphaValue = 0
        window?.orderOut(nil)
        NSApp.hide(nil)
    }

    // MARK: - Presenting

    /// Shows the overlay on the screen that holds the mouse cursor, with an
    /// empty search field and a fresh selection.
    func present() {
        guard let window else { return }

        if let screen = Self.screenUnderMouse() {
            window.setFrame(screen.frame, display: true)
        }

        launchpadView.reselectFirstItem()
        window.alphaValue = 1

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        focusSearchField()
    }

    private func focusSearchField() {
        window?.makeFirstResponder(launchpadView.searchField)

        // The window may still be settling when it opens, so focus once more on
        // the next run loop pass. Typing then always lands in the field.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self.launchpadView.searchField)
        }
    }

    private static func screenUnderMouse() -> NSScreen? {
        NSScreen.screens.first {
            NSMouseInRect(NSEvent.mouseLocation, $0.frame, false)
        } ?? NSScreen.main ?? NSScreen.screens.first
    }
}
