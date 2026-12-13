//
//  PreferencesSheet.swift
//  Launchpad
//
//  The preferences sheet: category view mode and the eight folder colours.
//

import AppKit

final class PreferencesSheetController: NSObject {

    private let preferences: PreferencesStore
    private let apps: [AppItem]

    private weak var parentWindow: NSWindow?
    private var sheetWindow: NSWindow?
    private let colorRow = ThemeColorWellRow()
    /// Place in the eight theme colours that the colour picker changes.
    private var editingSlot = 0
    /// Window level of the colour picker before PadGrid raised it.
    private var panelOriginalLevel: NSWindow.Level?
    private var themePopup = NSPopUpButton()
    private var iconTintPopup = NSPopUpButton()
    private var presetPopup = NSPopUpButton()
    private var modeButtons: [NSButton] = []

    private let screenModeControl = NSSegmentedControl(
        labels: ["Automatic", "Light", "Dark"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )

    private let appFilter = NSSegmentedControl(
        labels: ["All apps", "Hidden only"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let appListScroll = NSScrollView()
    private let appListStack = FlippedStackView()
    private var displayedApps: [AppItem] = []

    private static let sheetSize = NSSize(width: 560, height: 700)

    init(preferences: PreferencesStore, apps: [AppItem]) {
        self.preferences = preferences
        self.apps = apps
    }

    func present(on parent: NSWindow) {
        guard sheetWindow == nil else {
            reloadFromPreferences()
            sheetWindow?.makeKey()
            return
        }

        let content = buildContent()
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.sheetSize),
            styleMask: [],
            backing: .buffered,
            defer: false
        )
        window.contentView = content
        window.title = "Preferences"
        window.appearance = preferences.screenMode.appearance

        parentWindow = parent
        sheetWindow = window

        parent.beginSheet(window) { [weak self] _ in
            self?.stopPicking()
            self?.sheetWindow = nil
        }
        window.makeKey()
    }

    private func close() {
        guard let sheetWindow, let parentWindow else { return }
        stopPicking()
        parentWindow.endSheet(sheetWindow)
    }

    // MARK: - Content

    private func buildContent() -> NSView {
        let container = NSView(frame: NSRect(origin: .zero, size: Self.sheetSize))
        container.wantsLayer = true

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -18)
        ])

        stack.addArrangedSubview(titleLabel("Preferences", size: 16, weight: .semibold))

        stack.addArrangedSubview(titleLabel("Screen mode", size: 12, weight: .semibold, secondary: true))

        screenModeControl.target = self
        screenModeControl.action = #selector(screenModeChanged(_:))
        let screenRow = NSStackView(views: [screenModeControl])
        screenRow.orientation = .horizontal
        screenRow.spacing = 8
        stack.addArrangedSubview(screenRow)

        stack.addArrangedSubview(
            titleLabel("Automatic follows the macOS setting for dark and light.", size: 11, weight: .regular, secondary: true, wraps: true)
        )

        stack.addArrangedSubview(spacer(6))
        stack.addArrangedSubview(titleLabel("Category view", size: 12, weight: .semibold, secondary: true))

        let barRadio = NSButton(radioButtonWithTitle: "Buttons below the search bar", target: self, action: #selector(modeChanged(_:)))
        barRadio.tag = 0
        let foldersRadio = NSButton(radioButtonWithTitle: "Folders in the app grid", target: self, action: #selector(modeChanged(_:)))
        foldersRadio.tag = 1
        modeButtons = [barRadio, foldersRadio]

        let modeRow = NSStackView(views: [barRadio, foldersRadio])
        modeRow.orientation = .vertical
        modeRow.alignment = .leading
        modeRow.spacing = 4
        stack.addArrangedSubview(modeRow)

        stack.addArrangedSubview(spacer(6))
        stack.addArrangedSubview(titleLabel("Folder colours", size: 12, weight: .semibold, secondary: true))
        stack.addArrangedSubview(
            titleLabel("Click a circle to set that colour. The macOS colour picker opens. These eight colours are the folder presets.", size: 11, weight: .regular, secondary: true, wraps: true)
        )

        colorRow.translatesAutoresizingMaskIntoConstraints = false
        colorRow.onSelect = { [weak self] index in
            self?.selectSlot(index)
        }
        stack.addArrangedSubview(colorRow)

        iconTintPopup.addItems(withTitles: FolderIconTint.allCases.map(\.title))
        iconTintPopup.target = self
        iconTintPopup.action = #selector(iconTintChanged(_:))
        let iconRow = NSStackView(views: [titleLabel("Folder icon colour", size: 12, weight: .regular), iconTintPopup])
        iconRow.orientation = .horizontal
        iconRow.spacing = 8
        stack.addArrangedSubview(iconRow)
        stack.addArrangedSubview(
            titleLabel("Automatic picks black on light folders and white on dark folders.", size: 11, weight: .regular, secondary: true, wraps: true)
        )

        themePopup.addItems(withTitles: PreferencesStore.builtInThemes.map(\.name))
        themePopup.target = self
        themePopup.action = #selector(themeChanged(_:))
        let applyTheme = NSButton(title: "Apply theme", target: self, action: #selector(applyTheme(_:)))
        let themeRow = NSStackView(views: [titleLabel("Theme", size: 12, weight: .regular), themePopup, applyTheme])
        themeRow.orientation = .horizontal
        themeRow.spacing = 8
        stack.addArrangedSubview(themeRow)

        presetPopup.target = self
        presetPopup.action = #selector(presetChanged(_:))
        presetPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        let applyPreset = NSButton(title: "Apply", target: self, action: #selector(applySavedTheme(_:)))
        let deletePreset = NSButton(title: "Delete", target: self, action: #selector(deleteSavedTheme(_:)))
        let presetRow = NSStackView(views: [titleLabel("My presets", size: 12, weight: .regular), presetPopup, applyPreset, deletePreset])
        presetRow.orientation = .horizontal
        presetRow.spacing = 8
        stack.addArrangedSubview(presetRow)

        stack.addArrangedSubview(
            NSButton(title: "Save current colours as a preset…", target: self, action: #selector(savePreset(_:)))
        )

        stack.addArrangedSubview(spacer(8))
        stack.addArrangedSubview(titleLabel("Apps", size: 12, weight: .semibold, secondary: true))
        stack.addArrangedSubview(
            titleLabel("Turn an app off to hide it. Hidden apps do not show in the grid, in folders or in search results.", size: 11, weight: .regular, secondary: true, wraps: true)
        )

        appFilter.selectedSegment = 0
        appFilter.target = self
        appFilter.action = #selector(filterChanged)
        stack.addArrangedSubview(appFilter)

        buildAppList()
        stack.addArrangedSubview(appListScroll)

        stack.addArrangedSubview(spacer(4))

        let done = NSButton(title: "Done", target: self, action: #selector(donePressed))
        done.keyEquivalent = "\r"
        let doneRow = NSStackView(views: [NSView(), done])
        doneRow.orientation = .horizontal
        doneRow.spacing = 8
        doneRow.distribution = .fill
        stack.addArrangedSubview(doneRow)

        reloadFromPreferences()
        return container
    }

    private func titleLabel(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight,
        secondary: Bool = false,
        wraps: Bool = false
    ) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = secondary ? .secondaryLabelColor : .labelColor
        label.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        label.maximumNumberOfLines = wraps ? 0 : 1
        let width: CGFloat = 410
        label.preferredMaxLayoutWidth = width
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        return label
    }

    // MARK: - App list

    private func buildAppList() {
        appListScroll.translatesAutoresizingMaskIntoConstraints = false
        appListScroll.hasVerticalScroller = true
        appListScroll.drawsBackground = false
        appListScroll.borderType = .bezelBorder
        appListScroll.heightAnchor.constraint(equalToConstant: 150).isActive = true

        appListStack.orientation = .vertical
        appListStack.alignment = .width
        appListStack.spacing = 2
        appListStack.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        appListStack.translatesAutoresizingMaskIntoConstraints = false

        appListScroll.documentView = appListStack

        NSLayoutConstraint.activate([
            appListStack.leadingAnchor.constraint(equalTo: appListScroll.contentView.leadingAnchor),
            appListStack.trailingAnchor.constraint(equalTo: appListScroll.contentView.trailingAnchor),
            appListStack.topAnchor.constraint(equalTo: appListScroll.contentView.topAnchor)
        ])
    }

    private func rebuildAppList() {
        for view in appListStack.arrangedSubviews {
            appListStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let onlyHidden = appFilter.selectedSegment == 1
        displayedApps = apps.filter { onlyHidden ? preferences.isHidden($0.storageKey) : true }

        guard !displayedApps.isEmpty else {
            appListStack.addArrangedSubview(
                titleLabel(
                    onlyHidden ? "No hidden apps." : "No apps found.",
                    size: 12,
                    weight: .regular,
                    secondary: true
                )
            )
            return
        }

        for (index, item) in displayedApps.enumerated() {
            let label = NSTextField(labelWithString: item.name)
            label.font = .systemFont(ofSize: 12)
            label.lineBreakMode = .byTruncatingTail

            let toggle = NSSwitch()
            toggle.controlSize = .small
            toggle.tag = index
            toggle.state = preferences.isHidden(item.storageKey) ? .off : .on
            toggle.target = self
            toggle.action = #selector(toggleAppHidden(_:))
            toggle.setAccessibilityLabel("Show \(item.name)")

            let row = NSStackView(views: [label, NSView(), toggle])
            row.orientation = .horizontal
            row.spacing = 8
            row.alignment = .centerY
            appListStack.addArrangedSubview(row)
        }
    }

    @objc private func filterChanged() {
        rebuildAppList()
    }

    @objc private func toggleAppHidden(_ sender: NSSwitch) {
        guard displayedApps.indices.contains(sender.tag) else { return }
        let item = displayedApps[sender.tag]
        preferences.setHidden(sender.state == .off, for: item.storageKey)

        // In the hidden list an app that comes back to the grid leaves the list.
        if appFilter.selectedSegment == 1 {
            rebuildAppList()
        }
    }

    private func spacer(_ height: CGFloat) -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }

    // MARK: - State

    private func reloadFromPreferences() {
        colorRow.colors = preferences.presetColors

        switch preferences.screenMode {
        case .auto: screenModeControl.selectedSegment = 0
        case .light: screenModeControl.selectedSegment = 1
        case .dark: screenModeControl.selectedSegment = 2
        }

        switch preferences.iconTint {
        case .auto: iconTintPopup.selectItem(at: 0)
        case .white: iconTintPopup.selectItem(at: 1)
        case .black: iconTintPopup.selectItem(at: 2)
        }

        for button in modeButtons {
            button.state = (button.tag == 0 && preferences.viewMode == .bar)
                || (button.tag == 1 && preferences.viewMode == .folders) ? .on : .off
        }

        presetPopup.removeAllItems()
        if preferences.savedThemes.isEmpty {
            presetPopup.addItem(withTitle: "No saved presets")
            presetPopup.isEnabled = false
        } else {
            presetPopup.isEnabled = true
            presetPopup.addItems(withTitles: preferences.savedThemes.map(\.name))
        }

        rebuildAppList()
    }

    /// Picks a built-in theme. The eight fields show its colours at once.
    @objc private func themeChanged(_ sender: Any?) {
        let index = themePopup.indexOfSelectedItem
        guard PreferencesStore.builtInThemes.indices.contains(index) else { return }
        preferences.applyTheme(PreferencesStore.builtInThemes[index])
        reloadFromPreferences()
    }

    /// Picks one of the user's saved presets.
    @objc private func presetChanged(_ sender: Any?) {
        let index = presetPopup.indexOfSelectedItem
        guard preferences.savedThemes.indices.contains(index) else { return }
        preferences.applyTheme(preferences.savedThemes[index])
        reloadFromPreferences()
    }

    @objc private func screenModeChanged(_ sender: NSSegmentedControl) {
        let mode: ScreenMode
        switch sender.selectedSegment {
        case 1: mode = .light
        case 2: mode = .dark
        default: mode = .auto
        }
        preferences.setScreenMode(mode)

        // The sheet uses the same screen mode as the overlay at once.
        sheetWindow?.appearance = mode.appearance
        reloadFromPreferences()
    }

    @objc private func iconTintChanged(_ sender: NSPopUpButton) {
        let modes = FolderIconTint.allCases
        guard modes.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.setIconTint(modes[sender.indexOfSelectedItem])
        reloadFromPreferences()
    }

    @objc private func modeChanged(_ sender: NSButton) {
        preferences.setViewMode(sender.tag == 1 ? .folders : .bar)
        reloadFromPreferences()
    }

    // MARK: - Colour picker

    /// Opens the macOS colour picker for one of the eight places.
    func selectSlot(_ index: Int) {
        guard preferences.presetColors.indices.contains(index) else { return }

        editingSlot = index
        colorRow.selectedIndex = index

        let panel = NSColorPanel.shared
        panelOriginalLevel = panelOriginalLevel ?? panel.level
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.setTarget(self)
        panel.setAction(#selector(panelColorChanged(_:)))
        panel.color = PreferencesStore.nsColor(hex: preferences.presetColors[index])

        // The overlay sits above the normal window levels. The colour picker
        // must go one step higher, or it hides behind the full-screen grid.
        if let parentWindow {
            panel.level = NSWindow.Level(rawValue: parentWindow.level.rawValue + 1)
        }
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    @objc private func panelColorChanged(_ sender: NSColorPanel) {
        guard preferences.presetColors.indices.contains(editingSlot) else { return }
        preferences.setColor(PreferencesStore.hex(from: sender.color), at: editingSlot)
        colorRow.colors = preferences.presetColors
    }

    /// Puts the colour picker away and gives it back its normal level.
    private func stopPicking() {
        guard panelOriginalLevel != nil else { return }

        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.orderOut(nil)
        if let original = panelOriginalLevel {
            panel.level = original
        }
        panelOriginalLevel = nil
        colorRow.selectedIndex = nil
    }

    @objc private func applyTheme(_ sender: Any?) {
        let index = themePopup.indexOfSelectedItem
        guard PreferencesStore.builtInThemes.indices.contains(index) else { return }
        preferences.applyTheme(PreferencesStore.builtInThemes[index])
        reloadFromPreferences()
    }

    @objc private func applySavedTheme(_ sender: Any?) {
        let index = presetPopup.indexOfSelectedItem
        guard preferences.savedThemes.indices.contains(index) else { return }
        preferences.applyTheme(preferences.savedThemes[index])
        reloadFromPreferences()
    }

    @objc private func deleteSavedTheme(_ sender: Any?) {
        let index = presetPopup.indexOfSelectedItem
        guard preferences.savedThemes.indices.contains(index) else { return }
        preferences.deleteTheme(named: preferences.savedThemes[index].name)
        reloadFromPreferences()
    }

    @objc private func savePreset(_ sender: Any?) {
        guard let sheetWindow else { return }

        let alert = NSAlert()
        alert.messageText = "Save Colours as Preset"
        alert.informativeText = "The eight colours become a preset you can apply later."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Preset name"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        alert.beginSheetModal(for: sheetWindow) { [weak self] response in
            guard let self else { return }
            guard response == .alertFirstButtonReturn else { return }

            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }

            self.preferences.saveTheme(named: name)
            self.reloadFromPreferences()
        }
    }

    @objc private func donePressed() {
        close()
    }
}

/// A stack that starts at the top of a scroll view, not at the bottom.
private final class FlippedStackView: NSStackView {
    override var isFlipped: Bool { true }
}

// MARK: - Colour fields

/// Eight round colour fields. A click asks for the macOS colour picker for
/// that place in the theme.
final class ThemeColorWellRow: NSView {

    var colors: [String] = [] {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    /// Place that the colour picker changes. It gets a ring.
    var selectedIndex: Int? {
        didSet { needsDisplay = true }
    }

    var onSelect: ((Int) -> Void)?

    private let swatchSize: CGFloat = 30
    private let spacing: CGFloat = 10

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        let count = max(colors.count, 1)
        return NSSize(
            width: CGFloat(count) * swatchSize + CGFloat(max(count - 1, 0)) * spacing,
            height: swatchSize
        )
    }

    private func swatchRect(at index: Int) -> NSRect {
        NSRect(
            x: CGFloat(index) * (swatchSize + spacing),
            y: 0,
            width: swatchSize,
            height: swatchSize
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, hex) in colors.enumerated() {
            let rect = swatchRect(at: index).insetBy(dx: 2, dy: 2)

            PreferencesStore.nsColor(hex: hex).setFill()
            NSBezierPath(ovalIn: rect).fill()

            NSColor.separatorColor.setStroke()
            let edge = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            edge.lineWidth = 1
            edge.stroke()

            if index == selectedIndex {
                NSColor.controlAccentColor.setStroke()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: -3, dy: -3))
                ring.lineWidth = 2
                ring.stroke()
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        for index in colors.indices {
            if swatchRect(at: index).insetBy(dx: -3, dy: -3).contains(point) {
                onSelect?(index)
                return
            }
        }
    }
}
