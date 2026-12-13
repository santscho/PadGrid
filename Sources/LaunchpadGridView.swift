//
//  LaunchpadGridView.swift
//  Launchpad
//
//  The paged icon grid. It shows apps and, in folder mode, category folders.
//

import AppKit

/// One cell in the grid.
enum GridEntry: Identifiable {
    case app(AppItem)
    case folder(AppCategory)

    var id: String {
        switch self {
        case .app(let item): return "app:\(item.storageKey)"
        case .folder(let category): return "folder:\(category.id.uuidString)"
        }
    }

    var title: String {
        switch self {
        case .app(let item): return item.name
        case .folder(let category): return category.name
        }
    }
}

enum GridDirection {
    case up, down, left, right
}

/// Draws the icon grid page by page. One page holds as many cells as fit in
/// the window; arrow keys move across page borders.
final class LaunchpadGridView: NSView, NSDraggingSource {

    var onActivateEntry: ((GridEntry) -> Void)?
    var onDismiss: (() -> Void)?
    var onPageChange: (() -> Void)?
    var contextMenuProvider: ((GridEntry) -> NSMenu?)?
    var emptyContextMenuProvider: (() -> NSMenu?)?
    var folderIconsProvider: ((AppCategory) -> [NSImage])?
    /// Colour of the symbol on a folder. It gets the folder colour, so the
    /// automatic setting can pick black or white.
    var glyphColorProvider: ((NSColor) -> NSColor)?
    var folderColorProvider: ((AppCategory) -> NSColor)?
    var onDropAppOnFolder: ((String, UUID) -> Void)?
    /// The entries moved; the new order is in `entries`.
    var onReorder: (() -> Void)?
    var iconLibrary: IconLibrary = .shared

    var emptyMessage = "No results"

    private(set) var entries: [GridEntry] = []
    private(set) var pageCount = 0
    private(set) var currentPage = 0
    private(set) var columns = 1
    private(set) var rows = 1

    private var highlightedIndex = 0
    private var itemFrames: [NSRect] = []
    private var pageStartIndex = 0
    private var perPage = 1
    private var hoverTrackingArea: NSTrackingArea?
    private var lastPageTurn = Date.distantPast
    private var pressedIndex: Int?
    private var pressOrigin: NSPoint = .zero
    private var dragSessionStarted = false
    private var dropFolderIndex: Int?
    private var dropInsertionIndex: Int?

    /// Holding a dragged icon near the left or right edge turns the page.
    private var edgeTurnDirection = 0
    private var edgeTurnToken = 0
    private var lastDragPoint: NSPoint?
    private var lastDragIsEntry = false
    private var lastDragIsApp = false
    private let edgeZone: CGFloat = 80
    private let edgeTurnDelay: TimeInterval = 0.55

    private let cellWidth: CGFloat = 152
    private let cellHeight: CGFloat = 158
    private let iconSize: CGFloat = 76
    private let folderWidth: CGFloat = 92
    private let folderBodyHeight: CGFloat = 62

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.launchpadAppKey, .launchpadEntryKey])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("LaunchpadGridView does not support NSCoder.")
    }

    // MARK: - Layout

    override func layout() {
        super.layout()
        recalculatePagination()
    }

    private func recalculatePagination() {
        let newColumns = max(1, Int(bounds.width / cellWidth))
        let newRows = max(1, Int(bounds.height / cellHeight))
        let newPerPage = newColumns * newRows

        columns = newColumns
        rows = newRows
        perPage = newPerPage

        guard !entries.isEmpty else {
            pageCount = 0
            currentPage = 0
            highlightedIndex = -1
            itemFrames = []
            pageStartIndex = 0
            needsDisplay = true
            onPageChange?()
            return
        }

        pageCount = max(1, (entries.count + perPage - 1) / perPage)
        highlightedIndex = min(max(highlightedIndex, 0), entries.count - 1)
        currentPage = min(highlightedIndex / perPage, pageCount - 1)

        let start = currentPage * perPage
        let end = min(start + perPage, entries.count)
        pageStartIndex = start

        let contentWidth = CGFloat(columns) * cellWidth
        let startX = max(0, (bounds.width - contentWidth) / 2)
        let usedRows = max(1, Int(ceil(Double(end - start) / Double(columns))))
        let startY = max(0, (bounds.height - CGFloat(usedRows) * cellHeight) / 2)

        itemFrames = (start..<end).map { index in
            let slot = index - start
            let row = slot / columns
            let column = slot % columns
            return NSRect(
                x: (startX + CGFloat(column) * cellWidth).rounded(),
                y: (startY + CGFloat(row) * cellHeight).rounded(),
                width: cellWidth,
                height: cellHeight
            )
        }

        needsDisplay = true
        onPageChange?()
    }

    // MARK: - Data

    func setEntries(_ newEntries: [GridEntry]) {
        entries = newEntries
        currentPage = 0
        highlightedIndex = newEntries.isEmpty ? -1 : 0
        recalculatePagination()
    }

    func resetToFirstPage() {
        guard !entries.isEmpty else { return }
        currentPage = 0
        highlightedIndex = 0
        recalculatePagination()
    }

    func goToPage(_ page: Int) {
        guard pageCount > 0 else { return }

        currentPage = min(max(page, 0), pageCount - 1)
        highlightedIndex = entries.isEmpty ? -1 : min(currentPage * perPage, entries.count - 1)
        recalculatePagination()
    }

    func turnPage(forward: Bool) {
        goToPage(currentPage + (forward ? 1 : -1))
    }

    func highlight(_ index: Int) {
        guard !entries.isEmpty else {
            highlightedIndex = -1
            needsDisplay = true
            return
        }

        highlightedIndex = min(max(index, 0), entries.count - 1)

        if highlightedIndex / perPage != currentPage {
            recalculatePagination()
        } else {
            needsDisplay = true
        }
    }

    func moveSelection(_ direction: GridDirection) {
        guard !entries.isEmpty else { return }

        let index = max(highlightedIndex, 0)
        let page = index / perPage
        let slot = index % perPage
        let column = slot % columns
        var target = index

        switch direction {
        case .left:
            if slot > 0 {
                target = index - 1
            } else if page > 0 {
                target = page * perPage - 1
            }

        case .right:
            if index + 1 < entries.count {
                target = index + 1
            }

        case .up:
            if slot >= columns {
                target = index - columns
            } else if page > 0 {
                let previousPageStart = (page - 1) * perPage
                let previousPageEnd = page * perPage - 1
                let candidate = previousPageStart + (rows - 1) * columns + column
                target = min(candidate, previousPageEnd)
            }

        case .down:
            if slot + columns < perPage, index + columns < entries.count {
                target = index + columns
            } else {
                let nextPageStart = (page + 1) * perPage
                if nextPageStart < entries.count {
                    let nextPageEnd = min(nextPageStart + perPage, entries.count) - 1
                    target = min(nextPageStart + column, nextPageEnd)
                }
            }
        }

        highlight(target)
    }

    func activateHighlighted() {
        guard entries.indices.contains(highlightedIndex) else { return }
        onActivateEntry?(entries[highlightedIndex])
    }

    // MARK: - Events

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        if let slot = itemFrames.firstIndex(where: { $0.contains(point) }) {
            let index = pageStartIndex + slot
            if entries.indices.contains(index) {
                highlight(index)
                pressedIndex = index
                pressOrigin = point
                dragSessionStarted = false
                return
            }
        }

        pressedIndex = nil
        onDismiss?()
    }

    /// A click opens the app or folder on mouse up, so a small move can start
    /// a drag instead.
    override func mouseUp(with event: NSEvent) {
        defer {
            pressedIndex = nil
            dragSessionStarted = false
        }

        guard !dragSessionStarted, let index = pressedIndex, entries.indices.contains(index) else { return }
        onActivateEntry?(entries[index])
    }

    override func mouseDragged(with event: NSEvent) {
        guard let index = pressedIndex, entries.indices.contains(index), !dragSessionStarted else { return }

        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - pressOrigin.x, point.y - pressOrigin.y) > 4 else { return }
        guard let slot = itemFrames.firstIndex(where: { $0.contains(pressOrigin) }) else { return }

        let entry = entries[index]
        let writer = NSPasteboardItem()
        writer.setString(entry.id, forType: .launchpadEntryKey)

        if case .app(let item) = entry {
            writer.setString(item.storageKey, forType: .launchpadAppKey)
        }

        let cellFrame = itemFrames[slot]
        let dragRect: NSRect
        let contents: NSImage

        if case .app(let item) = entry {
            dragRect = NSRect(
                x: point.x - iconSize / 2,
                y: point.y - iconSize / 2,
                width: iconSize,
                height: iconSize
            )
            contents = item.icon
        } else {
            dragRect = NSRect(
                x: cellFrame.midX - folderWidth / 2,
                y: cellFrame.minY + 12,
                width: folderWidth,
                height: folderBodyHeight + 12
            )
            contents = dragImage(of: dragRect) ?? iconLibrary.image(named: "folder") ?? NSImage()
        }

        let draggingItem = NSDraggingItem(pasteboardWriter: writer)
        draggingItem.setDraggingFrame(dragRect, contents: contents)

        dragSessionStarted = true
        pressedIndex = nil
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    /// Draws one cell into an image, so a dragged folder looks like a folder.
    private func dragImage(of rect: NSRect) -> NSImage? {
        guard let rep = bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: rect.size)
        image.addRepresentation(rep)
        return image
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .move
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        pressedIndex = nil
        dragSessionStarted = false
        cancelEdgeTurn()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let slot = itemFrames.firstIndex(where: { $0.contains(point) }) else { return }
        let index = pageStartIndex + slot
        guard index != highlightedIndex, entries.indices.contains(index) else { return }
        highlight(index)
    }

    /// The scroll wheel and two-finger swipes turn one page at a time.
    /// Scrolling down goes forward, scrolling up goes back.
    override func scrollWheel(with event: NSEvent) {
        guard pageCount > 1, dateLimitReached() else {
            super.scrollWheel(with: event)
            return
        }

        let deltaX = event.scrollingDeltaX
        let deltaY = event.scrollingDeltaY

        if abs(deltaY) >= abs(deltaX) {
            guard abs(deltaY) > 0.5 else { return }
            lastPageTurn = Date()
            turnPage(forward: deltaY < 0)
        } else {
            guard abs(deltaX) > 0.5 else { return }
            lastPageTurn = Date()
            turnPage(forward: deltaX < 0)
        }
    }

    private func dateLimitReached() -> Bool {
        Date().timeIntervalSince(lastPageTurn) > 0.3
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let slot = itemFrames.firstIndex(where: { $0.contains(point) }) else {
            return emptyContextMenuProvider?()
        }

        let index = pageStartIndex + slot
        guard entries.indices.contains(index) else { return nil }

        highlight(index)
        return contextMenuProvider?(entries[index])
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53:
            onDismiss?()
        case 36, 76:
            activateHighlighted()
        case 123:
            moveSelection(.left)
        case 124:
            moveSelection(.right)
        case 125:
            moveSelection(.down)
        case 126:
            moveSelection(.up)
        case 116: // Page Up
            turnPage(forward: false)
        case 121: // Page Down
            turnPage(forward: true)
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: - Drops: reorder and folders

    /// The tab and body of a folder tile inside one cell.
    private func folderRects(in cellFrame: NSRect) -> (tab: NSRect, body: NSRect) {
        let bodyTop = cellFrame.minY + 12
        let bodyRect = NSRect(
            x: (cellFrame.midX - folderWidth / 2).rounded(),
            y: bodyTop + 9,
            width: folderWidth,
            height: folderBodyHeight
        )
        let tabRect = NSRect(
            x: bodyRect.minX + 9,
            y: bodyTop,
            width: folderWidth * 0.44,
            height: 20
        )
        return (tabRect, bodyRect)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDropTarget(sender)
        return currentDropOperation()
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDropTarget(sender)
        return currentDropOperation()
    }

    private func currentDropOperation() -> NSDragOperation {
        dropFolderIndex != nil || dropInsertionIndex != nil ? .move : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        cancelEdgeTurn()
        clearDropTarget()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropFolderIndex != nil || dropInsertionIndex != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        cancelEdgeTurn()
        defer { clearDropTarget() }

        let pasteboard = sender.draggingPasteboard

        if let index = dropFolderIndex,
           entries.indices.contains(index),
           case .folder(let category) = entries[index],
           let key = pasteboard.string(forType: .launchpadAppKey) {
            onDropAppOnFolder?(key, category.id)
            return true
        }

        if let insertion = dropInsertionIndex,
           let id = pasteboard.string(forType: .launchpadEntryKey) {
            return reorderEntry(withID: id, insertionIndex: insertion)
        }

        return false
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        cancelEdgeTurn()
        clearDropTarget()
    }

    /// Moves one entry to a new place. The gap index is the place before the
    /// entry that currently sits there. Returns false when nothing moves.
    @discardableResult
    func reorderEntry(withID id: String, insertionIndex: Int) -> Bool {
        guard let from = entries.firstIndex(where: { $0.id == id }) else { return false }

        var target = min(max(insertionIndex, 0), entries.count)
        let landing = min(target, max(entries.count - 1, 0))
        let crossesPage = from / perPage != landing / perPage

        // A drop on the same page goes into the gap before the next icon. A
        // drop on another page puts the icon in the slot under the pointer, so
        // it stays on the page the user dropped it on.
        if from < target && !crossesPage { target -= 1 }
        guard target != from else { return false }

        let entry = entries.remove(at: from)
        entries.insert(entry, at: min(target, entries.count))
        highlightedIndex = min(target, entries.count - 1)
        currentPage = highlightedIndex / perPage
        recalculatePagination()
        onReorder?()
        return true
    }

    private func updateDropTarget(_ sender: NSDraggingInfo) {
        let point = convert(sender.draggingLocation, from: nil)
        let pasteboard = sender.draggingPasteboard
        lastDragPoint = point
        lastDragIsEntry = pasteboard.string(forType: .launchpadEntryKey) != nil
        lastDragIsApp = pasteboard.string(forType: .launchpadAppKey) != nil

        setDropTarget(at: point, isEntryDrag: lastDragIsEntry, isAppDrag: lastDragIsApp)

        updateEdgeTurning(at: point)
    }

    private func setDropTarget(at point: NSPoint, isEntryDrag: Bool, isAppDrag: Bool) {
        var folder: Int?
        var insertion: Int?

        if let slot = itemFrames.firstIndex(where: { $0.contains(point) }) {
            let index = pageStartIndex + slot

            if entries.indices.contains(index) {
                let frame = itemFrames[slot]

                if case .folder = entries[index] {
                    let onBody = folderRects(in: frame).body.contains(point)
                    if onBody && (!isEntryDrag || isAppDrag) {
                        folder = index
                    } else if isEntryDrag {
                        insertion = index + (point.x > frame.midX ? 1 : 0)
                    }
                } else if isEntryDrag {
                    insertion = index + (point.x > frame.midX ? 1 : 0)
                }
            }
        }

        guard folder != dropFolderIndex || insertion != dropInsertionIndex else { return }
        dropFolderIndex = folder
        dropInsertionIndex = insertion
        needsDisplay = true
    }

    // MARK: - Paging while dragging

    private func updateEdgeTurning(at point: NSPoint) {
        guard pageCount > 1 else {
            cancelEdgeTurn()
            return
        }

        let direction: Int
        if point.x < edgeZone {
            direction = -1
        } else if point.x > bounds.width - edgeZone {
            direction = 1
        } else {
            direction = 0
        }

        guard direction != 0 else {
            cancelEdgeTurn()
            return
        }

        // One timer per edge. A new edge starts a new wait.
        guard direction != edgeTurnDirection else { return }

        edgeTurnDirection = direction
        scheduleEdgeTurn()
    }

    private func scheduleEdgeTurn() {
        edgeTurnToken += 1
        let token = edgeTurnToken

        DispatchQueue.main.asyncAfter(deadline: .now() + edgeTurnDelay) { [weak self] in
            guard let self, self.edgeTurnToken == token else { return }
            self.performEdgeTurn()
        }
    }

    private func performEdgeTurn() {
        let direction = edgeTurnDirection
        guard direction != 0 else { return }

        let before = currentPage
        turnPage(forward: direction > 0)

        guard currentPage != before else {
            cancelEdgeTurn()
            return
        }

        // The old drop place belongs to the old page, so look again with the
        // pointer where it is now.
        dropFolderIndex = nil
        dropInsertionIndex = nil
        needsDisplay = true

        if let lastDragPoint {
            setDropTarget(at: lastDragPoint, isEntryDrag: lastDragIsEntry, isAppDrag: lastDragIsApp)
        }

        // A pointer that stays at the edge keeps turning.
        if edgeTurnDirection == direction {
            scheduleEdgeTurn()
        }
    }

    private func cancelEdgeTurn() {
        edgeTurnDirection = 0
        edgeTurnToken += 1
    }

    private func clearDropTarget() {
        guard dropFolderIndex != nil || dropInsertionIndex != nil else { return }
        dropFolderIndex = nil
        dropInsertionIndex = nil
        needsDisplay = true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !entries.isEmpty else {
            drawEmptyMessage()
            return
        }

        for slot in itemFrames.indices {
            let index = pageStartIndex + slot
            guard entries.indices.contains(index) else { continue }

            let cellFrame = itemFrames[slot]
            guard cellFrame.intersects(dirtyRect) else { continue }

            let highlighted = index == highlightedIndex
            switch entries[index] {
            case .app(let item):
                drawApp(item, in: cellFrame, highlighted: highlighted)
            case .folder(let category):
                drawFolder(category, in: cellFrame, highlighted: highlighted, dropping: index == dropFolderIndex)
            }
        }

        drawInsertionIndicator()
    }

    /// A bright line shows where the dragged icon will land.
    private func drawInsertionIndicator() {
        guard let insertion = dropInsertionIndex, !itemFrames.isEmpty else { return }

        let slot = insertion - pageStartIndex
        guard slot >= 0, slot <= itemFrames.count else { return }

        let x: CGFloat
        let top: CGFloat

        if slot < itemFrames.count {
            x = itemFrames[slot].minX
            top = itemFrames[slot].minY
        } else if let last = itemFrames.last {
            x = last.maxX
            top = last.minY
        } else {
            return
        }

        let shadow = NSShadow()
        shadow.shadowColor = OverlayTone.shadow(0.45)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = .zero
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        OverlayTone.ink(0.9).setFill()
        NSBezierPath(
            roundedRect: NSRect(x: x - 1.5, y: top + 14, width: 3, height: cellHeight - 62),
            xRadius: 1.5,
            yRadius: 1.5
        ).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawApp(_ item: AppItem, in cellFrame: NSRect, highlighted: Bool) {
        let iconRect = NSRect(
            x: (cellFrame.midX - iconSize / 2).rounded(),
            y: cellFrame.minY + 10,
            width: iconSize,
            height: iconSize
        )

        if highlighted {
            OverlayTone.ink(0.18).setFill()
            NSBezierPath(
                roundedRect: iconRect.insetBy(dx: -12, dy: -12),
                xRadius: 18,
                yRadius: 18
            ).fill()
        }

        item.icon.draw(
            in: iconRect,
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )

        drawLabel(item.name, in: cellFrame, top: iconRect.maxY + 8)
    }

    private func drawFolder(_ category: AppCategory, in cellFrame: NSRect, highlighted: Bool, dropping: Bool) {
        let color = folderColorProvider?(category) ?? PreferencesStore.nsColor(hex: PreferencesStore.defaultColors[0])
        let glyphColor = glyphColorProvider?(color)

        let (tabRect, bodyRect) = folderRects(in: cellFrame)
        let bodyTop = tabRect.minY

        if highlighted || dropping {
            OverlayTone.ink(dropping ? 0.3 : 0.18).setFill()
            NSBezierPath(
                roundedRect: NSRect(
                    x: bodyRect.minX - 10,
                    y: bodyTop - 8,
                    width: bodyRect.width + 20,
                    height: bodyRect.height + 26
                ),
                xRadius: 16,
                yRadius: 16
            ).fill()
        }

        let lighter = color.blended(withFraction: 0.38, of: .white) ?? color

        NSColor.black.withAlphaComponent(0.18).setFill()
        NSBezierPath(
            roundedRect: tabRect.offsetBy(dx: 0, dy: 1),
            xRadius: 7,
            yRadius: 7
        ).fill()

        lighter.setFill()
        NSBezierPath(roundedRect: tabRect, xRadius: 7, yRadius: 7).fill()

        let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: 12, yRadius: 12)
        if let gradient = NSGradient(starting: lighter, ending: color) {
            gradient.draw(in: bodyPath, angle: -90)
        } else {
            color.setFill()
            bodyPath.fill()
        }

        OverlayTone.ink(0.2).setStroke()
        bodyPath.lineWidth = 1
        bodyPath.stroke()

        let contentRect = NSRect(
            x: bodyRect.minX + 8,
            y: bodyRect.minY + 8,
            width: bodyRect.width - 16,
            height: bodyRect.height - 16
        )

        if let iconName = category.iconName, let image = iconLibrary.image(named: iconName, tint: glyphColor) {
            let size: CGFloat = 32
            let rect = NSRect(
                x: contentRect.midX - size / 2,
                y: contentRect.midY - size / 2,
                width: size,
                height: size
            )
            drawGlyph(image, in: rect)
        } else {
            let icons = folderIconsProvider?(category) ?? []
            let center = NSPoint(x: contentRect.midX, y: contentRect.midY)

            switch icons.count {
            case 0:
                if let image = iconLibrary.image(named: "folder", tint: glyphColor) {
                    let size: CGFloat = 30
                    drawGlyph(
                        image,
                        in: NSRect(
                            x: center.x - size / 2,
                            y: center.y - size / 2,
                            width: size,
                            height: size
                        ),
                        alpha: 0.6
                    )
                }

            case 1:
                drawMiniAppIcon(icons[0], size: 30, center: center)

            case 2:
                let mini: CGFloat = 26
                let gap: CGFloat = 8
                let startX = center.x - mini - gap / 2
                for (index, icon) in icons.enumerated() {
                    drawMiniAppIcon(
                        icon,
                        size: mini,
                        center: NSPoint(x: startX + CGFloat(index) * (mini + gap) + mini / 2, y: center.y)
                    )
                }

            default:
                let mini: CGFloat = 20
                let gap: CGFloat = 4
                let total = mini * 2 + gap
                let startX = center.x - total / 2
                let startY = center.y - total / 2

                for (position, icon) in icons.prefix(4).enumerated() {
                    let column = position % 2
                    let row = position / 2
                    drawMiniAppIcon(
                        icon,
                        size: mini,
                        center: NSPoint(
                            x: startX + CGFloat(column) * (mini + gap) + mini / 2,
                            y: startY + CGFloat(row) * (mini + gap) + mini / 2
                        )
                    )
                }
            }
        }

        drawLabel(category.name, in: cellFrame, top: bodyRect.maxY + 10)
    }

    private func drawMiniAppIcon(_ image: NSImage, size: CGFloat, center: NSPoint) {
        let rect = NSRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        image.draw(
            in: rect,
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
    }

    private func drawGlyph(_ image: NSImage, in rect: NSRect, alpha: CGFloat = 1) {
        image.draw(
            in: rect,
            from: .zero,
            operation: .sourceOver,
            fraction: alpha,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
    }

    private func drawLabel(_ text: String, in cellFrame: NSRect, top: CGFloat) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.lineSpacing = 1

        let shadow = NSShadow()
        shadow.shadowColor = OverlayTone.shadow(0.7)
        shadow.shadowBlurRadius = 5
        shadow.shadowOffset = NSSize(width: 0, height: 1)

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: OverlayTone.ink(1),
            .paragraphStyle: paragraph,
            .shadow: shadow
        ]

        let labelRect = NSRect(
            x: cellFrame.minX + 6,
            y: top,
            width: cellFrame.width - 12,
            height: 34
        )
        (text as NSString).draw(in: labelRect, withAttributes: attributes)
    }

    private func drawEmptyMessage() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 17, weight: .regular),
            .foregroundColor: OverlayTone.ink(0.7),
            .paragraphStyle: paragraph
        ]

        let messageRect = NSRect(x: 0, y: bounds.midY, width: bounds.width, height: 30)
        (emptyMessage as NSString).draw(in: messageRect, withAttributes: attributes)
    }
}

extension NSPasteboard.PasteboardType {
    /// The id of a grid item that is being dragged inside the grid.
    static let launchpadEntryKey = NSPasteboard.PasteboardType("com.padgrid.launchpad.entry")
}
