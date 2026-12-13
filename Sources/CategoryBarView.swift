//
//  CategoryBarView.swift
//  Launchpad
//
//  A row of category chips: "All", one chip per category, and a "+" chip.
//  App icons can be dropped on a chip to move them into that category.
//

import AppKit

extension NSPasteboard.PasteboardType {
    /// One app icon dragged from the grid.
    static let launchpadAppKey = NSPasteboard.PasteboardType("com.padgrid.launchpad.app-key")
}

final class CategoryBarView: NSView {

    var onSelect: ((UUID?) -> Void)?
    var onAdd: (() -> Void)?
    var onRename: ((UUID) -> Void)?
    var onDelete: ((UUID) -> Void)?

    /// Called with the app key and the target category. A nil category is "All",
    /// which takes the app out of its category.
    var onDrop: ((String, UUID?) -> Void)?

    private struct Chip {
        let title: String
        let categoryID: UUID?
        let isAdd: Bool
        let rect: NSRect
    }

    private var chips: [Chip] = []
    private var categories: [AppCategory] = []
    private var selectedCategoryID: UUID?
    private var dropTargetIndex: Int?

    private let chipHeight: CGFloat = 26
    private let chipSpacing: CGFloat = 8
    private let chipPadding: CGFloat = 13
    private let addChipWidth: CGFloat = 30
    /// Spacing and padding in use for the current layout. They shrink when
    /// many categories must fit in one row.
    private var activeSpacing: CGFloat = 8
    private var activePadding: CGFloat = 13

    override var isFlipped: Bool { true }

    private var titleAttributes: [NSAttributedString.Key: Any] {
        [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: OverlayTone.ink(1)
        ]
    }

    // MARK: - Lifecycle

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.launchpadAppKey])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CategoryBarView does not support NSCoder.")
    }

    // MARK: - Content

    func configure(categories: [AppCategory], selectedCategoryID: UUID?) {
        self.categories = categories
        self.selectedCategoryID = selectedCategoryID
        buildChips()
    }

    override func layout() {
        super.layout()
        buildChips()
    }

    private func buildChips() {
        var entries: [(title: String, categoryID: UUID?, isAdd: Bool)] = [("All", nil, false)]
        entries += categories.map { ($0.name, $0.id, false) }
        entries.append(("", nil, true))

        // Try the roomy spacing first, then tighter ones, so the row fits.
        let candidates: [(padding: CGFloat, spacing: CGFloat)] = [
            (chipPadding, chipSpacing), (8, 5), (6, 4)
        ]

        var widths: [CGFloat] = []
        var spacing = chipSpacing
        var padding = chipPadding

        for candidate in candidates {
            let measured: [CGFloat] = entries.map { entry in
                entry.isAdd
                    ? addChipWidth
                    : ceil((entry.title as NSString).size(withAttributes: titleAttributes).width) + candidate.padding * 2
            }
            let total = measured.reduce(0, +) + CGFloat(max(0, measured.count - 1)) * candidate.spacing

            widths = measured
            spacing = candidate.spacing
            padding = candidate.padding

            if total <= bounds.width { break }
        }

        activeSpacing = spacing
        activePadding = padding

        let totalWidth = widths.reduce(0, +) + CGFloat(max(0, widths.count - 1)) * spacing
        var x = max(0, (bounds.width - totalWidth) / 2)
        let y = (bounds.height - chipHeight) / 2

        chips = entries.enumerated().map { index, entry in
            let rect = NSRect(x: x, y: y, width: widths[index], height: chipHeight)
            x += widths[index] + spacing
            return Chip(title: entry.title, categoryID: entry.categoryID, isAdd: entry.isAdd, rect: rect)
        }

        needsDisplay = true
    }

    private func chipIndex(at point: NSPoint) -> Int? {
        chips.firstIndex { $0.rect.insetBy(dx: -4, dy: -8).contains(point) }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !chips.isEmpty else { return }

        for chip in chips {
            if chip.isAdd {
                drawAddChip(chip.rect)
            } else {
                drawTextChip(chip)
            }
        }

        if let dropTargetIndex, chips.indices.contains(dropTargetIndex), !chips[dropTargetIndex].isAdd {
            let rect = chips[dropTargetIndex].rect.insetBy(dx: -2, dy: -2)
            let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
            OverlayTone.ink(0.95).setStroke()
            path.lineWidth = 2
            path.stroke()
        }
    }

    private func drawAddChip(_ rect: NSRect) {
        OverlayTone.ink(0.12).setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()

        OverlayTone.ink(0.75).setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.6
        path.lineCapStyle = .round
        let arm: CGFloat = 4.5
        path.move(to: NSPoint(x: rect.midX - arm, y: rect.midY))
        path.line(to: NSPoint(x: rect.midX + arm, y: rect.midY))
        path.move(to: NSPoint(x: rect.midX, y: rect.midY - arm))
        path.line(to: NSPoint(x: rect.midX, y: rect.midY + arm))
        path.stroke()
    }

    private func drawTextChip(_ chip: Chip) {
        let isSelected = chip.categoryID == selectedCategoryID
        let path = NSBezierPath(roundedRect: chip.rect, xRadius: chip.rect.height / 2, yRadius: chip.rect.height / 2)

        let fillAlpha: CGFloat = isSelected ? 0.26 : 0.10
        OverlayTone.ink(fillAlpha).setFill()
        path.fill()

        if isSelected || chip.categoryID != nil {
            OverlayTone.ink(isSelected ? 0.42 : 0.18).setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail

        var attributes = titleAttributes
        attributes[.foregroundColor] = OverlayTone.ink(isSelected ? 1.0 : 0.78)
        attributes[.paragraphStyle] = paragraph

        let textHeight = ceil((chip.title as NSString).size(withAttributes: attributes).height)
        let textRect = NSRect(
            x: chip.rect.minX + activePadding,
            y: chip.rect.midY - textHeight / 2,
            width: chip.rect.width - activePadding * 2,
            height: textHeight
        )
        (chip.title as NSString).draw(in: textRect, withAttributes: attributes)
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let chip = chips.first(where: { $0.rect.contains(point) }) else { return }

        if chip.isAdd {
            onAdd?()
        } else {
            onSelect?(chip.categoryID)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let chip = chips.first(where: { $0.rect.contains(point) }),
              let id = chip.categoryID
        else { return nil }

        let menu = NSMenu()

        let rename = NSMenuItem(
            title: "Rename Category…",
            action: #selector(renameClicked(_:)),
            keyEquivalent: ""
        )
        rename.target = self
        rename.representedObject = id
        menu.addItem(rename)

        let delete = NSMenuItem(
            title: "Delete Category",
            action: #selector(deleteClicked(_:)),
            keyEquivalent: ""
        )
        delete.target = self
        delete.representedObject = id
        menu.addItem(delete)

        return menu
    }

    @objc private func renameClicked(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        onRename?(id)
    }

    @objc private func deleteClicked(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        onDelete?(id)
    }

    // MARK: - Drag and drop

    /// Moves `appKey` into the category chip under `point`. Returns false when
    /// the point is not on a category or on the "+" chip.
    @discardableResult
    func performDrop(appKey: String, at point: NSPoint) -> Bool {
        defer { clearDropTarget() }

        guard let index = chipIndex(at: point), chips.indices.contains(index) else { return false }
        let chip = chips[index]
        guard !chip.isAdd else { return false }

        onDrop?(appKey, chip.categoryID)
        return true
    }

    private func updateDropTarget(_ sender: NSDraggingInfo) {
        let point = convert(sender.draggingLocation, from: nil)
        let index = chipIndex(at: point)
        let resolved = index.flatMap { chips[$0].isAdd ? nil : $0 }

        guard resolved != dropTargetIndex else { return }
        dropTargetIndex = resolved
        needsDisplay = true
    }

    private func clearDropTarget() {
        guard dropTargetIndex != nil else { return }
        dropTargetIndex = nil
        needsDisplay = true
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDropTarget(sender)
        return dropTargetIndex == nil ? [] : .move
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDropTarget(sender)
        return dropTargetIndex == nil ? [] : .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        clearDropTarget()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropTargetIndex != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let key = sender.draggingPasteboard.string(forType: .launchpadAppKey) else {
            clearDropTarget()
            return false
        }
        return performDrop(appKey: key, at: convert(sender.draggingLocation, from: nil))
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        clearDropTarget()
    }
}
