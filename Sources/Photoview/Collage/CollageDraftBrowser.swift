import AppKit

/// Available before a photo is open. Only visible rows need to load preview images.
final class CollageDraftBrowser: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    static let shared = CollageDraftBrowser()
    static var title: String { L10n.t("draft.title", "最近在拼") }
    static func button() -> NSButton {
        let button = NSButton(title: title, target: CollageDraftBrowser.self, action: #selector(openBrowser(_:)))
        button.bezelStyle = .rounded
        button.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.identifier = .init("collage.recent")
        return button
    }
    @objc private static func openBrowser(_ sender: Any?) { shared.show() }

    static func showInterruptedIfNeeded() -> Bool {
        guard CollageDraftStore.shared?.hasInterruptedDraft == true else { return false }
        shared.show()
        return true
    }

    private static weak var visibleBrowser: CollageDraftBrowser?
    static func refreshIfVisible() {
        guard let browser = visibleBrowser, browser.window?.isVisible == true else { return }
        browser.reload()
    }

    private let table = NSTableView()
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let empty = NSTextField(wrappingLabelWithString: L10n.t("draft.empty", "还没有草稿。选好照片，点击「拼图」就会自动保存。"))
    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f
    }()
    private(set) var rows: [CollageDraftStore.Row] = []
    private var store: CollageDraftStore? { CollageDraftStore.shared }
    /// 正在看「最近删除」。
    private(set) var showingTrash = false
    private var trashInfo: [UUID: (deletedAt: Date, daysLeft: Int)] = [:]
    let trashButton = NSButton()
    let clearTrashButton = NSButton()
    let toast = CollageUndoToastView()
    private var trashedCount = 0

    private init() {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 514),
                           styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        win.minSize = NSSize(width: 550, height: 328)
        win.title = Self.title
        win.appearance = NSAppearance(named: .darkAqua)
        win.isReleasedWhenClosed = false
        super.init(window: win)
        guard let content = win.contentView else { return }
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let column = NSTableColumn(identifier: .init("draft"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.style = .inset
        table.backgroundColor = .clear
        table.headerView = nil
        table.focusRingType = .none
        table.rowHeight = 104
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelection)
        scroll.documentView = table

        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 12)
        empty.textColor = .secondaryLabelColor
        empty.alignment = .center
        trashButton.bezelStyle = .rounded
        trashButton.controlSize = .small
        trashButton.target = self
        trashButton.action = #selector(toggleTrash)
        trashButton.identifier = .init("collage.recent.trash")
        clearTrashButton.bezelStyle = .rounded
        clearTrashButton.controlSize = .small
        clearTrashButton.title = L10n.t("trash.clear", "清空最近删除")
        clearTrashButton.target = self
        clearTrashButton.action = #selector(clearTrashClicked)
        clearTrashButton.isHidden = true
        for child in [hint, scroll, empty, trashButton, clearTrashButton, toast] as [NSView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(child)
        }
        NSLayoutConstraint.activate([
            hint.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            hint.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            hint.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 4),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -4),
            scroll.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: trashButton.topAnchor, constant: -8),
            trashButton.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            trashButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            clearTrashButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            clearTrashButton.centerYAnchor.constraint(equalTo: trashButton.centerYAnchor),
            toast.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: trashButton.topAnchor, constant: -14),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.widthAnchor.constraint(equalTo: scroll.widthAnchor, multiplier: 0.76)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(previewChanged(_:)),
                                               name: CollageDraftStore.thumbnailsChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show() {
        guard let window else { return }
        Self.visibleBrowser = self
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        reload()
        if !rows.isEmpty { table.scrollRowToVisible(0) }
    }

    private func reload(select: UUID? = nil) {
        let active = CollageWindowController.activeDraftID
        if showingTrash {
            let list = store?.trashedRows() ?? []
            rows = list.map(\.row)
            trashInfo = Dictionary(uniqueKeysWithValues: list.map { ($0.row.info.id, ($0.deletedAt, $0.daysLeft)) })
            trashedCount = list.count
        } else {
            do { rows = try store?.rows(active: active) ?? [] }
            catch { present(error); return }
            trashedCount = store?.trashedCount ?? 0
        }
        empty.stringValue = showingTrash ? L10n.t("trash.draft.empty", "最近删除里没有草稿。")
                                         : L10n.t("draft.empty", "还没有草稿。选好照片，点击「拼图」就会自动保存。")
        empty.isHidden = !rows.isEmpty
        if showingTrash {
            hint.stringValue = L10n.t("trash.draft.hint", "删除的草稿保留 30 天，之后自动清除。原照片和导出的图片不受影响。")
            trashButton.title = L10n.t("trash.back", "返回最近在拼")
        } else {
            hint.stringValue = rows.contains(where: { $0.interrupted })
                ? L10n.t("draft.interrupted", "上次意外退出了。点击「恢复」继续编辑自动保存的草稿。")
                : L10n.t("draft.hint", "草稿自动保存在这台 Mac 上。请保留原照片和底图。")
            trashButton.title = L10n.f("trash.recent", "最近删除 (%d)", trashedCount)
        }
        trashButton.isHidden = !showingTrash && trashedCount == 0
        clearTrashButton.isHidden = !showingTrash || rows.isEmpty
        table.reloadData()
        if let select, let index = rows.firstIndex(where: { $0.info.id == select }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }
    }

    @objc private func previewChanged(_ note: Notification) {
        guard window?.isVisible == true, let info = note.object as? CollageDraftInfo,
              let file = note.userInfo?["file"] as? URL,
              let index = rows.firstIndex(where: { $0.info.revision == info.revision }) else { return }
        rows[index].thumbnail = file
        // Keep selection and scroll position while the previews arrive.
        if let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? CollageDraftCell {
            cell.preview.image = NSImage(contentsOf: file)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let key = NSUserInterfaceItemIdentifier("CollageDraftCell")
        let cell = table.makeView(withIdentifier: key, owner: nil) as? CollageDraftCell ?? CollageDraftCell()
        cell.identifier = key
        let entry = rows[row], id = entry.info.id
        cell.name.stringValue = entry.info.name
        cell.name.toolTip = entry.info.name
        cell.preview.image = entry.thumbnail.flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        let pageText = (entry.info.pageCount ?? 1) > 1 ? "  ·  " + L10n.f("collage.pages.countShort", "%d 页", entry.info.pageCount ?? 1) : ""
        cell.detail.stringValue = entry.damaged ? "" : entry.info.mode.title + pageText + "  ·  " + dateFormatter.string(from: entry.info.edited)
        cell.detail.toolTip = cell.detail.stringValue
        cell.resume.title = entry.interrupted ? L10n.t("draft.restore", "恢复") : L10n.t("draft.resume", "继续编辑")
        cell.resume.isEnabled = !entry.damaged
        cell.resume.bezelColor = entry.interrupted ? .controlAccentColor : nil
        cell.resume.target = self
        cell.resume.action = #selector(openRow(_:))
        cell.id = id
        if showingTrash {
            let info = trashInfo[id]
            let left = info.map { L10n.f("trash.daysLeft", "还剩 %d 天", $0.daysLeft) } ?? ""
            let when = info.map { dateFormatter.string(from: $0.deletedAt) } ?? ""
            cell.detail.stringValue = entry.damaged ? "" : entry.info.mode.title + "  ·  " + L10n.f("trash.deletedAt", "删除于 %@", when) + "  ·  " + left
            cell.detail.toolTip = cell.detail.stringValue
            cell.resume.title = L10n.t("trash.restore", "恢复")
            cell.resume.isEnabled = true
            cell.resume.bezelColor = nil
            cell.resume.action = #selector(restoreRow(_:))
            cell.purge.target = self
            cell.purge.action = #selector(purgeRow(_:))
            cell.trashMode = true
            cell.menu = nil
            return cell
        }
        cell.trashMode = false
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, enabled: Bool) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = id
            item.isEnabled = enabled
        }
        menu.autoenablesItems = false
        add(L10n.t("menu.rename", "重命名…"), #selector(rename(_:)), enabled: !entry.damaged)
        add(L10n.t("draft.makeCopy", "创建副本"), #selector(makeCopy(_:)), enabled: !entry.damaged)
        add(L10n.t("tpl.useLayout", "用这个排版新建"), #selector(useLayout(_:)), enabled: !entry.damaged)
        add(L10n.t("tpl.save", "存为我的模板…"), #selector(saveAsTemplate(_:)), enabled: !entry.damaged && CollageTemplateStore.shared != nil)
        menu.addItem(.separator())
        add(L10n.t("draft.delete", "删除草稿"), #selector(deleteDraft(_:)), enabled: true)
        cell.menu = menu
        cell.more.target = self
        cell.more.action = #selector(showMenu(_:))
        return cell
    }

    @objc private func showMenu(_ sender: NSButton) {
        sender.superview?.menu?.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func openRow(_ sender: NSButton) {
        if let id = (sender.superview as? CollageDraftCell)?.id { resume(id) }
    }

    @objc private func openSelection() {
        let row = table.clickedRow
        if !showingTrash, rows.indices.contains(row) && !rows[row].damaged { resume(rows[row].info.id) }
    }

    private func resume(_ id: UUID) {
        do {
            try CollageWindowController.shared.resumeDraft(id, from: window)
            window?.orderOut(nil)
        } catch CocoaError.userCancelled { return }
        catch { present(error) }
    }

    private func present(_ error: Error) {
        guard let window, window.attachedSheet == nil else { return }
        NSAlert(error: error).beginSheetModal(for: window)
    }

    @objc private func rename(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let window,
              let row = rows.first(where: { $0.info.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = L10n.t("alert.rename", "重命名")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        input.stringValue = row.info.name
        input.usesSingleLineMode = true
        input.lineBreakMode = .byTruncatingTail
        alert.accessoryView = input
        alert.addButton(withTitle: L10n.t("alert.renameButton", "重命名"))
        alert.addButton(withTitle: L10n.t("alert.cancel", "取消"))
        alert.window.initialFirstResponder = input
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self, let store = self.store else { return }
            do {
                let info = try store.rename(id, to: input.stringValue)
                if id == CollageWindowController.activeDraftID { CollageWindowController.shared.didRenameDraft(info) }
                self.reload(select: id)
            } catch { self.present(error) }
        }
    }

    /// 复制一份带照片的草稿并直接打开它，原草稿不动。
    @objc private func makeCopy(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let store else { return }
        do {
            let copy = try store.duplicate(id)
            reload(select: copy.id)
            resume(copy.id)
        } catch { present(error) }
    }

    private func layoutProject(of id: UUID) throws -> (name: String, project: CollageProject) {
        guard let store else { throw CocoaError(.fileNoSuchFile) }
        let draft = try store.load(id).draft
        return (draft.info.name, draft.project ?? CollageProject(state: draft.state))
    }

    /// 只要这个排版：照片变成空相框，在新项目里打开，不进模板库。
    @objc private func useLayout(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        do {
            let layout = try layoutProject(of: id)
            if CollageWindowController.shared.newProject(layoutOf: layout.project, name: layout.name) { window?.orderOut(nil) }
        } catch { present(error) }
    }

    @objc private func saveAsTemplate(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let window, let library = CollageTemplateStore.shared else { return }
        do {
            let layout = try layoutProject(of: id)
            let build = CollageTemplateMaker.make(from: layout.project)
            guard build.frameCount > 0 else { throw CollageTemplateIssue.noFrames }
            CollageTemplatePrompts.askName(in: window, title: L10n.t("tpl.save.title", "存为我的模板"),
                                           message: L10n.f("tpl.save.info", "只保存版式（%d 个相框），不包含你的照片。", build.frameCount),
                                           initial: L10n.f("tpl.save.defaultName", "%@ 版式", layout.name),
                                           button: L10n.t("tpl.save.button", "保存")) { [weak self] name in
                do {
                    let info = try library.add(build, name: name)
                    CollageWindowController.shared.showToast(L10n.f("tpl.saved", "已存为模板「%@」（%d 个相框）", info.name, info.frameCount))
                } catch { self?.present(error) }
            }
        } catch { present(error) }
    }

    /// 删除草稿：不弹确认，移进「最近删除」，提示条上可以立刻撤销。
    @objc private func deleteDraft(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        trashDraft(id)
    }

    func trashDraft(_ id: UUID) {
        guard let store, let row = rows.first(where: { $0.info.id == id }) else { return }
        let name = row.info.name
        do {
            try store.trash(id)
            if id == CollageWindowController.activeDraftID { CollageWindowController.shared.didDeleteDraft(id) }
            reload()
            toast.show(L10n.f("trash.draft.deleted", "已删除草稿「%@」", name)) { [weak self] in
                guard let self, let store = self.store else { return }
                do { try store.restore(id); self.reload(select: id) } catch { self.present(error) }
            }
        } catch { present(error) }
    }

    // MARK: 最近删除

    @objc private func toggleTrash() {
        showingTrash.toggle()
        toast.hide()
        reload()
        if !rows.isEmpty { table.scrollRowToVisible(0) }
    }

    @objc private func restoreRow(_ sender: NSButton) {
        guard let id = (sender.superview as? CollageDraftCell)?.id else { return }
        restoreDraft(id)
    }

    func restoreDraft(_ id: UUID) {
        guard let store else { return }
        do {
            try store.restore(id)
            reload()
            toast.show(L10n.t("trash.draft.restored", "已恢复草稿，回到「最近在拼」"), action: nil)
        } catch { present(error) }
    }

    @objc private func purgeRow(_ sender: NSButton) {
        guard let id = (sender.superview as? CollageDraftCell)?.id, let window,
              let row = rows.first(where: { $0.info.id == id }) else { return }
        confirmPermanent(window: window, message: L10n.f("trash.deleteNow.confirm", "立即删除「%@」？", row.info.name),
                         info: L10n.t("trash.deleteNow.info", "删除后无法恢复。原照片和导出的图片不受影响。"),
                         action: L10n.t("trash.deleteNow", "立即删除")) { [weak self] in self?.purgeDraft(id) }
    }

    func purgeDraft(_ id: UUID) {
        store?.purgeTrashed(id)
        reload()
    }

    @objc private func clearTrashClicked() {
        guard let window, !rows.isEmpty else { return }
        confirmPermanent(window: window, message: L10n.t("trash.clear.confirm", "清空最近删除？"),
                         info: L10n.f("trash.clear.info", "里面的 %d 项将被永久删除，无法恢复。原照片和导出的图片不受影响。", rows.count),
                         action: L10n.t("trash.clear", "清空最近删除")) { [weak self] in self?.clearTrash() }
    }

    func clearTrash() {
        store?.clearTrash()
        reload()
    }

    private func confirmPermanent(window: NSWindow, message: String, info: String, action: String, run: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        let go = alert.addButton(withTitle: action)
        go.hasDestructiveAction = true
        go.keyEquivalent = ""
        alert.addButton(withTitle: L10n.t("alert.cancel", "取消")).keyEquivalent = "\r"
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { run() }
        }
    }

    /// 自测用。
    func debugSetTrash(_ on: Bool) {
        guard showingTrash != on else { reload(); return }
        toggleTrash()
    }
    func debugReload() { reload() }
}

final class CollageDraftCell: NSTableCellView {
    var id: UUID?
    let preview = NSImageView()
    let name = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "")
    let resume = NSButton()
    let more = NSButton()
    /// 「最近删除」里的「立即删除」。
    let purge = NSButton()
    private var nameTrailingNormal: NSLayoutConstraint!
    private var nameTrailingTrash: NSLayoutConstraint!
    var trashMode = false {
        didSet {
            purge.isHidden = !trashMode
            more.isHidden = trashMode
            nameTrailingNormal.isActive = !trashMode
            nameTrailingTrash.isActive = trashMode
        }
    }

    init() {
        super.init(frame: .zero)
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.wantsLayer = true
        preview.layer?.backgroundColor = NSColor(white: 0.09, alpha: 0.65).cgColor
        preview.layer?.cornerRadius = 6
        preview.layer?.masksToBounds = true
        name.font = .systemFont(ofSize: 14, weight: .semibold)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        for field in [name, detail] {
            field.lineBreakMode = .byTruncatingTail
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        resume.bezelStyle = .rounded
        resume.setContentHuggingPriority(.required, for: .horizontal)
        resume.setContentCompressionResistancePriority(.required, for: .horizontal)
        more.isBordered = false
        more.toolTip = L10n.t("draft.actions", "草稿操作")
        more.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: L10n.t("draft.actions", "草稿操作"))
        more.imagePosition = .imageOnly
        purge.bezelStyle = .rounded
        purge.title = L10n.t("trash.deleteNow", "立即删除")
        purge.setContentHuggingPriority(.required, for: .horizontal)
        purge.setContentCompressionResistancePriority(.required, for: .horizontal)
        purge.isHidden = true
        for child in [preview, name, detail, resume, more, purge] as [NSView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            addSubview(child)
        }
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalToConstant: 116), preview.heightAnchor.constraint(equalToConstant: 84),
            preview.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            preview.centerYAnchor.constraint(equalTo: centerYAnchor),
            name.leadingAnchor.constraint(equalTo: preview.trailingAnchor, constant: 16),
            name.bottomAnchor.constraint(equalTo: centerYAnchor, constant: -2),
            detail.leadingAnchor.constraint(equalTo: name.leadingAnchor), detail.trailingAnchor.constraint(equalTo: name.trailingAnchor),
            detail.topAnchor.constraint(equalTo: centerYAnchor, constant: 4),
            resume.centerYAnchor.constraint(equalTo: centerYAnchor),
            resume.trailingAnchor.constraint(equalTo: more.leadingAnchor, constant: -10),
            more.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            more.centerYAnchor.constraint(equalTo: centerYAnchor),
            more.widthAnchor.constraint(equalToConstant: 24), more.heightAnchor.constraint(equalToConstant: 26),
            purge.centerYAnchor.constraint(equalTo: centerYAnchor),
            purge.trailingAnchor.constraint(equalTo: resume.leadingAnchor, constant: -8)
        ])
        nameTrailingNormal = name.trailingAnchor.constraint(equalTo: resume.leadingAnchor, constant: -14)
        nameTrailingTrash = name.trailingAnchor.constraint(equalTo: purge.leadingAnchor, constant: -14)
        nameTrailingNormal.isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
}
