import AppKit

/// 一个范围是一份打开面板时的快照。大目录只在选中相应范围时才展开 URL、统计格式。
struct FolderExportScope {
    enum Kind { case current, selection, filtered, folder }

    let kind: Kind
    let count: Int
    let files: () -> [URL]

    var title: String {
        switch kind {
        case .current:
            let names = files().map(\.lastPathComponent).joined(separator: " + ")
            return L10n.f("exp.scope.current", "当前照片 · %@", names)
        case .selection:
            return L10n.f("exp.scope.selection", "选中的照片（%@ 张）", ExportFiles.number(count))
        case .filtered:
            return L10n.f("exp.scope.filtered", "当前筛选结果（%@ 张）", ExportFiles.number(count))
        case .folder:
            return L10n.f("exp.scope.folder", "整个文件夹（%@ 张）", ExportFiles.number(count))
        }
    }

    static func current(_ files: [URL]) -> Self {
        Self(kind: .current, count: 1, files: { files })
    }

    static func initial(in scopes: [Self], preferred: Kind? = nil) -> Self? {
        let kind = preferred ?? (scopes.contains { $0.kind == .selection } ? .selection : .current)
        // 不可用的范围绝不自动放大到筛选结果或整个目录。
        return scopes.first { $0.kind == kind && $0.count > 0 }
    }
}

extension ViewerViewController {
    func folderExportScopes() -> [FolderExportScope] {
        guard let current = folder.current?.url else { return [] }
        var scopes = [FolderExportScope.current([current] + folder.hiddenPartners(of: current))]
        let picked = stripPicked
        if !picked.isEmpty {
            let files = folder.withHiddenPartners(picked)
            scopes.append(FolderExportScope(kind: .selection, count: picked.count) { files })
        }
        if folder.filter != nil {
            let visible = folder.items, hidden = folder.hidden
            scopes.append(FolderExportScope(kind: .filtered, count: visible.count) {
                FolderModel.withHiddenPartners(visible.map(\.url), hidden: hidden)
            })
        }
        if !folder.isPartial {
            let all = folder.allItems
            scopes.append(FolderExportScope(kind: .folder, count: folder.totalCount) { all.map(\.url) })
        }
        return scopes
    }
}

/// 只在成功传输后记录，和「最近打开」共用隐私开关，但不混入源目录列表。
enum ExportDestinations {
    static let key = "exportFolder.recentDestinations"
    static var recent: [URL] {
        guard Recents.enabled else { return [] }
        return (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap {
            $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil
        }
    }

    static func note(_ url: URL) {
        guard Recents.enabled else { return }
        let path = url.cleanFileURL.path
        let others = recent.map(\.path).filter { $0 != path }
        UserDefaults.standard.set([path] + others.prefix(4), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

/// 两个窗口共用选目录和执行前确认。快捷复制/移动只用当前选区，不沿用面板的格式或移动设置。
enum FolderExport {
    static func panel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        return panel
    }

    static func configure(_ panel: NSOpenPanel, accessory: ExportFilesAccessory) {
        panel.accessoryView = accessory.view
        panel.delegate = accessory
        panel.isAccessoryViewDisclosed = true
        accessory.onChange = { [weak panel, weak accessory] in
            guard let panel, let accessory else { return }
            panel.message = accessory.scope?.title
            panel.prompt = prompt(move: accessory.isMove)
        }
        accessory.onChange?()
    }

    static func prompt(move: Bool) -> String {
        move ? L10n.t("exp.to.moveHere", "移动到这里") : L10n.t("exp.to.copyHere", "复制到这里")
    }

    struct Request {
        let target: URL
        let move: Bool
        let plan: ExportFiles.Plan
        let photoCount: Int

        init(target: URL, move: Bool, files: [URL], count: Int, choice: ExportFileChoice) {
            self.target = target
            self.move = move
            plan = ExportFiles.plan(files, choice)
            photoCount = choice.mode == .all ? count : plan.photos
        }

        var needsConfirmation: Bool { move && photoCount > 1 }

        func validationError(allowNewDirectory: Bool) -> String? {
            guard let first = plan.files.first else {
                return L10n.t("exp.files.none", "没有可导出的文件，请至少勾选一种格式")
            }
            let source = first.deletingLastPathComponent()
            if source.cleanFileURL.path == target.cleanFileURL.path ||
                source.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path {
                return L10n.t("msg.exportSameFolder", "目标就是当前文件夹，换一个文件夹")
            }
            // 外置盘离线、文件夹改名或无权限时，不在旧路径上重建目录。
            if !allowNewDirectory {
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory),
                      isDirectory.boolValue, FileManager.default.isWritableFile(atPath: target.path) else {
                    return L10n.t("exp.to.unavailable", "目标文件夹不可用或无法写入，请重新选择文件夹。")
                }
            }
            return nil
        }

        /// 进度、完成提示和确认框按同一批照片计数。合并显示的 JPG + RAW 算一张。
        func run(in window: NSWindow?, isDebug: Bool, setProcessing: @escaping (Bool) -> Void,
                 flash: @escaping (String) -> Void, didMove: @escaping (Set<URL>) -> Void) {
            if let error = validationError(allowNewDirectory: isDebug) {
                flash(error)
                return
            }
            let files = plan.files
            TransferProgressUI.run(
                total: photoCount, initialFile: files.first?.lastPathComponent, kind: move ? .move : .copy,
                in: window, skipDoneAlert: isDebug, setProcessing: setProcessing,
                work: { isCancelled, report in
                    ViewerViewController.transferBatch(files, to: target, move: move, createTarget: isDebug,
                        isCancelled: isCancelled, progress: { done, name in
                            report(done * photoCount / files.count, name)
                        }, include: plan.include)
                },
                finish: { result, sheetShown in
                    if !isDebug, !result.done.isEmpty { ExportDestinations.note(target) }
                    let count = result.done.count == files.count ? photoCount : Trash.photoCount(in: result.done)
                    let base = move ? L10n.f("msg.exportedMove", "已移动 %1$d 张到「%2$@」", count, target.lastPathComponent)
                                    : L10n.f("msg.exportedCopy", "已复制 %1$d 张到「%2$@」", count, target.lastPathComponent)
                    var message = Trash.appendingTypes(base, files: result.files, photoCount: count)
                    if result.failed > 0 { message += " · " + L10n.f("msg.batchFailed", "%d 个文件没能处理", result.failed) }
                    if plan.skipped > 0 { message += " · " + L10n.f("exp.files.skippedSummary", "跳过 %d 张（没有选中的文件类型）", plan.skipped) }
                    if move, !result.done.isEmpty { didMove(result.done) }
                    if !sheetShown || isDebug || BatchExportUI.debugSkipDoneAlert { flash(message) }
                    let title = result.cancelled ? L10n.t("exp.batch.cancelledTitle", "导出已取消") : L10n.t("exp.batch.doneTitle", "导出完成")
                    return (title, message, result.outputs.first)
                }
            )
        }

        func moveAlert() -> NSAlert {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.f("exp.move.confirm", "确定移动 %@ 张照片吗？", ExportFiles.number(photoCount))
            alert.informativeText = L10n.f("exp.move.warning", "照片将从原文件夹移至「%@」。", target.lastPathComponent)
            let path = NSTextField(labelWithString: (target.path as NSString).abbreviatingWithTildeInPath)
            path.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            path.lineBreakMode = .byTruncatingMiddle
            path.textColor = .secondaryLabelColor
            path.toolTip = target.path
            path.isSelectable = true
            path.setFrameSize(NSSize(width: 328, height: 18))
            alert.accessoryView = path
            alert.addButton(withTitle: L10n.t("alert.cancel", "取消"))
            let confirm = alert.addButton(withTitle: L10n.t("exp.move.action", "确认移动"))
            confirm.hasDestructiveAction = true
            return alert
        }
    }

    static func present(scopes: [FolderExportScope], preferred: FolderExportScope.Kind? = nil,
                        in window: NSWindow, debugTarget: URL? = nil, moves: Bool,
                        perform: @escaping (Request) -> Void) {
        guard let initial = FolderExportScope.initial(in: scopes, preferred: preferred) else { return }
        if let debugTarget {
            perform(Request(target: debugTarget, move: moves, files: initial.files(), count: initial.count, choice: .saved))
            return
        }
        let panel = panel()
        let acc = ExportFilesAccessory(files: initial.files(), moves: moves, scopes: scopes, initial: initial.kind)
        configure(panel, accessory: acc)
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let target = panel.url else { return }
            submit(acc, to: target, in: window, perform: perform)
        }
    }

    static func submit(_ acc: ExportFilesAccessory, to target: URL, in window: NSWindow,
                       perform: @escaping (Request) -> Void) {
        guard let scope = acc.scope else { return }
        let request = Request(target: target, move: acc.isMove, files: acc.files, count: scope.count, choice: acc.choice)
        performAfterConfirmation(request, in: window) {
            acc.commit()
            ViewerViewController.exportFolderMoves = request.move
            perform(request)
        }
    }

    static func performAfterConfirmation(_ request: Request, in window: NSWindow, perform: @escaping () -> Void) {
        guard request.needsConfirmation else { perform(); return }
        request.moveAlert().beginSheetModal(for: window) { response in
            if response == .alertSecondButtonReturn { perform() }
        }
    }
}

/// 右键菜单在建窗口时创建，子菜单则在展开时读取最新目标和选区。
final class PhotoTransferMenu: NSMenu {
    var move = false
}

extension ViewerViewController {
    func addTransferMenus(to menu: NSMenu) {
        for move in [false, true] {
            let title = move ? L10n.t("exp.to.move", "移动到文件夹…") : L10n.t("exp.to.copy", "复制到文件夹…")
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let sub = PhotoTransferMenu(title: title)
            sub.move = move
            sub.delegate = self
            item.submenu = sub
            menu.addItem(item)
        }
    }

    func populateTransferMenu(_ menu: PhotoTransferMenu) {
        menu.removeAllItems()
        guard let current = folder.current?.url else { return }
        func add(_ title: String, destination: URL? = nil) {
            let item = NSMenuItem(title: title, action: #selector(transferPhotos(_:)), keyEquivalent: "")
            item.target = self
            item.tag = menu.move ? 1 : 0
            item.representedObject = destination
            item.toolTip = destination?.path
            menu.addItem(item)
        }
        let count = stripPicked.count
        let summary = count > 1
            ? L10n.f("exp.scope.selection", "选中的照片（%@ 张）", ExportFiles.number(count))
            : FolderExportScope.current([current] + folder.hiddenPartners(of: current)).title
        let heading = NSMenuItem(title: summary, action: nil, keyEquivalent: "")
        heading.isEnabled = false
        menu.addItem(heading)
        add(L10n.t("exp.to.choose", "选择文件夹…"))
        let source = current.deletingLastPathComponent().cleanFileURL.path
        let recent = ExportDestinations.recent.filter { $0.path != source }
        guard !recent.isEmpty else { return }
        menu.addItem(.separator())
        let label = NSMenuItem(title: L10n.t("exp.to.recent", "最近使用的目标文件夹"), action: nil, keyEquivalent: "")
        label.isEnabled = false
        menu.addItem(label)
        for url in recent {
            let name = url.lastPathComponent
            let duplicate = recent.contains { $0 != url && $0.lastPathComponent == name }
            add(duplicate ? url.path : name, destination: url)
        }
        menu.addItem(.separator())
        let clear = NSMenuItem(title: L10n.t("menu.clearRecent", "清除菜单"), action: #selector(clearTransferDestinations(_:)), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)
    }

    @objc private func clearTransferDestinations(_ sender: Any?) { ExportDestinations.clear() }

    @objc func transferPhotos(_ sender: NSMenuItem) {
        guard cleanup == nil, !isProcessing, let window = view.window,
              let scope = FolderExportScope.initial(in: folderExportScopes()) else { return }
        let move = sender.tag == 1
        func send(to target: URL) {
            let request = FolderExport.Request(target: target, move: move, files: scope.files(), count: scope.count,
                                               choice: ExportFileChoice())
            FolderExport.performAfterConfirmation(request, in: window) { [weak self] in
                self?.runFolderExport(request)
            }
        }
        if let target = sender.representedObject as? URL {
            send(to: target)
        } else {
            let panel = FolderExport.panel()
            panel.prompt = FolderExport.prompt(move: move)
            panel.message = scope.title
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let target = panel.url { send(to: target) }
            }
        }
    }
}
