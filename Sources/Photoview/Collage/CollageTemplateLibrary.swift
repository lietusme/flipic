import AppKit

/// 左侧栏的「我的模板」：缩略图网格。点一下用它新建拼图，右键管理，也可以把 .flipiclayout 文件拖进来。
final class CollageTemplateLibraryView: NSStackView {
    static var showAll = false
    /// 正在看「最近删除」。
    static var showingTrash = false
    private static let collapsedCount = 4

    private let innerWidth: CGFloat
    private(set) var rows: [CollageTemplateStore.Row] = []

    init(width: CGFloat) {
        innerWidth = width
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 6
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        registerForDraggedTypes([.fileURL])
        setAccessibilityIdentifier("collage.templates")
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged), name: CollageTemplateStore.didChange, object: nil)
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError() }
    deinit { NotificationCenter.default.removeObserver(self) }

    private var controller: CollageWindowController { CollageWindowController.shared }

    @objc private func storeChanged() { rebuild() }

    private func button(_ title: String, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.controlSize = .small
        b.font = .systemFont(ofSize: 11.5)
        b.lineBreakMode = .byTruncatingTail
        b.toolTip = title
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: innerWidth).isActive = true
        return b
    }

    private(set) var trashRows: [CollageTemplateStore.TrashRow] = []

    func rebuild() {
        for v in arrangedSubviews { removeArrangedSubview(v); v.removeFromSuperview() }
        rows = CollageTemplateStore.shared?.rows() ?? []
        trashRows = CollageTemplateStore.shared?.trashedRows() ?? []
        if trashRows.isEmpty { Self.showingTrash = false }
        let header = NSTextField(labelWithString: L10n.t("tpl.section", "我的模板") + (rows.isEmpty ? "" : "  \(rows.count)"))
        header.font = .systemFont(ofSize: 11.5, weight: .semibold)
        header.textColor = .secondaryLabelColor
        addArrangedSubview(header)
        guard CollageTemplateStore.shared != nil else { return }
        if Self.showingTrash { buildTrash(); return }

        let save = button(L10n.t("tpl.save", "存为我的模板…"), action: #selector(saveClicked))
        save.setAccessibilityIdentifier("collage.templates.save")
        addArrangedSubview(save)
        if rows.isEmpty {
            let empty = NSTextField(wrappingLabelWithString: L10n.t("tpl.empty", "还没有模板。拼好一版后存下来，下次导入新照片换进去，只做微调。"))
            empty.font = .systemFont(ofSize: 11)
            empty.textColor = .secondaryLabelColor
            empty.preferredMaxLayoutWidth = innerWidth
            empty.translatesAutoresizingMaskIntoConstraints = false
            empty.widthAnchor.constraint(equalToConstant: innerWidth).isActive = true
            addArrangedSubview(empty)
        } else {
            let visible = Self.showAll ? rows : Array(rows.prefix(Self.collapsedCount))
            let cardW = floor((innerWidth - 6) / 2)
            var index = 0
            while index < visible.count {
                let line = NSStackView()
                line.orientation = .horizontal
                line.spacing = 6
                line.alignment = .top
                for row in visible[index..<min(index + 2, visible.count)] {
                    line.addArrangedSubview(makeCard(row, width: cardW))
                }
                addArrangedSubview(line)
                index += 2
            }
            if rows.count > Self.collapsedCount {
                let more = button(Self.showAll ? L10n.t("tpl.showLess", "收起")
                                               : L10n.f("tpl.showAll", "显示全部 (%d)", rows.count), action: #selector(toggleShowAll))
                addArrangedSubview(more)
            }
        }
        addArrangedSubview(button(L10n.t("tpl.import", "导入模板…"), action: #selector(importClicked)))
        if !trashRows.isEmpty {
            let recent = button(L10n.f("trash.recent", "最近删除 (%d)", trashRows.count), action: #selector(openTrash))
            recent.setAccessibilityIdentifier("collage.templates.trash")
            addArrangedSubview(recent)
        }
    }

    // MARK: 最近删除

    private func buildTrash() {
        let title = NSTextField(labelWithString: L10n.t("trash.title", "最近删除"))
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        addArrangedSubview(title)
        let note = NSTextField(wrappingLabelWithString: L10n.t("trash.tpl.hint", "删除的模板保留 30 天，之后自动清除。"))
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = innerWidth
        note.translatesAutoresizingMaskIntoConstraints = false
        note.widthAnchor.constraint(equalToConstant: innerWidth).isActive = true
        addArrangedSubview(note)
        if trashRows.isEmpty {
            let empty = NSTextField(wrappingLabelWithString: L10n.t("trash.tpl.empty", "最近删除里没有模板。"))
            empty.font = .systemFont(ofSize: 11)
            empty.textColor = .secondaryLabelColor
            empty.preferredMaxLayoutWidth = innerWidth
            addArrangedSubview(empty)
        }
        for row in trashRows { addArrangedSubview(trashItem(row)) }
        if !trashRows.isEmpty {
            let clear = button(L10n.t("trash.clear", "清空最近删除"), action: #selector(clearTrashClicked))
            clear.setAccessibilityIdentifier("collage.templates.trash.clear")
            addArrangedSubview(clear)
        }
        let back = button(L10n.t("trash.backTemplates", "返回我的模板"), action: #selector(closeTrash))
        back.setAccessibilityIdentifier("collage.templates.trash.back")
        addArrangedSubview(back)
    }

    private func trashItem(_ row: CollageTemplateStore.TrashRow) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 6
        card.layer?.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor(white: 1, alpha: 0.08).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        card.widthAnchor.constraint(equalToConstant: innerWidth).isActive = true
        card.setAccessibilityIdentifier("collage.templates.trash.item")
        let name = NSTextField(labelWithString: row.info.name)
        name.font = .systemFont(ofSize: 11.5, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        name.toolTip = row.info.name
        let detail = NSTextField(labelWithString: L10n.f("tpl.frames", "%d 格", row.info.frameCount) + "  ·  "
                                 + L10n.f("trash.daysLeft", "还剩 %d 天", row.daysLeft))
        detail.font = .systemFont(ofSize: 10)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        let restore = NSButton(title: L10n.t("trash.restore", "恢复"), target: self, action: #selector(restoreClicked(_:)))
        let purge = NSButton(title: L10n.t("trash.deleteNow", "立即删除"), target: self, action: #selector(purgeClicked(_:)))
        for b in [restore, purge] {
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.font = .systemFont(ofSize: 11)
            b.identifier = NSUserInterfaceItemIdentifier(row.info.id.uuidString)
            b.lineBreakMode = .byTruncatingTail
        }
        restore.setAccessibilityIdentifier("collage.templates.trash.restore")
        purge.setAccessibilityIdentifier("collage.templates.trash.purge")
        let buttons = NSStackView(views: [restore, purge])
        buttons.orientation = .horizontal
        buttons.distribution = .fillEqually
        buttons.spacing = 6
        let stack = NSStackView(views: [name, detail, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return card
    }

    @objc private func openTrash() { Self.showingTrash = true; rebuild() }
    @objc private func closeTrash() { Self.showingTrash = false; rebuild() }

    private func trashID(_ sender: NSButton) -> UUID? { sender.identifier.flatMap { UUID(uuidString: $0.rawValue) } }

    @objc private func restoreClicked(_ sender: NSButton) {
        if let id = trashID(sender) { controller.restoreTemplate(id) }
    }

    @objc private func purgeClicked(_ sender: NSButton) {
        guard let id = trashID(sender), let w = controller.window,
              let row = trashRows.first(where: { $0.info.id == id }) else { return }
        CollageTemplatePrompts.confirm(in: w, message: L10n.f("trash.deleteNow.confirm", "立即删除「%@」？", row.info.name),
                                       info: L10n.t("trash.tpl.deleteNow.info", "删除后无法恢复。已经用它新建的拼图不受影响。"),
                                       action: L10n.t("trash.deleteNow", "立即删除"), destructive: true) {
            CollageTemplateStore.shared?.purgeTrashed(id)
        }
    }

    @objc private func clearTrashClicked() {
        guard let w = controller.window, !trashRows.isEmpty else { return }
        CollageTemplatePrompts.confirm(in: w, message: L10n.t("trash.clear.confirm", "清空最近删除？"),
                                       info: L10n.f("trash.clear.tplInfo", "里面的 %d 个模板将被永久删除，无法恢复。", trashRows.count),
                                       action: L10n.t("trash.clear", "清空最近删除"), destructive: true) {
            CollageTemplateStore.shared?.clearTrash()
        }
    }

    private func makeCard(_ row: CollageTemplateStore.Row, width: CGFloat) -> NSView {
        let card = CollageTemplateCard(row: row, width: width)
        card.onOpen = { [weak self] in self?.controller.newProject(fromTemplate: row.info.id) }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = row.info.id
        }
        add(L10n.t("tpl.use", "用这个模板新建"), #selector(useTemplate(_:)))
        menu.addItem(.separator())
        add(L10n.t("menu.rename", "重命名…"), #selector(renameTemplate(_:)))
        add(L10n.t("tpl.update", "更新为当前拼图"), #selector(updateTemplate(_:)))
        add(L10n.t("tpl.export", "导出…"), #selector(exportTemplate(_:)))
        menu.addItem(.separator())
        add(L10n.t("tpl.delete", "删除模板"), #selector(deleteTemplate(_:)))
        card.menu = menu
        return card
    }

    // MARK: 操作

    @objc private func saveClicked() { controller.promptSaveAsTemplate() }
    @objc private func toggleShowAll() { Self.showAll.toggle(); rebuild() }

    @objc private func importClicked() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("tpl.import", "导入模板…")
        panel.allowedContentTypes = CollageTemplatePrompts.fileTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK else { return }
            for url in panel.urls { self?.controller.importTemplateFile(url) }
        }
        if let w = controller.window { panel.beginSheetModal(for: w, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    private func id(_ sender: NSMenuItem) -> UUID? { sender.representedObject as? UUID }

    @objc private func useTemplate(_ sender: NSMenuItem) {
        if let id = id(sender) { controller.newProject(fromTemplate: id) }
    }

    @objc private func renameTemplate(_ sender: NSMenuItem) {
        guard let id = id(sender), let info = CollageTemplateStore.shared?.info(id), let w = controller.window else { return }
        CollageTemplatePrompts.askName(in: w, title: L10n.t("alert.rename", "重命名"), message: "", initial: info.name,
                                       button: L10n.t("alert.renameButton", "重命名")) { [weak self] name in
            self?.controller.renameTemplate(id, to: name)
        }
    }

    @objc private func updateTemplate(_ sender: NSMenuItem) {
        guard let id = id(sender), let info = CollageTemplateStore.shared?.info(id), let w = controller.window else { return }
        CollageTemplatePrompts.confirm(in: w, message: L10n.f("tpl.update.confirm", "用当前拼图的版式覆盖模板「%@」？", info.name),
                                       info: L10n.t("tpl.update.info", "模板里原有的版式会被替换。你的照片不会存进模板。"),
                                       action: L10n.t("tpl.update", "更新为当前拼图"), destructive: true) { [weak self] in
            self?.controller.updateTemplateFromCurrent(id)
        }
    }

    @objc private func exportTemplate(_ sender: NSMenuItem) {
        guard let id = id(sender), let info = CollageTemplateStore.shared?.info(id) else { return }
        let panel = NSSavePanel()
        panel.title = L10n.t("tpl.export.title", "导出模板")
        panel.allowedContentTypes = CollageTemplatePrompts.fileTypes
        panel.nameFieldStringValue = info.name + "." + CollageTemplateFile.fileExtension
        panel.canCreateDirectories = true
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                try self.controller.exportTemplate(id, to: url)
                self.controller.showToast(L10n.f("tpl.exported", "已导出模板「%@」", info.name))
            } catch { self.controller.showToast(error.localizedDescription) }
        }
        if let w = controller.window { panel.beginSheetModal(for: w, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    /// 删除模板：不弹确认，移进「最近删除」，提示条上可以立刻撤销。
    @objc private func deleteTemplate(_ sender: NSMenuItem) {
        if let id = id(sender) { controller.deleteTemplate(id) }
    }

    // MARK: 拖入模板文件

    private func templateFiles(_ info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { $0.pathExtension.lowercased() == CollageTemplateFile.fileExtension }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        templateFiles(sender).isEmpty || CollageTemplateStore.shared == nil ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = templateFiles(sender)
        guard !files.isEmpty else { return false }
        var any = false
        for url in files where controller.importTemplateFile(url) { any = true }
        return any
    }
}

final class CollageTemplateCard: NSView {
    var onOpen: (() -> Void)?
    private let thumb = NSImageView()
    private var downInside = false

    init(row: CollageTemplateStore.Row, width: CGFloat) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(white: 1, alpha: 0.08).cgColor
        toolTip = row.info.name
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(row.info.name)

        let thumbH = floor(width * 0.78)
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.image = row.thumbnail.flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: nil)
        thumb.translatesAutoresizingMaskIntoConstraints = false
        let name = NSTextField(labelWithString: row.info.name)
        name.font = .systemFont(ofSize: 11, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        let pages = row.info.pageCount > 1 ? "  ·  " + L10n.f("collage.pages.countShort", "%d 页", row.info.pageCount) : ""
        let detail = NSTextField(labelWithString: L10n.f("tpl.frames", "%d 格", row.info.frameCount) + pages)
        detail.font = .systemFont(ofSize: 10)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        for v in [name, detail] {
            v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let labels = NSStackView(views: [name, detail])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 0
        for v in [thumb, labels] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width),
            thumb.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            thumb.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            thumb.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            thumb.heightAnchor.constraint(equalToConstant: thumbH),
            labels.topAnchor.constraint(equalTo: thumb.bottomAnchor, constant: 3),
            labels.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            labels.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            labels.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { downInside = true }
    override func mouseUp(with event: NSEvent) {
        defer { downInside = false }
        guard downInside, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onOpen?()
    }
    override func accessibilityPerformPress() -> Bool { onOpen?(); return true }
}
