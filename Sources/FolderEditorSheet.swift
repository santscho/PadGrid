//
//  FolderEditorSheet.swift
//  Launchpad
//
//  Picks the icon and colour of a category folder. The icon list comes from
//  the bundled open-source icon set.
//

import AppKit

final class FolderEditorController: NSObject {

    private let category: AppCategory
    private let preferences: PreferencesStore
    private let iconLibrary: IconLibrary
    private let onSave: (String?, Int) -> Void

    private weak var parentWindow: NSWindow?
    private var sheetWindow: NSWindow?
    private var selectedIcon: String?
    /// Place in the eight theme colours, 0...7.
    private var selectedSlot: Int
    private let iconPicker = IconPickerView()
    private let colorRow = ColorSwatchRow()

    init(
        category: AppCategory,
        preferences: PreferencesStore,
        iconLibrary: IconLibrary,
        defaultSlot: Int = 0,
        onSave: @escaping (String?, Int) -> Void
    ) {
        self.category = category
        self.preferences = preferences
        self.iconLibrary = iconLibrary
        self.selectedIcon = category.iconName
        self.selectedSlot = category.colorSlot ?? defaultSlot
        self.onSave = onSave
    }

    func present(on parent: NSWindow) {
        guard sheetWindow == nil else {
            sheetWindow?.makeKey()
            return
        }

        let content = buildContent()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 500),
            styleMask: [],
            backing: .buffered,
            defer: false
        )
        window.contentView = content
        window.title = "Folder Icon and Colour"

        parentWindow = parent
        sheetWindow = window

        parent.beginSheet(window) { [weak self] _ in
            self?.sheetWindow = nil
        }
        window.makeKey()
    }

    private func close() {
        guard let sheetWindow, let parentWindow else { return }
        parentWindow.endSheet(sheetWindow)
    }

    // MARK: - Content

    private func buildContent() -> NSView {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 500))

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16)
        ])

        let title = NSTextField(labelWithString: "Folder icon and colour — \(category.name)")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        stack.addArrangedSubview(title)

        let hint = NSTextField(labelWithString: "Icons come from the bundled Lucide set (ISC licence).")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        stack.addArrangedSubview(hint)

        // Icon grid
        iconPicker.imageProvider = { [weak self] name in self?.iconLibrary.image(named: name) }
        iconPicker.onSelect = { [weak self] name in
            self?.selectedIcon = name
        }
        iconLibrary.loadIfNeeded()
        iconPicker.icons = iconLibrary.icons
        iconPicker.iconColor = preferences.iconTint.color(onFolder: PreferencesStore.nsColor(hex: preferences.presetColors[selectedSlot]))
        iconPicker.selectedName = selectedIcon

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .bezelBorder
        scrollView.documentView = iconPicker
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.widthAnchor.constraint(equalToConstant: 596).isActive = true
        scrollView.heightAnchor.constraint(equalToConstant: 280).isActive = true
        stack.addArrangedSubview(scrollView)

        let noneButton = NSButton(title: "Use app icons instead", target: self, action: #selector(clearIcon))
        stack.addArrangedSubview(noneButton)

        // Colours
        let colourLabel = NSTextField(labelWithString: "Folder colour")
        colourLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        stack.addArrangedSubview(colourLabel)

        let colourHint = NSTextField(
            labelWithString: "Pick one of the eight theme colours. A theme change moves the folder to the same place in the new theme."
        )
        colourHint.font = .systemFont(ofSize: 11)
        colourHint.textColor = .secondaryLabelColor
        stack.addArrangedSubview(colourHint)

        colorRow.colors = preferences.presetColors
        colorRow.selectedIndex = selectedSlot
        colorRow.onSelect = { [weak self] index in
            self?.selectedSlot = index
        }
        colorRow.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(colorRow)

        // Buttons
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelPressed))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: "Save", target: self, action: #selector(savePressed))
        save.keyEquivalent = "\r"

        let buttonRow = NSStackView(views: [NSView(), cancel, save])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8
        buttonRow.distribution = .fill
        stack.addArrangedSubview(buttonRow)

        return container
    }

    // MARK: - Actions

    @objc private func clearIcon() {
        selectedIcon = nil
        iconPicker.selectedName = nil
    }

    @objc private func cancelPressed() {
        close()
    }

    @objc private func savePressed() {
        onSave(selectedIcon, selectedSlot)
        close()
    }
}

// MARK: - Icon grid

final class IconPickerView: NSView {

    var icons: [LibraryIcon] = [] {
        didSet {
            recalculateSize()
            needsDisplay = true
        }
    }

    var selectedName: String? {
        didSet { needsDisplay = true }
    }

    /// Colour of the icons in the list. The tiles flip with it, so the icons
    /// stay visible.
    var iconColor: NSColor = .white {
        didSet {
            tintedImages.removeAll()
            needsDisplay = true
        }
    }

    var onSelect: ((String) -> Void)?
    var imageProvider: ((String) -> NSImage?)?

    private var tintedImages: [String: NSImage] = [:]

    private let cellSize: CGFloat = 46
    private let padding: CGFloat = 8

    override var isFlipped: Bool { true }

    private var columnCount: Int {
        max(1, Int((bounds.width - padding * 2) / cellSize))
    }

    private func frame(for index: Int) -> NSRect {
        let column = index % columnCount
        let row = index / columnCount
        return NSRect(
            x: padding + CGFloat(column) * cellSize,
            y: padding + CGFloat(row) * cellSize,
            width: cellSize,
            height: cellSize
        )
    }

    override func layout() {
        super.layout()
        recalculateSize()
    }

    func recalculateSize() {
        let columns = columnCount
        let rows = max(1, Int(ceil(Double(icons.count) / Double(columns))))
        let height = padding * 2 + CGFloat(rows) * cellSize
        let width = max(superview?.bounds.width ?? 560, 1)

        if abs(frame.height - height) > 0.5 || abs(frame.width - width) > 0.5 {
            setFrameSize(NSSize(width: width, height: height))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, icon) in icons.enumerated() {
            let cell = frame(for: index)
            guard cell.intersects(dirtyRect) else { continue }

            // Dark icons sit on a light tile, white icons on a dark tile.
            let tile = cell.insetBy(dx: 4, dy: 4)
            let iconIsDark = (iconColor.usingColorSpace(.sRGB)?.brightnessComponent ?? 1) < 0.5
            let tileColor = iconIsDark
                ? NSColor.white.withAlphaComponent(0.92)
                : NSColor.black.withAlphaComponent(0.72)
            tileColor.setFill()
            NSBezierPath(roundedRect: tile, xRadius: 7, yRadius: 7).fill()

            if icon.name == selectedName {
                NSColor.controlAccentColor.setStroke()
                let outline = NSBezierPath(roundedRect: tile, xRadius: 7, yRadius: 7)
                outline.lineWidth = 2
                outline.stroke()
            }

            guard let image = tintedImage(named: icon.name) else { continue }
            let size: CGFloat = 24
            let rect = NSRect(
                x: cell.midX - size / 2,
                y: cell.midY - size / 2,
                width: size,
                height: size
            )
            image.draw(
                in: rect,
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0,
                respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.high]
            )
        }
    }

    /// The icon in the current colour, made once per colour change.
    private func tintedImage(named name: String) -> NSImage? {
        if let cached = tintedImages[name] { return cached }
        guard let base = imageProvider?(name) else { return nil }
        let drawn = IconLibrary.tinted(base, color: iconColor)
        tintedImages[name] = drawn
        return drawn
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = icons.indices.first(where: { frame(for: $0).contains(point) }) else { return }
        selectedName = icons[index].name
        onSelect?(icons[index].name)
    }
}

// MARK: - Colour swatches

final class ColorSwatchRow: NSView {

    var colors: [String] = [] {
        didSet { needsDisplay = true }
    }

    var selectedIndex: Int? {
        didSet { needsDisplay = true }
    }

    var onSelect: ((Int) -> Void)?

    private let swatchSize: CGFloat = 26
    private let spacing: CGFloat = 8

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(
            width: CGFloat(max(colors.count, 1)) * swatchSize + CGFloat(max(colors.count - 1, 0)) * spacing,
            height: swatchSize
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, hex) in colors.enumerated() {
            let rect = NSRect(
                x: CGFloat(index) * (swatchSize + spacing),
                y: (bounds.height - swatchSize) / 2,
                width: swatchSize,
                height: swatchSize
            )

            PreferencesStore.nsColor(hex: hex).setFill()
            NSBezierPath(ovalIn: rect).fill()

            if index == selectedIndex {
                NSColor.labelColor.setStroke()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: -3, dy: -3))
                ring.lineWidth = 2
                ring.stroke()
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        for index in colors.indices {
            let rect = NSRect(
                x: CGFloat(index) * (swatchSize + spacing),
                y: (bounds.height - swatchSize) / 2,
                width: swatchSize,
                height: swatchSize
            )
            if rect.insetBy(dx: -3, dy: -3).contains(point) {
                selectedIndex = index
                onSelect?(index)
                return
            }
        }
    }
}
