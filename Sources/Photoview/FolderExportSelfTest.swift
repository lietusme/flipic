import AppKit

/// --exportscopetest <输出目录>。只处理本次新建的照片，实际打开面板、点击菜单、取消/确认移动，再对照磁盘。
@MainActor enum FolderExportSelfTest {
    static func run(_ viewer: ViewerViewController, root: URL) async {
        let fm = FileManager.default
        let defaults = UserDefaults.standard
        let keys = ["showRecents", ExportDestinations.key, "exportFolderMoves",
                    "exportFiles.mode", "exportFiles.excluded", "exportFiles.withXmp"]
        let saved = keys.map { defaults.object(forKey: $0) }
        var checks = 0, failures = 0
        func check(_ ok: Bool, _ name: String) {
            checks += 1
            if !ok { failures += 1 }
            NSLog("SCOPE %@ %@", ok ? "PASS" : "FAIL", name)
        }
        func wait(_ ms: Int) async { try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000) }
        func settle() async {
            for _ in 0..<200 {
                await wait(40)
                if !viewer.isProcessing && viewer.view.window?.attachedSheet == nil { return }
            }
            check(false, "transfer timed out")
        }
        func shot(_ window: NSWindow, _ file: String) {
            let url = root.appendingPathComponent(file + ".png")
            if let image = CGWindowListCreateImage(.null, [.optionIncludingWindow], CGWindowID(window.windowNumber),
                                                   [.bestResolution, .boundsIgnoreFraming]),
               let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, image, nil)
                CGImageDestinationFinalize(dest)
            }
        }
        func checkLayout(_ accessory: ExportFilesAccessory, _ name: String) {
            let v = accessory.view
            v.layoutSubtreeIfNeeded()
            let size = v.fittingSize
            check(v.window != nil && v.visibleRect.width >= size.width - 1 && v.visibleRect.height >= size.height - 1,
                  "native layout \(name) visible=\(v.visibleRect.size) required=\(size)")
        }
        func list(_ dir: URL) -> Set<String> {
            Set(((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") })
        }
        func buttons(_ v: NSView) -> [NSButton] {
            if let b = v as? NSButton { return [b] }
            return v.subviews.flatMap(buttons)
        }

        let work = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let src = work.appendingPathComponent("Photos", isDirectory: true)
        let copy = work.appendingPathComponent("Favorites", isDirectory: true)
        let move = work.appendingPathComponent("Review", isDirectory: true)
        let more = work.appendingPathComponent("Selection", isDirectory: true)
        let quick = work.appendingPathComponent("Quick", isDirectory: true)
        let first = "DSC_5467.JPG", second = "DSC_5468.JPG", third = "DSC_5469.JPG"
        let rawName = "DSC_5469.CR3", xmpName = "DSC_5469.xmp"
        let raw = src.appendingPathComponent(rawName)
        do {
            for url in [src, copy, move, more, quick] { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
            let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 48, pixelsHigh: 32, bitsPerSample: 8,
                                         samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            let data = image.representation(using: .jpeg, properties: [:])!
            for n in 5467..<(5467 + 316) { try data.write(to: src.appendingPathComponent("DSC_\(n).JPG")) }
            try Data("raw".utf8).write(to: raw)
            try Data("xmp".utf8).write(to: src.appendingPathComponent(xmpName))
        } catch { NSLog("SCOPE fixture error %@", error.localizedDescription); exit(2) }

        Recents.enabled = true
        ExportDestinations.clear()
        BatchExportUI.debugSkipDoneAlert = true
        ExportFileChoice.saved = ExportFileChoice()
        ViewerViewController.exportFolderMoves = false
        guard let window = viewer.view.window else { exit(2) }
        let folder = viewer.folder
        guard folder.open(url: src.appendingPathComponent(first)), folder.allItems.count == 317,
              folder.allItems.allSatisfy({ $0.url.deletingLastPathComponent().path == src.path }) else { exit(2) }
        folder.setHidden([raw])
        viewer.filterDidChange()
        await wait(220)
        let originals = list(src)
        func index(_ name: String) -> Int { folder.items.firstIndex { $0.url.lastPathComponent == name } ?? -1 }
        func click(_ name: String, _ flags: NSEvent.ModifierFlags = []) { viewer.filmstripClicked(index(name), flags) }
        click(first)
        let initial = viewer.folderExportScopes()
        check(folder.count == 316 && initial.map(\.kind) == [.current, .folder], "316 visible, no phantom selection/filter")
        check(FolderExportScope.initial(in: initial)?.files().map(\.lastPathComponent) == [first], "single defaults to DSC_5467.JPG")
        check(FolderExportScope.initial(in: initial, preferred: .filtered) == nil, "no fallback to folder for missing filter")
        viewer.debugExportTarget = copy
        viewer.exportToFolder(nil)
        await settle()
        viewer.debugExportTarget = nil
        check(list(copy) == [first] && list(src) == originals, "normal export copies one out of 316")
        let sourceBytes = try? Data(contentsOf: src.appendingPathComponent(first))
        check(sourceBytes != nil && sourceBytes == (try? Data(contentsOf: copy.appendingPathComponent(first))), "original bytes preserved")

        for name in [first, second, third] where index(name) >= 0 { folder.setMarked(true, url: folder.items[index(name)].url) }
        check(folder.setMarkedOnly(true), "filter enabled")
        viewer.filterDidChange()
        click(first)
        check(FolderExportScope.initial(in: viewer.folderExportScopes())?.kind == .current, "filter does not enlarge default")
        click(second, .command)
        let scopes = viewer.folderExportScopes()
        check(scopes.map(\.kind) == [.current, .selection, .filtered, .folder] && scopes.map(\.count) == [1, 2, 3, 316],
              "all four scopes and counts")
        check(FolderExportScope.initial(in: scopes)?.kind == .selection, "multi defaults to selection")
        let sample = scopes.first { $0.kind == .selection }
        let acc = ExportFilesAccessory(files: sample?.files() ?? [], moves: false, scopes: scopes, initial: .selection)
        let panel = FolderExport.panel()
        panel.directoryURL = more
        FolderExport.configure(panel, accessory: acc)
        func pick(_ kind: FolderExportScope.Kind) {
            guard let i = scopes.firstIndex(where: { $0.kind == kind }) else { check(false, "missing scope"); return }
            acc.scopePicker.selectItem(at: i)
            acc.scopePicker.sendAction(acc.scopePicker.action, to: acc.scopePicker.target)
            check(acc.scope?.kind == kind && panel.message == scopes[i].title, "scope updates panel \(kind)")
        }
        check(Set(acc.plan.files.map(\.lastPathComponent)) == [first, second], "selection is exact")
        pick(.current)
        check(acc.files == [folder.current?.url].compactMap { $0 }, "current while multi selected")
        acc.debugSetMode(.raw)
        check(acc.isEmptySelection, "no RAW on current, no fallback")
        do {
            try acc.panel(panel, validate: more)
            check(false, "no RAW must block export")
        } catch {
            check(error.localizedDescription == L10n.t("exp.files.unavailable", ""), "missing RAW shows a useful localized error")
        }
        pick(.filtered)
        check(acc.plan.files == [raw] && acc.plan.skipped == 2, "filter recomputes formats and skipped")
        pick(.folder)
        check(acc.files.count == 317 && Set(acc.files).count == 317 && acc.plan.skipped == 315, "folder includes hidden pair once")
        acc.debugSetMode(.all)
        pick(.current)
        var closed = false
        panel.beginSheetModal(for: window) { _ in closed = true }
        await wait(750)
        check(window.attachedSheet != nil && panel.isAccessoryViewDisclosed, "native directory sheet shown with scope")
        checkLayout(acc, "current")
        pick(.filtered)
        acc.debugSetMode(.raw)
        let moveButton = buttons(acc.view).first { $0.title == L10n.t("exp.f.move", "") }
        moveButton?.performClick(nil)
        await wait(450)
        check(acc.isMove && panel.prompt == FolderExport.prompt(move: true), "Move Here follows radio button")
        checkLayout(acc, "filtered-raw")
        panel.cancel(nil)
        await wait(380)
        check(closed && list(more).isEmpty && !ViewerViewController.exportFolderMoves, "cancel does not save or write")
        // 系统选目录窗口由另一进程绘制，不能通过 NSSavePanel.ok(_:) 提交。
        // 操作实际面板后，传入测试目标走正式的提交回调。控件另在本进程窗口里截图。
        viewer.exportToFolder(nil)
        await wait(550)
        if let chooser = window.attachedSheet as? NSOpenPanel, let controls = chooser.delegate as? ExportFilesAccessory {
            check(controls.scope?.kind == .selection && !controls.isMove, "real export panel starts with selection")
            let i = scopes.firstIndex { $0.kind == .filtered } ?? -1
            controls.scopePicker.selectItem(at: i)
            controls.scopePicker.sendAction(controls.scopePicker.action, to: controls.scopePicker.target)
            await wait(150)
            chooser.cancel(nil)
            await wait(350)
            FolderExport.submit(controls, to: more, in: window) { viewer.runFolderExport($0) }
            await settle()
            check(list(more) == [first, second, third, rawName, xmpName] && list(src) == originals, "panel submits exactly filtered result")
        } else { check(false, "missing real export sheet"); (window.attachedSheet as? NSOpenPanel)?.cancel(nil) }
        for kind in [FolderExportScope.Kind.current, .selection, .filtered] {
            let options = kind == .current ? initial : scopes
            guard let scope = options.first(where: { $0.kind == kind }) else { continue }
            let sample = ExportFilesAccessory(files: scope.files(), moves: kind == .filtered, scopes: options, initial: kind)
            if kind == .filtered { sample.debugSetMode(.raw) }
            let v = sample.view, size = sample.view.fittingSize
            v.setFrameSize(size)
            v.frame.origin = .zero
            ExportFilesSelfTest.snapshot(v, size: size, to: root.appendingPathComponent("\(kind).png"))
        }
        // 手动切到整夹并选择移动，取消后再次打开应恢复默认选区和原操作方式。
        pick(.folder)
        acc.debugSetMode(.all)
        let beforeCancel = ExportDestinations.recent
        FolderExport.submit(acc, to: move, in: window) { _ in check(false, "cancel must not submit") }
        await wait(380)
        if let content = window.attachedSheet?.contentView {
            let cancel = buttons(content).first { $0.title == L10n.t("alert.cancel", "") }
            check(cancel != nil, "whole-folder move requires confirmation")
            cancel?.performClick(nil)
        } else { check(false, "missing whole-folder confirmation") }
        await settle()
        check(!ViewerViewController.exportFolderMoves && ExportDestinations.recent == beforeCancel &&
              list(src) == originals && list(move).isEmpty, "cancelled folder move leaves settings and files alone")
        check(scopes.last?.files().count == 317 && folder.setMarkedOnly(false), "restore photos")
        viewer.filterDidChange()
        check(scopes.first { $0.kind == .filtered }?.files().count == 4, "scopes use original snapshot")

        #if FLIPIC_PRO
        let wb = WorkbenchViewController()
        _ = wb.view
        wb.photos = folder.items.map { item in
            var p = WorkbenchPhoto(url: item.url, marked: item.marked, rating: nil)
            p.hidden = folder.hiddenPartners(of: item.url)
            return p
        }
        wb.refilter()
        wb.select(cell: index(first))
        check(FolderExportScope.initial(in: wb.folderExportScopes())?.files().first?.lastPathComponent == first,
              "workbench defaults to one")
        var filter = WorkbenchFilter()
        filter.markedOnly = true
        wb.setFilter(filter)
        wb.gridSelected([0, 1], focus: 1)
        let options = wb.folderExportScopes()
        check(options.map(\.count) == [1, 2, 3, 316] && options.map { $0.files().count } == [1, 2, 4, 317],
              "workbench same scopes, hidden partner once")
        #endif

        let menus = viewer.imageView.menu?.items.compactMap { $0.submenu as? PhotoTransferMenu } ?? []
        guard let copyMenu = menus.first(where: { !$0.move }), let moveMenu = menus.first(where: { $0.move }) else {
            NSLog("SCOPE FAIL no transfer menus"); exit(2)
        }
        func entry(_ menu: PhotoTransferMenu, _ dest: URL) -> NSMenuItem? {
            viewer.menuNeedsUpdate(menu)
            return menu.items.first { ($0.representedObject as? URL)?.path == dest.path }
        }
        func send(_ menu: PhotoTransferMenu, _ dest: URL) {
            guard let item = entry(menu, dest), viewer.validateMenuItem(item) else { check(false, "no menu entry"); return }
            _ = NSApp.sendAction(item.action!, to: item.target, from: item)
        }
        for i in 1...6 { ExportDestinations.note(work.appendingPathComponent("dest\(i)", isDirectory: true)) }
        check(ExportDestinations.recent.count == 5, "recent destinations capped")
        ExportDestinations.clear()
        for d in [copy, quick, move, move] { ExportDestinations.note(d) }
        check(ExportDestinations.recent == [move, quick, copy], "recent destination order and deduplication")
        Recents.enabled = false
        ExportDestinations.note(src)
        check(entry(copyMenu, copy) == nil && ExportDestinations.recent.isEmpty, "privacy setting hides recent destinations")
        Recents.enabled = true
        check(ExportDestinations.recent.first == move, "privacy setting stops recording")
        ExportFileChoice.saved = ExportFileChoice(mode: .raw)
        ViewerViewController.exportFolderMoves = true
        click(second)
        send(copyMenu, quick)
        await settle()
        check(list(quick) == [second] && list(src) == originals, "quick copy ignores last move and RAW settings")
        check(ExportDestinations.recent.first == quick, "success updates history")
        send(copyMenu, quick)
        await settle()
        check(list(quick) == [second, "DSC_5468 2.JPG"], "quick copy does not overwrite")
        let missing = work.appendingPathComponent("missing", isDirectory: true)
        ExportDestinations.note(missing)
        send(moveMenu, missing)
        await settle()
        check(!fm.fileExists(atPath: missing.path) && list(src) == originals, "stale destination never recreated, source intact")
        let alias = work.appendingPathComponent("alias", isDirectory: true)
        try? fm.createSymbolicLink(at: alias, withDestinationURL: src)
        let same = FolderExport.Request(target: alias, move: true, files: [src.appendingPathComponent(first)],
                                        count: 1, choice: .init())
        check(same.validationError(allowNewDirectory: false) != nil, "block source via symlink")
        let narrowed = FolderExport.Request(target: move, move: true, files: scopes.last?.files() ?? [],
                                            count: 316, choice: .init(mode: .raw))
        check(narrowed.photoCount == 1 && !narrowed.needsConfirmation, "count after RAW filter")
        click(first)
        click(second, .command)
        _ = viewer.filmstripContextMenu(for: index(first))
        check(viewer.stripPicked.count == 2, "right click inside selection preserves both")
        send(moveMenu, move)
        await wait(410)
        check(window.attachedSheet != nil && list(move).isEmpty && list(src) == originals, "batch waits for confirmation")
        if let sheet = window.attachedSheet {
            shot(sheet, "confirm")
            let cancel = sheet.contentView.flatMap { buttons($0).first { $0.title == L10n.t("alert.cancel", "") } }
            check(cancel != nil, "cancel button present")
            cancel?.performClick(nil)
        }
        await settle()
        check(list(src) == originals && list(move).isEmpty && ExportDestinations.recent.first == missing,
              "cancelled batch changes neither files nor history")
        send(moveMenu, move)
        await wait(400)
        if let sheet = window.attachedSheet, let content = sheet.contentView {
            buttons(content).first { $0.title == L10n.t("exp.move.action", "") }?.performClick(nil)
        }
        await settle()
        check(list(move) == [first, second] && list(src) == originals.subtracting([first, second]), "confirmed batch moves only selection")
        check(folder.count == 314 && ExportDestinations.recent.first == move, "list and history update on move")
        click("DSC_5470.JPG")
        click("DSC_5471.JPG", .command)
        _ = viewer.filmstripContextMenu(for: index(third))
        check(viewer.stripPicked.isEmpty && folder.current?.url.lastPathComponent == third, "right click outside selection targets one")
        send(moveMenu, move)
        await settle()
        check(list(move) == [first, second, third, rawName, xmpName] && folder.count == 313,
              "quick move single merged JPG+RAW and XMP, viewer advances")
        check(list(src) == originals.subtracting(list(move)), "all unrelated files remain")
        viewer.menuNeedsUpdate(moveMenu)
        if let clear = moveMenu.items.last, let action = clear.action { _ = NSApp.sendAction(action, to: clear.target, from: clear) }
        check(ExportDestinations.recent.isEmpty, "clear history")
        for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
        BatchExportUI.debugSkipDoneAlert = false
        NSLog("SCOPE summary checks=%d failures=%d", checks, failures)
        exit(failures == 0 ? 0 : 1)
    }
}
