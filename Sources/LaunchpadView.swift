//
//  LaunchpadView.swift
//  Launchpad
//
//  The frosted overlay: search bar, categories (chips or folders), the icon
//  grid, page controls and the preferences button.
//

import AppKit

/// Payload for "Move to Category" menu entries.
private final class CategoryMenuPayload: NSObject {
    let appKey: String
    let categoryID: UUID

    init(appKey: String, categoryID: UUID) {
        self.appKey = appKey
        self.categoryID = categoryID
    }
}

// MARK: - Search field

/// A search field that lets the grid own the arrow keys, Return and Escape.
final class KeyForwardingSearchField: NSSearchField {

    var onSpecialKey: ((NSEvent) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if let onSpecialKey, onSpecialKey(event) {
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - Overlay view

final class LaunchpadView: NSView, NSSearchFieldDelegate {

    let searchField = KeyForwardingSearchField()

    var onActivate: ((AppItem) -> Void)?
    var onDismiss: (() -> Void)?

    private let categoryStore: CategoryStore
    private let preferences: PreferencesStore
    private let iconLibrary: IconLibrary
    private let appOrder: AppOrderStore

    private let effectView = NSVisualEffectView()
    private let tintView = GradientTintView()
    private let searchBar = NSView()
    private let magnifier = NSImageView()
    private let categoryBar = CategoryBarView()
    private let gridView = LaunchpadGridView()
    private let pageDots = PageDotsView()
    private let pagerStack = NSStackView()
    private let previousPageButton = PageArrowButton(direction: .previous)
    private let nextPageButton = PageArrowButton(direction: .next)
    private let gearButton = OverlayGearButton()

    private let folderHeader = NSStackView()
    private let backButton = NSButton()
    private let folderTitleLabel = NSTextField(labelWithString: "")
    private let editFolderButton = NSButton()

    private var allItems: [AppItem] = []
    private var selectedCategoryID: UUID?
    private var openedFolderID: UUID?
    /// The items on screen, in the order they are drawn.
    private var visibleEntries: [GridEntry] = []

    private var preferencesSheet: PreferencesSheetController?
    private var folderEditor: FolderEditorController?
    private var preferenceObserver: NSObjectProtocol?

    override var acceptsFirstResponder: Bool { true }

    // MARK: - Init

    override init(frame frameRect: NSRect) {
        categoryStore = CategoryStore()
        preferences = PreferencesStore()
        iconLibrary = .shared
        appOrder = AppOrderStore()
        super.init(frame: frameRect)
        setUp()
    }

    init(frame frameRect: NSRect, categoryStore: CategoryStore) {
        self.categoryStore = categoryStore
        preferences = PreferencesStore()
        iconLibrary = .shared
        appOrder = AppOrderStore()
        super.init(frame: frameRect)
        setUp()
    }

    init(
        frame frameRect: NSRect,
        categoryStore: CategoryStore,
        preferences: PreferencesStore,
        iconLibrary: IconLibrary = .shared,
        appOrder: AppOrderStore = AppOrderStore()
    ) {
        self.categoryStore = categoryStore
        self.preferences = preferences
        self.iconLibrary = iconLibrary
        self.appOrder = appOrder
        super.init(frame: frameRect)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("LaunchpadView does not support NSCoder.")
    }

    deinit {
        if let preferenceObserver {
            NotificationCenter.default.removeObserver(preferenceObserver)
        }
    }

    private func setUp() {
        wantsLayer = true
        buildSubviews()
        buildConstraints()

        gridView.iconLibrary = iconLibrary
        gridView.onActivateEntry = { [weak self] entry in
            self?.activate(entry)
        }
        gridView.onDismiss = { [weak self] in
            self?.onDismiss?()
        }
        gridView.onPageChange = { [weak self] in
            guard let self else { return }
            self.pageDots.configure(pageCount: self.gridView.pageCount, currentPage: self.gridView.currentPage)
            self.updatePageArrows()
        }
        gridView.contextMenuProvider = { [weak self] entry in
            self?.contextMenu(for: entry)
        }
        gridView.emptyContextMenuProvider = { [weak self] in
            self?.emptyContextMenu()
        }
        gridView.folderIconsProvider = { [weak self] category in
            self?.folderIcons(for: category) ?? []
        }
        gridView.folderColorProvider = { [weak self] category in
            self?.folderColor(for: category) ?? .systemBlue
        }
        gridView.glyphColorProvider = { [weak self] folderColor in
            self?.preferences.iconTint.color(onFolder: folderColor) ?? .white
        }
        gridView.onDropAppOnFolder = { [weak self] appKey, categoryID in
            self?.moveApp(appKey: appKey, toCategory: categoryID)
        }
        gridView.onReorder = { [weak self] in
            guard let self else { return }
            self.appOrder.setOrder(self.gridView.entries)
        }

        pageDots.onSelect = { [weak self] page in
            self?.gridView.goToPage(page)
        }
        previousPageButton.onPress = { [weak self] in
            self?.gridView.turnPage(forward: false)
        }
        nextPageButton.onPress = { [weak self] in
            self?.gridView.turnPage(forward: true)
        }
        gearButton.onPress = { [weak self] in
            self?.presentPreferences()
        }

        categoryBar.onSelect = { [weak self] id in
            self?.selectCategory(id)
        }
        categoryBar.onAdd = { [weak self] in
            self?.promptForNewCategory()
        }
        categoryBar.onRename = { [weak self] id in
            self?.promptToRenameCategory(id)
        }
        categoryBar.onDelete = { [weak self] id in
            self?.confirmDeleteCategory(id)
        }
        categoryBar.onDrop = { [weak self] appKey, categoryID in
            guard let self else { return }
            self.moveApp(appKey: appKey, toCategory: categoryID)
        }

        backButton.target = self
        backButton.action = #selector(backFromFolder)
        editFolderButton.target = self
        editFolderButton.action = #selector(editOpenedFolder)

        categoryBar.configure(categories: categoryStore.categories, selectedCategoryID: nil)
        updateChrome()
        updatePageArrows()
        applyAppearanceColors()

        preferenceObserver = NotificationCenter.default.addObserver(
            forName: PreferencesStore.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }
    }

    // MARK: - Setup

    private func buildSubviews() {
        effectView.material = .fullScreenUI
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        addSubview(effectView)

        addSubview(tintView)

        searchBar.wantsLayer = true
        searchBar.layer?.cornerRadius = 11
        searchBar.layer?.borderWidth = 1
        addSubview(searchBar)

        magnifier.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        magnifier.imageScaling = .scaleProportionallyUpOrDown
        searchBar.addSubview(magnifier)

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = .systemFont(ofSize: 15)
        searchField.delegate = self
        if let fieldCell = searchField.cell as? NSSearchFieldCell {
            fieldCell.searchButtonCell = nil
            fieldCell.cancelButtonCell = nil
        }
        searchField.onSpecialKey = { [weak self] event in
            self?.handleSpecialKey(event) ?? false
        }
        searchBar.addSubview(searchField)

        addSubview(categoryBar)
        addSubview(gridView)

        configureFolderHeader()
        addSubview(folderHeader)

        gearButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(gearButton)

        pagerStack.orientation = .horizontal
        pagerStack.spacing = 18
        pagerStack.alignment = .centerY
        pagerStack.addArrangedSubview(previousPageButton)
        pagerStack.addArrangedSubview(pageDots)
        pagerStack.addArrangedSubview(nextPageButton)
        addSubview(pagerStack)
    }

    private func configureFolderHeader() {
        backButton.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)
        backButton.imagePosition = .imageLeading
        backButton.isBordered = false
        backButton.setAccessibilityLabel("Back to all apps")

        folderTitleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        folderTitleLabel.lineBreakMode = .byTruncatingTail

        editFolderButton.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
        editFolderButton.imagePosition = .imageLeading
        editFolderButton.isBordered = false

        folderHeader.orientation = .horizontal
        folderHeader.spacing = 16
        folderHeader.alignment = .centerY
        folderHeader.addArrangedSubview(backButton)
        folderHeader.addArrangedSubview(folderTitleLabel)
        folderHeader.addArrangedSubview(editFolderButton)
        folderHeader.isHidden = true
    }

    private func buildConstraints() {
        let views: [NSView] = [
            effectView, tintView, searchBar, magnifier, searchField,
            categoryBar, folderHeader, gridView, pagerStack, gearButton
        ]
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
        }

        NSLayoutConstraint.activate([
            effectView.leadingAnchor.constraint(equalTo: leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: trailingAnchor),
            effectView.topAnchor.constraint(equalTo: topAnchor),
            effectView.bottomAnchor.constraint(equalTo: bottomAnchor),

            tintView.leadingAnchor.constraint(equalTo: leadingAnchor),
            tintView.trailingAnchor.constraint(equalTo: trailingAnchor),
            tintView.topAnchor.constraint(equalTo: topAnchor),
            tintView.bottomAnchor.constraint(equalTo: bottomAnchor),

            searchBar.centerXAnchor.constraint(equalTo: centerXAnchor),
            searchBar.topAnchor.constraint(equalTo: topAnchor, constant: 40),
            searchBar.widthAnchor.constraint(equalToConstant: 340),
            searchBar.heightAnchor.constraint(equalToConstant: 36),

            magnifier.leadingAnchor.constraint(equalTo: searchBar.leadingAnchor, constant: 12),
            magnifier.centerYAnchor.constraint(equalTo: searchBar.centerYAnchor),
            magnifier.widthAnchor.constraint(equalToConstant: 15),
            magnifier.heightAnchor.constraint(equalToConstant: 15),

            searchField.leadingAnchor.constraint(equalTo: magnifier.trailingAnchor, constant: 8),
            searchField.trailingAnchor.constraint(equalTo: searchBar.trailingAnchor, constant: -12),
            searchField.centerYAnchor.constraint(equalTo: searchBar.centerYAnchor),
            searchField.heightAnchor.constraint(equalToConstant: 22),

            gearButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            gearButton.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            gearButton.widthAnchor.constraint(equalToConstant: 34),
            gearButton.heightAnchor.constraint(equalToConstant: 34),

            categoryBar.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 14),
            categoryBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            categoryBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
            categoryBar.heightAnchor.constraint(equalToConstant: 26),

            folderHeader.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 16),
            folderHeader.centerXAnchor.constraint(equalTo: centerXAnchor),
            folderHeader.heightAnchor.constraint(equalToConstant: 26),

            gridView.topAnchor.constraint(equalTo: categoryBar.bottomAnchor, constant: 10),
            gridView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            gridView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
            gridView.bottomAnchor.constraint(equalTo: pagerStack.topAnchor, constant: -6),

            pagerStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            pagerStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
            pagerStack.heightAnchor.constraint(equalToConstant: 36),

            previousPageButton.widthAnchor.constraint(equalToConstant: 36),
            previousPageButton.heightAnchor.constraint(equalToConstant: 36),
            nextPageButton.widthAnchor.constraint(equalToConstant: 36),
            nextPageButton.heightAnchor.constraint(equalToConstant: 36)
        ])
    }

    // MARK: - Data

    func configure(items: [AppItem]) {
        allItems = items
        refresh()
    }

    /// Clears the search and returns to the first page of all apps.
    func reselectFirstItem() {
        searchField.stringValue = ""
        selectedCategoryID = nil
        openedFolderID = nil
        refresh()
        gridView.resetToFirstPage()
    }

    private func refresh() {
        applyScreenMode()

        if let id = selectedCategoryID, categoryStore.category(with: id) == nil {
            selectedCategoryID = nil
        }
        if let id = openedFolderID, categoryStore.category(with: id) == nil {
            openedFolderID = nil
        }

        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let availableItems = allItems.filter { !preferences.isHidden($0.storageKey) }
        var entries: [GridEntry] = []

        if let folderID = openedFolderID, let category = categoryStore.category(with: folderID) {
            let keys = Set(category.appKeys)
            entries = availableItems
                .filter { keys.contains($0.storageKey) && (query.isEmpty || $0.matches(query)) }
                .map { GridEntry.app($0) }
        } else if preferences.viewMode == .folders {
            let categories = categoryStore.categories
            let categorized = Set(categories.flatMap(\.appKeys))

            let folders = categories.filter {
                query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
            }
            let apps = availableItems.filter { item in
                query.isEmpty ? !categorized.contains(item.storageKey) : item.matches(query)
            }

            entries = folders.map { GridEntry.folder($0) } + apps.map { GridEntry.app($0) }
        } else {
            var visible = availableItems

            if let category = categoryStore.category(with: selectedCategoryID) {
                let keys = Set(category.appKeys)
                visible = visible.filter { keys.contains($0.storageKey) }
            }
            if !query.isEmpty {
                visible = visible.filter { $0.matches(query) }
            }

            entries = visible.map { GridEntry.app($0) }
        }

        if !query.isEmpty {
            gridView.emptyMessage = "No results"
        } else if openedFolderID != nil {
            gridView.emptyMessage = "No apps in this folder"
        } else if preferences.viewMode == .bar && selectedCategoryID != nil {
            gridView.emptyMessage = "No apps in this category"
        } else {
            gridView.emptyMessage = "No apps found"
        }

        entries = appOrder.sorted(entries) { $0.id }
        visibleEntries = entries
        gridView.setEntries(entries)
        gridView.highlight(0)
        categoryBar.configure(categories: categoryStore.categories, selectedCategoryID: selectedCategoryID)
        updateChrome()
    }

    // MARK: - Screen mode

    /// Puts the chosen screen mode on the overlay window. Automatic follows
    /// the macOS setting.
    private func applyScreenMode() {
        guard let window else { return }
        if window.appearance !== preferences.screenMode.appearance {
            window.appearance = preferences.screenMode.appearance
            applyAppearanceColors()
        }
    }

    /// Sets the colours that the macOS appearance cannot pick for itself.
    private func applyAppearanceColors() {
        let look = effectiveAppearance

        searchBar.layer?.backgroundColor = OverlayTone.backdrop(0.30, in: look).cgColor
        searchBar.layer?.borderColor = OverlayTone.ink(0.22, in: look).cgColor

        magnifier.contentTintColor = OverlayTone.ink(0.8, in: look)
        searchField.textColor = OverlayTone.ink(1, in: look)
        searchField.placeholderAttributedString = NSAttributedString(
            string: "Search",
            attributes: [
                .foregroundColor: OverlayTone.ink(0.55, in: look),
                .font: NSFont.systemFont(ofSize: 15)
            ]
        )

        folderTitleLabel.textColor = OverlayTone.ink(1, in: look)

        backButton.contentTintColor = OverlayTone.ink(1, in: look)
        backButton.attributedTitle = NSAttributedString(
            string: "All",
            attributes: [
                .foregroundColor: OverlayTone.ink(0.85, in: look),
                .font: NSFont.systemFont(ofSize: 12, weight: .medium)
            ]
        )

        editFolderButton.contentTintColor = OverlayTone.ink(1, in: look)
        editFolderButton.attributedTitle = NSAttributedString(
            string: "Icon & Colour…",
            attributes: [
                .foregroundColor: OverlayTone.ink(0.85, in: look),
                .font: NSFont.systemFont(ofSize: 12, weight: .medium)
            ]
        )

        tintView.applyColors(in: look)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearanceColors()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyScreenMode()
        applyAppearanceColors()
    }

    private func updateChrome() {
        let folderMode = preferences.viewMode == .folders
        let folderOpen = openedFolderID != nil

        categoryBar.isHidden = folderMode || folderOpen
        folderHeader.isHidden = !folderOpen

        if let id = openedFolderID, let category = categoryStore.category(with: id) {
            folderTitleLabel.stringValue = category.name
        }
    }

    private func folderIcons(for category: AppCategory) -> [NSImage] {
        let keys = Set(category.appKeys)
        return allItems
            .filter { keys.contains($0.storageKey) && !preferences.isHidden($0.storageKey) }
            .prefix(4)
            .map(\.icon)
    }

    private func folderColor(for category: AppCategory) -> NSColor {
        let colors = preferences.presetColors
        guard !colors.isEmpty else { return .systemBlue }

        // A fixed colour from an old save stays until the user picks a place.
        if category.colorSlot == nil, let hex = category.colorHex {
            return PreferencesStore.nsColor(hex: hex)
        }

        return PreferencesStore.nsColor(hex: colors[colorSlot(for: category)])
    }

    /// The place in the eight theme colours that colours this folder. A folder
    /// without a chosen place uses the place that matches its position.
    private func colorSlot(for category: AppCategory) -> Int {
        let count = preferences.presetColors.count
        guard count > 0 else { return 0 }

        if let slot = category.colorSlot {
            return ((slot % count) + count) % count
        }

        let position = categoryStore.categories.firstIndex(where: { $0.id == category.id }) ?? 0
        return position % count
    }

    // MARK: - Activation

    private func activate(_ entry: GridEntry) {
        switch entry {
        case .app(let item):
            onActivate?(item)
        case .folder(let category):
            openedFolderID = category.id
            selectedCategoryID = nil
            searchField.stringValue = ""
            refresh()
            window?.makeFirstResponder(searchField)
        }
    }

    func closeFolder() {
        openedFolderID = nil
        refresh()
        window?.makeFirstResponder(searchField)
    }

    @objc private func backFromFolder() {
        closeFolder()
    }

    @objc private func editOpenedFolder() {
        guard let id = openedFolderID else { return }
        presentFolderEditor(for: id)
    }

    // MARK: - Categories

    func createCategory(named name: String, including appKeys: [String] = []) {
        let category = categoryStore.create(name: name, appKeys: appKeys)
        selectedCategoryID = preferences.viewMode == .bar ? category.id : nil
        refresh()
    }

    func selectCategory(_ id: UUID?) {
        selectedCategoryID = id
        openedFolderID = nil
        refresh()
    }

    func renameCategory(_ id: UUID, to name: String) {
        categoryStore.rename(id, to: name)
        refresh()
    }

    func deleteCategory(_ id: UUID) {
        categoryStore.delete(id)
        if selectedCategoryID == id { selectedCategoryID = nil }
        if openedFolderID == id { openedFolderID = nil }
        refresh()
    }

    /// Used by drag and drop. A nil category means "take it out of its category".
    func moveApp(appKey: String, toCategory categoryID: UUID?) {
        if let categoryID {
            categoryStore.assign(appKey: appKey, to: categoryID)
        } else {
            categoryStore.remove(appKey: appKey)
        }
        refresh()
    }

    func applyFolderStyle(id: UUID, icon: String?, slot: Int) {
        categoryStore.setIcon(icon, for: id)
        categoryStore.setColorSlot(slot, for: id)
        refresh()
    }

    func presentFolderEditor(for id: UUID) {
        guard let category = categoryStore.category(with: id), let window else { return }

        let controller = FolderEditorController(
            category: category,
            preferences: preferences,
            iconLibrary: iconLibrary,
            defaultSlot: colorSlot(for: category)
        ) { [weak self] icon, slot in
            self?.applyFolderStyle(id: id, icon: icon, slot: slot)
        }

        folderEditor = controller
        controller.present(on: window)
    }

    private func presentPreferences() {
        guard let window else { return }
        if preferencesSheet == nil {
            preferencesSheet = PreferencesSheetController(preferences: preferences, apps: allItems)
        }
        preferencesSheet?.present(on: window)
    }

    // MARK: - Menus

    private func contextMenu(for entry: GridEntry) -> NSMenu? {
        switch entry {
        case .app(let item): return appMenu(for: item)
        case .folder(let category): return folderMenu(for: category)
        }
    }

    private func appMenu(for item: AppItem) -> NSMenu {
        let menu = NSMenu()
        let key = item.storageKey

        let open = NSMenuItem(title: "Open \(item.name)", action: #selector(openFromMenu(_:)), keyEquivalent: "")
        open.target = self
        open.representedObject = key
        menu.addItem(open)

        let showInFinder = NSMenuItem(
            title: "Show in Finder…",
            action: #selector(showInFinder(_:)),
            keyEquivalent: ""
        )
        showInFinder.target = self
        showInFinder.representedObject = item.url
        menu.addItem(showInFinder)

        menu.addItem(.separator())

        let newCategory = NSMenuItem(
            title: "New Category with \(item.name)…",
            action: #selector(newCategoryWithApp(_:)),
            keyEquivalent: ""
        )
        newCategory.target = self
        newCategory.representedObject = key
        menu.addItem(newCategory)

        let hide = NSMenuItem(
            title: "Hide from PadGrid",
            action: #selector(hideAppFromMenu(_:)),
            keyEquivalent: ""
        )
        hide.target = self
        hide.representedObject = key
        menu.addItem(hide)

        if !categoryStore.categories.isEmpty {
            let moveTo = NSMenuItem(title: "Move to Category", action: nil, keyEquivalent: "")
            let submenu = NSMenu()

            for category in categoryStore.categories {
                let entry = NSMenuItem(
                    title: category.name,
                    action: #selector(assignToCategory(_:)),
                    keyEquivalent: ""
                )
                entry.target = self
                entry.representedObject = CategoryMenuPayload(appKey: key, categoryID: category.id)
                entry.state = category.appKeys.contains(key) ? .on : .off
                submenu.addItem(entry)
            }

            if categoryStore.categoryID(forAppKey: key) != nil {
                submenu.addItem(.separator())
                let remove = NSMenuItem(
                    title: "Remove from Category",
                    action: #selector(removeFromCategory(_:)),
                    keyEquivalent: ""
                )
                remove.target = self
                remove.representedObject = key
                submenu.addItem(remove)
            }

            moveTo.submenu = submenu
            menu.addItem(moveTo)
        }

        return menu
    }

    private func folderMenu(for category: AppCategory) -> NSMenu {
        let menu = NSMenu()

        let open = NSMenuItem(title: "Open \(category.name)", action: #selector(openFolder(_:)), keyEquivalent: "")
        open.target = self
        open.representedObject = category.id
        menu.addItem(open)
        menu.addItem(.separator())

        let look = NSMenuItem(title: "Icon & Colour…", action: #selector(editFolderMenuItem(_:)), keyEquivalent: "")
        look.target = self
        look.representedObject = category.id
        menu.addItem(look)

        let rename = NSMenuItem(title: "Rename Category…", action: #selector(renameFolderMenuItem(_:)), keyEquivalent: "")
        rename.target = self
        rename.representedObject = category.id
        menu.addItem(rename)

        let delete = NSMenuItem(title: "Delete Category", action: #selector(deleteFolderMenuItem(_:)), keyEquivalent: "")
        delete.target = self
        delete.representedObject = category.id
        menu.addItem(delete)

        return menu
    }

    private func emptyContextMenu() -> NSMenu {
        let menu = NSMenu()
        // Keeps the sort items disabled when the grid is empty.
        menu.autoenablesItems = false

        let ascending = NSMenuItem(
            title: "Sort Ascending",
            action: #selector(sortAscendingFromMenu),
            keyEquivalent: ""
        )
        ascending.target = self
        ascending.isEnabled = !visibleEntries.isEmpty
        menu.addItem(ascending)

        let descending = NSMenuItem(
            title: "Sort Descending",
            action: #selector(sortDescendingFromMenu),
            keyEquivalent: ""
        )
        descending.target = self
        descending.isEnabled = !visibleEntries.isEmpty
        menu.addItem(descending)

        menu.addItem(.separator())

        let newCategory = NSMenuItem(title: "New Category…", action: #selector(newCategoryFromMenu), keyEquivalent: "")
        newCategory.target = self
        menu.addItem(newCategory)

        let settings = NSMenuItem(title: "Preferences…", action: #selector(openPreferencesFromMenu), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        return menu
    }

    // MARK: - Sorting

    @objc private func sortAscendingFromMenu() {
        sortEntries(ascending: true)
    }

    @objc private func sortDescendingFromMenu() {
        sortEntries(ascending: false)
    }

    /// Sorts the items on screen by name and saves the new order. Folders stay
    /// in front of the apps, as they are in the normal layout.
    private func sortEntries(ascending: Bool) {
        guard !visibleEntries.isEmpty else { return }

        var folders: [GridEntry] = []
        var apps: [GridEntry] = []
        for entry in visibleEntries {
            if case .folder = entry {
                folders.append(entry)
            } else {
                apps.append(entry)
            }
        }

        func byName(_ list: [GridEntry]) -> [GridEntry] {
            list.sorted { lhs, rhs in
                let result = lhs.title.localizedStandardCompare(rhs.title)
                if result == .orderedSame { return lhs.id < rhs.id }
                return ascending ? result == .orderedAscending : result == .orderedDescending
            }
        }

        visibleEntries = byName(folders) + byName(apps)
        appOrder.setOrder(visibleEntries)
        gridView.setEntries(visibleEntries)
        gridView.highlight(0)
    }

    @objc private func hideAppFromMenu(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        preferences.setHidden(true, for: key)
    }

    @objc private func showInFinder(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func openFromMenu(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String,
              let item = allItems.first(where: { $0.storageKey == key })
        else { return }
        onActivate?(item)
    }

    @objc private func newCategoryWithApp(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String,
              let item = allItems.first(where: { $0.storageKey == key })
        else { return }

        promptForCategoryName(
            title: "New Category",
            message: "The category starts with \(item.name).",
            initialName: ""
        ) { [weak self] name in
            guard let self, let name else { return }
            self.createCategory(named: name, including: [key])
        }
    }

    @objc private func assignToCategory(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? CategoryMenuPayload else { return }
        categoryStore.assign(appKey: payload.appKey, to: payload.categoryID)
        refresh()
    }

    @objc private func removeFromCategory(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        categoryStore.remove(appKey: key)
        refresh()
    }

    @objc private func openFolder(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let category = categoryStore.category(with: id)
        else { return }
        activate(.folder(category))
    }

    @objc private func editFolderMenuItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        presentFolderEditor(for: id)
    }

    @objc private func renameFolderMenuItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        promptToRenameCategory(id)
    }

    @objc private func deleteFolderMenuItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        confirmDeleteCategory(id)
    }

    @objc private func newCategoryFromMenu() {
        promptForNewCategory()
    }

    @objc private func openPreferencesFromMenu() {
        presentPreferences()
    }

    // MARK: - Category dialogs

    private func promptForNewCategory() {
        promptForCategoryName(
            title: "New Category",
            message: "Type a name. Then right-click an app to move it into this category.",
            initialName: ""
        ) { [weak self] name in
            guard let self, let name else { return }
            self.createCategory(named: name)
        }
    }

    private func promptToRenameCategory(_ id: UUID) {
        guard let category = categoryStore.category(with: id) else { return }

        promptForCategoryName(
            title: "Rename Category",
            message: "Type a new name for \(category.name).",
            initialName: category.name
        ) { [weak self] name in
            guard let self, let name else { return }
            self.renameCategory(id, to: name)
        }
    }

    private func confirmDeleteCategory(_ id: UUID) {
        guard let category = categoryStore.category(with: id), let window else { return }

        let alert = NSAlert()
        alert.messageText = "Delete \(category.name)?"
        alert.informativeText = "The apps inside go back to All. Nothing is deleted except the category."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true

        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            self.window?.makeFirstResponder(self.searchField)
            if response == .alertFirstButtonReturn {
                self.deleteCategory(id)
            }
        }
    }

    private func promptForCategoryName(
        title: String,
        message: String,
        initialName: String,
        completion: @escaping (String?) -> Void
    ) {
        guard let window else {
            completion(nil)
            return
        }

        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = initialName
        field.placeholderString = "Category name"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        alert.beginSheetModal(for: window) { [weak self] response in
            self?.window?.makeFirstResponder(self?.searchField)

            guard response == .alertFirstButtonReturn else {
                completion(nil)
                return
            }

            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            completion(name.isEmpty ? nil : name)
        }
    }

    // MARK: - Events

    func controlTextDidChange(_ obj: Notification) {
        refresh()
    }

    private func handleSpecialKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: // Escape
            if openedFolderID != nil {
                closeFolder()
            } else {
                onDismiss?()
            }
            return true
        case 36, 76: // Return, Enter
            gridView.activateHighlighted()
            return true
        case 123:
            gridView.moveSelection(.left)
            return true
        case 124:
            gridView.moveSelection(.right)
            return true
        case 125:
            gridView.moveSelection(.down)
            return true
        case 126:
            gridView.moveSelection(.up)
            return true
        case 116: // Page Up
            gridView.turnPage(forward: false)
            return true
        case 121: // Page Down
            gridView.turnPage(forward: true)
            return true
        default:
            return false
        }
    }

    override func keyDown(with event: NSEvent) {
        if handleSpecialKey(event) {
            return
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        onDismiss?()
    }

    private func updatePageArrows() {
        let pages = gridView.pageCount
        let page = gridView.currentPage
        previousPageButton.isHidden = pages <= 1 || page <= 0
        nextPageButton.isHidden = pages <= 1 || page >= pages - 1
    }
}

// MARK: - Gear button

/// The round preferences button in the top-right corner of the overlay.
final class OverlayGearButton: NSView {

    var onPress: (() -> Void)?

    private var hoverArea: NSTrackingArea?
    private var isHovered = false {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Preferences")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("OverlayGearButton does not support NSCoder.")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
        OverlayTone.backdrop(isHovered ? 0.34 : 0.20).setFill()
        circle.fill()

        OverlayTone.ink(isHovered ? 0.42 : 0.2).setStroke()
        circle.lineWidth = 1
        circle.stroke()

        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
            .applying(.init(paletteColors: [OverlayTone.ink(0.92)]))
        guard let gear = NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        else { return }

        let size: CGFloat = 16
        gear.draw(
            in: NSRect(x: bounds.midX - size / 2, y: bounds.midY - size / 2, width: size, height: size),
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0,
            respectFlipped: true,
            hints: nil
        )
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let hoverArea {
            removeTrackingArea(hoverArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func mouseDown(with event: NSEvent) {
        onPress?()
    }
}

// MARK: - Gradient tint

/// A soft gradient over the blur, so the labels stay readable. It is dark in
/// dark mode and light in light mode.
private final class GradientTintView: NSView {

    private let gradient = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        gradient.locations = [0, 1]
        layer = gradient
        applyColors(in: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("GradientTintView does not support NSCoder.")
    }

    func applyColors(in appearance: NSAppearance?) {
        gradient.colors = [
            OverlayTone.backdrop(0.34, in: appearance).cgColor,
            OverlayTone.backdrop(0.55, in: appearance).cgColor
        ]
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors(in: effectiveAppearance)
    }
}

// MARK: - Page dots

/// Dots at the bottom of the overlay. One dot per page, the active dot is bright.
final class PageDotsView: NSView {

    var onSelect: ((Int) -> Void)?

    private var pageCount = 0
    private var currentPage = 0
    private let dotSize: CGFloat = 7
    private let dotSpacing: CGFloat = 12

    override var isFlipped: Bool { true }

    func configure(pageCount: Int, currentPage: Int) {
        guard pageCount != self.pageCount || currentPage != self.currentPage else { return }
        self.pageCount = pageCount
        self.currentPage = currentPage
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: pageCount > 1 ? max(totalWidth, 1) : 0, height: 12)
    }

    private var totalWidth: CGFloat {
        guard pageCount > 0 else { return 0 }
        return CGFloat(pageCount) * dotSize + CGFloat(pageCount - 1) * dotSpacing
    }

    private func dotRect(at index: Int) -> NSRect {
        let startX = bounds.midX - totalWidth / 2
        return NSRect(
            x: startX + CGFloat(index) * (dotSize + dotSpacing),
            y: bounds.midY - dotSize / 2,
            width: dotSize,
            height: dotSize
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard pageCount > 1 else { return }

        for page in 0..<pageCount {
            let color = page == currentPage
                ? OverlayTone.ink(0.95)
                : OverlayTone.ink(0.35)
            color.setFill()
            NSBezierPath(ovalIn: dotRect(at: page)).fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard pageCount > 1 else { return }

        let point = convert(event.locationInWindow, from: nil)
        for page in 0..<pageCount where dotRect(at: page).insetBy(dx: -4, dy: -6).contains(point) {
            onSelect?(page)
            return
        }
    }
}

// MARK: - Page arrow

/// A round on-screen arrow that turns one page.
final class PageArrowButton: NSView {

    enum Direction {
        case previous, next
    }

    var onPress: (() -> Void)?

    let direction: Direction
    private var hoverArea: NSTrackingArea?
    private var isHovered = false {
        didSet { needsDisplay = true }
    }

    init(direction: Direction) {
        self.direction = direction
        super.init(frame: NSRect(x: 0, y: 0, width: 36, height: 36))

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(direction == .previous ? "Previous page" : "Next page")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PageArrowButton does not support NSCoder.")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
        OverlayTone.backdrop(isHovered ? 0.34 : 0.20).setFill()
        circle.fill()

        OverlayTone.ink(isHovered ? 0.4 : 0.2).setStroke()
        circle.lineWidth = 1
        circle.stroke()

        let path = NSBezierPath()
        path.lineWidth = 2.2
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        let centerX = bounds.midX
        let centerY = bounds.midY
        let halfWidth: CGFloat = 3.5
        let halfHeight: CGFloat = 6
        let tipX = direction == .previous ? centerX - halfWidth : centerX + halfWidth
        let backX = direction == .previous ? centerX + halfWidth : centerX - halfWidth

        path.move(to: NSPoint(x: backX, y: centerY - halfHeight))
        path.line(to: NSPoint(x: tipX, y: centerY))
        path.line(to: NSPoint(x: backX, y: centerY + halfHeight))
        path.stroke()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let hoverArea {
            removeTrackingArea(hoverArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func mouseDown(with event: NSEvent) {
        onPress?()
    }
}
