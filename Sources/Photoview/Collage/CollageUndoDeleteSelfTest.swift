import AppKit
import CoreGraphics
import Foundation

/// 删除都能撤销：照片盒（单张、多张、清空）、成品盒（移进 .Trash，30 天后清除）、
/// 草稿与模板（最近删除、恢复、立即删除、提示条撤销），以及自动保存和崩溃恢复不理会最近删除里的草稿。
/// 所有数据都在 outDir 下的临时目录里，不碰用户真实的草稿、模板、成品盒和照片。
extension CollageSelfTest {
    private static func uspin(_ t: TimeInterval = 0.15) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }

    private static func uPNG(_ url: URL, _ color: NSColor, _ size: CGSize = CGSize(width: 120, height: 80)) {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func uImage(_ color: NSColor) -> CGImage? {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 48, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: 64, height: 48).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    private static func allButtons(in view: NSView) -> [NSButton] {
        (view as? NSButton).map { [$0] } ?? [] + view.subviews.flatMap { allButtons(in: $0) }
    }

    private static func findButton(_ view: NSView, id: String) -> NSButton? {
        if let b = view as? NSButton, b.accessibilityIdentifier() == id { return b }
        for sub in view.subviews { if let hit = findButton(sub, id: id) { return hit } }
        return nil
    }

    static func verifyUndoDelete(_ ctrl: CollageWindowController, _ out: URL) {
        guard let window = ctrl.window else { check(false, "UndoDelete: window"); return }
        let fm = FileManager.default
        let lang = (Locale.preferredLanguages.first ?? "xx").replacingOccurrences(of: "-", with: "_")
        let work = out.appendingPathComponent("undodelete-work-\(lang)", isDirectory: true)
        try? fm.removeItem(at: work)
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)
        func T(_ ok: Bool, _ msg: String) { check(ok, "UndoDelete: " + msg) }

        // 测试进程里用户真实的草稿库、模板库不存在。
        T(CollageDraftStore.shared == nil && CollageTemplateStore.shared == nil, "real drafts and templates are never touched in a test run")
        window.setContentSize(NSSize(width: 1320, height: 840))

        // ---------- 1. 照片盒 ----------
        let photosDir = work.appendingPathComponent("photos", isDirectory: true)
        try? fm.createDirectory(at: photosDir, withIntermediateDirectories: true)
        let colors: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple]
        let made: [URL] = colors.enumerated().map { i, c in
            let u = photosDir.appendingPathComponent("p\(i).png")
            uPNG(u, c)
            return u
        }
        let sizesBefore = made.map { (try? fm.attributesOfItem(atPath: $0.path)[.size] as? Int) ?? -1 }
        ctrl.present(photoURLs: Array(made.prefix(4)))
        uspin(0.3)
        ctrl.setPhotoBox(made)
        uspin(0.2)
        let dock = ctrl.trayDock
        T(ctrl.photoBoxURLs == made, "photo box holds six photos")
        T(made.prefix(4).allSatisfy { dock.debugIsUsed($0) } && !dock.debugIsUsed(made[4]) && !dock.debugIsUsed(made[5]),
          "first four photos carry the placed-on-canvas mark")

        // 单张
        ctrl.removeFromPhotoBox([made[2]])
        T(ctrl.photoBoxURLs == made.enumerated().filter { $0.offset != 2 }.map(\.element), "single removal leaves the other five in order")
        T(!ctrl.undoToast.isHidden && ctrl.undoToast.text == L10n.f("collage.toast.removedPhotos", "已从照片盒移除 %d 张", 1)
          && ctrl.undoToast.button.isEnabled && !ctrl.undoToast.button.isHidden, "toast with an Undo button appears")
        T(CollageUndoToastView.duration == 6, "toast stays for 6 seconds")
        T(ctrl.pages.canUndo && ctrl.pages.nextUndoName == L10n.t("collage.undo.removePhoto", "移除照片"), "removal is the next undo step and is named")
        ctrl.performUndo()
        uspin(0.1)
        T(ctrl.photoBoxURLs == made, "undo restores the photo to the same position")
        T(dock.debugIsUsed(made[2]) && made.prefix(4).allSatisfy { dock.debugIsUsed($0) } && !dock.debugIsUsed(made[5]), "undo restores the placed-on-canvas marks")
        ctrl.performRedo()
        T(ctrl.photoBoxURLs.count == 5 && !ctrl.photoBoxURLs.contains(made[2]), "redo removes it again")
        ctrl.performUndo()
        T(ctrl.photoBoxURLs == made, "undo after redo restores again")

        // 多张
        ctrl.removeFromPhotoBox([made[4], made[1]])
        T(ctrl.photoBoxURLs == [made[0], made[2], made[3], made[5]], "removing several selected photos keeps the rest in order")
        T(ctrl.pages.nextUndoName == L10n.t("collage.undo.removePhotos", "移除所选照片"), "multi removal is named")
        ctrl.performUndo()
        T(ctrl.photoBoxURLs == made, "undo restores all selected photos in their original order")

        // 清空，没有确认框，提示条撤销
        window.makeFirstResponder(nil)
        dock.onClearCurrentTab?()
        T(window.attachedSheet == nil && ctrl.photoBoxURLs.isEmpty, "clear photo box needs no confirmation")
        let clearName = L10n.t("collage.undo.clearPhotoBox", "清空照片盒")
        T(ctrl.pages.nextUndoName == clearName, "clear is the next undo step: " + clearName)
        let menuItem = NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        T(ctrl.validateMenuItem(menuItem) && menuItem.title == L10n.f("collage.menu.undoNamed", "撤销「%@」", clearName),
          "Edit menu shows the named undo item: " + menuItem.title)
        T(ctrl.pages.canUndo && ctrl.isUndoButtonEnabled, "toolbar Undo button is enabled after the clear")
        let shotToast = out.appendingPathComponent("undodelete-toast-\(lang).png")
        uspin(0.2)
        snapshotWindow(window, to: shotToast)
        ctrl.undoToast.debugClickUndo()
        uspin(0.1)
        T(ctrl.photoBoxURLs == made && ctrl.undoToast.isHidden, "toast Undo restores the cleared photo box and dismisses itself")
        T(made.prefix(4).allSatisfy { dock.debugIsUsed($0) }, "marks are back after the toast undo")
        ctrl.performRedo()
        T(ctrl.photoBoxURLs.isEmpty, "redo clears again")
        // 时间线次序：清空之后又改了画布，先撤画布，再撤清空
        var edited = ctrl.state
        edited.background = .solid("#112233")
        ctrl.commitState(edited, actionName: "test")
        ctrl.performUndo()
        T(ctrl.photoBoxURLs.isEmpty && ctrl.state.background != .solid("#112233"), "later canvas edit is undone first")
        ctrl.performUndo()
        T(ctrl.photoBoxURLs == made, "then the clear is undone")
        // 过期的提示条不会撤销别的步骤
        ctrl.removeFromPhotoBox([made[0]])
        let staleID = UUID()
        T(!ctrl.pages.undoTray(stepID: staleID) && ctrl.photoBoxURLs.count == 5, "a stale toast id undoes nothing")
        ctrl.performUndo()
        T(made.map { fm.fileExists(atPath: $0.path) }.allSatisfy { $0 }
          && made.map({ (try? fm.attributesOfItem(atPath: $0.path)[.size] as? Int) ?? -2 }) == sizesBefore,
          "photo files are untouched by every photo box deletion")

        // ---------- 2. 成品盒 ----------
        let box = CollageOutputStore.shared
        box.clearAll()
        let e1 = box.save(cgImage: uImage(.systemTeal)!, preferredName: "out1")!
        let e2 = box.save(cgImage: uImage(.systemPink)!, preferredName: "out2")!
        let e3 = box.save(cgImage: uImage(.systemIndigo)!, preferredName: "out3")!
        let order = box.entries.map(\.id)
        T(order == [e3.id, e2.id, e1.id], "three outputs saved")
        ctrl.removeFromOutputBox([e2.id])
        T(box.entries.map(\.id) == [e3.id, e1.id], "one output removed from the box")
        T(!fm.fileExists(atPath: e2.url.path) && fm.fileExists(atPath: box.trashURL.appendingPathComponent(e2.url.lastPathComponent).path)
          && box.trashed.count == 1, "its file moved to .Trash, not erased")
        T(!ctrl.undoToast.isHidden && ctrl.pages.nextUndoName == L10n.t("collage.undo.removeOutput", "移除成品"), "toast and undo step for the output")
        ctrl.performUndo()
        T(box.entries.map(\.id) == order && fm.fileExists(atPath: e2.url.path)
          && !fm.fileExists(atPath: box.trashURL.appendingPathComponent(e2.url.lastPathComponent).path) && box.trashed.isEmpty,
          "undo puts the output back at its position and moves the file back")
        ctrl.performRedo()
        T(box.entries.count == 2 && box.trashed.count == 1, "redo moves it to .Trash again")
        ctrl.performUndo()
        // 清空
        ctrl.removeFromOutputBox(box.entries.map(\.id), clearing: true)
        T(box.entries.isEmpty && window.attachedSheet == nil, "clear output box needs no blocking dialog")
        T([e1, e2, e3].allSatisfy { !fm.fileExists(atPath: $0.url.path) && fm.fileExists(atPath: box.trashURL.appendingPathComponent($0.url.lastPathComponent).path) },
          "all three files are in .Trash after clearing")
        T(ctrl.pages.nextUndoName == L10n.t("collage.undo.clearOutputBox", "清空成品盒"), "clear output box is named in undo")
        ctrl.undoToast.debugClickUndo()
        uspin(0.1)
        T(box.entries.map(\.id) == order && [e1, e2, e3].allSatisfy { fm.fileExists(atPath: $0.url.path) }, "toast undo restores all outputs in order")
        // 画布还在用的成品：原文件留在原地，只在 .Trash 放副本
        var inUse = ctrl.state
        inUse.mode = .freeform
        var item = CollageItem(url: e1.url, frame: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3))
        item.imageAspect = 64.0 / 48.0
        inUse.freeformItems = [item]
        ctrl.commitState(inUse, actionName: "test")
        ctrl.removeFromOutputBox([e1.id])
        T(box.entries.map(\.id) == [e3.id, e2.id] && fm.fileExists(atPath: e1.url.path)
          && fm.fileExists(atPath: box.trashURL.appendingPathComponent(e1.url.lastPathComponent).path),
          "an output still used on the canvas keeps its file in place and gets a copy in .Trash")
        ctrl.performUndo()
        box.purgeUnreferencedDeferred(keepingInUsePaths: [])
        T(box.entries.map(\.id) == order && fm.fileExists(atPath: e1.url.path)
          && !fm.fileExists(atPath: box.trashURL.appendingPathComponent(e1.url.lastPathComponent).path),
          "undo of an in-use output keeps the file and survives the deferred purge")
        ctrl.performUndo()   // 回到画布加入成品之前

        // 30 天清除（注入时钟），重开应用时同样清除
        let boxDir = work.appendingPathComponent("outputs", isDirectory: true)
        let s = CollageOutputStore(directory: boxDir)
        let t0 = Date()
        s.now = { t0 }
        let a = s.save(cgImage: uImage(.systemRed)!, preferredName: "a")!
        let b = s.save(cgImage: uImage(.systemBlue)!, preferredName: "b")!
        T(s.moveToTrash(ids: [a.id, b.id])?.count == 2 && s.entries.isEmpty, "separate store: both outputs moved to .Trash")
        let reopened = CollageOutputStore(directory: boxDir)
        T(reopened.entries.isEmpty && reopened.trashed.count == 2, "reopening keeps them in .Trash and does not re-import them")
        s.now = { t0.addingTimeInterval(29 * 86_400) }
        T(s.purgeExpiredTrash() == 0 && fm.fileExists(atPath: s.trashURL.appendingPathComponent(a.url.lastPathComponent).path), "nothing is purged after 29 days")
        s.now = { t0.addingTimeInterval(31 * 86_400) }
        T(s.purgeExpiredTrash() == 2 && s.trashed.isEmpty && !fm.fileExists(atPath: s.trashURL.appendingPathComponent(a.url.lastPathComponent).path)
          && !fm.fileExists(atPath: s.trashURL.appendingPathComponent(b.url.lastPathComponent).path), "both purged after 31 days")
        T(s.restoreFromTrash(ids: [a.id]).isEmpty, "purged items cannot be restored")
        let oldDir = work.appendingPathComponent("outputs-old", isDirectory: true)
        let o = CollageOutputStore(directory: oldDir)
        o.now = { Date().addingTimeInterval(-40 * 86_400) }
        let old = o.save(cgImage: uImage(.systemGray)!, preferredName: "old")!
        _ = o.moveToTrash(ids: [old.id])
        let launched = CollageOutputStore(directory: oldDir)
        T(launched.trashed.isEmpty && !fm.fileExists(atPath: launched.trashURL.appendingPathComponent(old.url.lastPathComponent).path),
          "launching purges items deleted more than 30 days ago")

        // ---------- 3. 草稿 ----------
        let savedDraftStore = CollageDraftStore.shared
        let savedTemplateStore = CollageTemplateStore.shared
        let draftRoot = work.appendingPathComponent("drafts", isDirectory: true)
        let drafts = CollageDraftStore(root: draftRoot, imports: work.appendingPathComponent("clips", isDirectory: true))
        CollageDraftStore.shared = drafts
        defer {
            CollageDraftStore.shared = savedDraftStore
            CollageTemplateStore.shared = savedTemplateStore
            CollageTemplateLibraryView.showingTrash = false
        }
        func makeDraft(_ name: String) -> UUID {
            let st = CollageDocumentState()
            let info = CollageDraftInfo(id: UUID(), name: name, edited: Date(), mode: st.mode)
            drafts.save(CollageDraft(info: info, state: st, photos: [])) { _ in }
            try? drafts.flush()
            return info.id
        }
        let dA = makeDraft("draft-A"), dB = makeDraft("draft-B")
        let browser = CollageDraftBrowser.shared
        browser.debugSetTrash(false)
        T(browser.rows.count == 2 && drafts.hasInterruptedDraft, "two drafts listed, an unfinished one counts as interrupted")
        browser.trashDraft(dA)
        T(window.attachedSheet == nil && browser.window?.attachedSheet == nil, "deleting a draft asks no confirmation")
        T(!browser.rows.contains { $0.info.id == dA } && browser.rows.count == 1, "draft leaves the list")
        T(fm.fileExists(atPath: draftRoot.appendingPathComponent(".Trash/\(dA.uuidString)/draft.plist").path)
          && !fm.fileExists(atPath: draftRoot.appendingPathComponent(dA.uuidString).path), "draft folder moved into .Trash")
        T(!browser.toast.isHidden && browser.toast.text == L10n.f("trash.draft.deleted", "已删除草稿「%@」", "draft-A"), "toast with Undo after deleting the draft")
        browser.toast.debugClickUndo()
        T(browser.rows.contains { $0.info.id == dA } && drafts.trashedCount == 0 && fm.fileExists(atPath: draftRoot.appendingPathComponent(dA.uuidString + "/draft.plist").path),
          "toast Undo restores the draft")
        browser.trashDraft(dA)
        browser.trashDraft(dB)
        T(browser.rows.isEmpty && drafts.trashedCount == 2, "both drafts in Recently Deleted")
        // 恢复流程与崩溃恢复：最近删除里的草稿不算「上次意外退出」
        T(!drafts.hasInterruptedDraft, "crash recovery ignores drafts in Recently Deleted")
        T((try? drafts.rows(active: nil))?.isEmpty == true, "draft list scan ignores .Trash")
        // 自动保存在删除之后到达，也不能把草稿写回列表
        let ghost = CollageDraftInfo(id: dA, name: "draft-A", edited: Date(), mode: CollageDocumentState().mode)
        drafts.save(CollageDraft(info: ghost, state: CollageDocumentState(), photos: [])) { _ in }
        try? drafts.flush()
        T(!fm.fileExists(atPath: draftRoot.appendingPathComponent(dA.uuidString).path) && !drafts.hasInterruptedDraft
          && ((try? drafts.rows(active: nil))?.isEmpty == true), "a late autosave does not resurrect a deleted draft")
        browser.debugSetTrash(true)
        T(browser.showingTrash && browser.rows.count == 2 && browser.trashButton.title == L10n.t("trash.back", "返回最近在拼"), "Recently Deleted view lists both with a way back")
        let shotDrafts = out.appendingPathComponent("undodelete-draft-trash-\(lang).png")
        if let bw = browser.window {
            bw.setContentSize(NSSize(width: 640, height: 420))
            bw.orderFront(nil)
            uspin(0.4)
            snapshotWindow(bw, to: shotDrafts)
        }
        browser.restoreDraft(dA)
        T(browser.rows.count == 1 && drafts.trashedCount == 1, "Restore moves one draft back")
        browser.purgeDraft(dB)
        T(drafts.trashedCount == 0 && !fm.fileExists(atPath: draftRoot.appendingPathComponent(".Trash/\(dB.uuidString)").path), "Delete Now removes it for good")
        browser.debugSetTrash(false)
        T(browser.rows.contains { $0.info.id == dA } && browser.trashButton.isHidden, "restored draft is back in Recent; the Recently Deleted entry hides when empty")
        // 30 天
        drafts.now = { Date() }
        browser.trashDraft(dA)
        drafts.now = { Date().addingTimeInterval(29 * 86_400) }
        T(drafts.purgeExpiredTrash().isEmpty, "draft kept at 29 days")
        drafts.now = { Date().addingTimeInterval(31 * 86_400) }
        T(drafts.purgeExpiredTrash() == [dA] && drafts.trashedCount == 0, "draft purged after 30 days")
        drafts.now = Date.init
        browser.debugSetTrash(false)

        // ---------- 4. 模板 ----------
        let tplRoot = work.appendingPathComponent("library", isDirectory: true)
        let templates = CollageTemplateStore(root: tplRoot)
        CollageTemplateStore.shared = templates
        ctrl.present(photoURLs: Array(made.prefix(4)))
        uspin(0.3)
        let info1 = try? ctrl.saveCurrentAsTemplate(named: "tpl-one", store: templates)
        let info2 = try? ctrl.saveCurrentAsTemplate(named: "tpl-two", store: templates)
        T(info1 != nil && info2 != nil && templates.rows().count == 2, "two templates saved in the temporary library")
        guard let id1 = info1?.id, let id2 = info2?.id else { return }
        let lib = CollageTemplateLibraryView(width: 212)
        ctrl.deleteTemplate(id1, store: templates)
        T(window.attachedSheet == nil && templates.rows().map(\.info.id) == [id2] && templates.trashedRows().map(\.info.id) == [id1], "template deleted without confirmation and listed in Recently Deleted")
        T(!ctrl.undoToast.isHidden && ctrl.undoToast.text == L10n.f("trash.tpl.deleted", "已删除模板「%@」", "tpl-one"), "toast with Undo after deleting the template")
        ctrl.undoToast.debugClickUndo()
        uspin(0.1)
        T(templates.rows().count == 2 && templates.trashedCount == 0 && (try? templates.instantiate(id1, assetsDirectory: work.appendingPathComponent("inst"))) != nil,
          "toast Undo restores the template and it still instantiates")
        ctrl.deleteTemplate(id1, store: templates)
        ctrl.deleteTemplate(id2, store: templates)
        lib.rebuild()
        let entry = findButton(lib, id: "collage.templates.trash")
        T(templates.rows().isEmpty && lib.trashRows.count == 2 && entry?.title == L10n.f("trash.recent", "最近删除 (%d)", 2), "library shows a Recently Deleted (2) entry at the bottom")
        entry?.performClick(nil)
        T(CollageTemplateLibraryView.showingTrash && lib.trashRows.count == 2 && findButton(lib, id: "collage.templates.trash.restore") != nil
          && findButton(lib, id: "collage.templates.trash.purge") != nil && findButton(lib, id: "collage.templates.trash.clear") != nil, "Recently Deleted view offers Restore, Delete Now and Clear")
        let shotTpl = out.appendingPathComponent("undodelete-template-trash-\(lang).png")
        lib.frame = NSRect(x: 0, y: 0, width: 212, height: 300)
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 252, height: 360))
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
        lib.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(lib)
        NSLayoutConstraint.activate([lib.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 20), lib.topAnchor.constraint(equalTo: host.topAnchor, constant: 14)])
        host.layoutSubtreeIfNeeded()
        snapshotView(host, to: shotTpl)
        findButton(lib, id: "collage.templates.trash.restore")?.performClick(nil)
        T(templates.rows().count == 1 && lib.trashRows.count == 1, "Restore button brings one template back")
        templates.purgeTrashed(templates.trashedRows()[0].info.id)
        T(templates.trashedCount == 0 && !CollageTemplateLibraryView.showingTrash, "Delete Now removes the other for good and the view returns to the list")
        // 30 天
        let restoredID = templates.rows()[0].info.id
        templates.now = { Date() }
        ctrl.deleteTemplate(restoredID, store: templates)
        templates.now = { Date().addingTimeInterval(29 * 86_400) }
        T(templates.purgeExpiredTrash().isEmpty && templates.trashedRows().first?.daysLeft == 1, "template kept at 29 days with 1 day left")
        templates.now = { Date().addingTimeInterval(31 * 86_400) }
        T(templates.purgeExpiredTrash() == [restoredID] && templates.trashedCount == 0, "template purged after 30 days")
        window.makeFirstResponder(ctrl.canvasView)
        ctrl.undoToast.hide()
        verifyUndoTemplateFlows(ctrl, templates: templates, drafts: drafts, made: made, work: work, T: T)
        // 没有任何照片文件被碰过
        T(made.map { fm.fileExists(atPath: $0.path) }.allSatisfy { $0 }, "photo files still exist at the end")
        try? fm.removeItem(at: work)
    }
}


extension CollageSelfTest {
    /// 用模板新建、用这个排版新建、导入模板、更新模板，都能撤销；撤销按顺序填入之后再撤销模板，回到原来的项目。
    fileprivate static func verifyUndoTemplateFlows(_ ctrl: CollageWindowController, templates: CollageTemplateStore,
                                                    drafts: CollageDraftStore, made: [URL], work: URL,
                                                    T: (Bool, String) -> Void) {
        let fm = FileManager.default
        func spin(_ t: TimeInterval = 0.15) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }
        guard let window = ctrl.window else { return }
        let assets = work.appendingPathComponent("assets-undo", isDirectory: true)

        // 当前项目：四张照片的模板网格；再加两页，照片盒换成倒序
        ctrl.present(photoURLs: Array(made.prefix(4)))
        spin(0.3)
        guard let tplInfo = try? ctrl.saveCurrentAsTemplate(named: "undo-tpl", store: templates) else { T(false, "template saved for the undo flow"); return }
        ctrl.pages.addPage()
        ctrl.pages.addPage()
        ctrl.setPhotoBox(Array(made.reversed()))
        spin(0.3)
        let d0 = ctrl.draftInfo?.id
        let beforeProject = ctrl.pages.project
        let beforeBox = ctrl.photoBoxURLs
        let beforeCurrent = ctrl.pages.currentID
        T(d0 != nil && ctrl.pages.pageCount == 3, "previous project has three pages and an autosaved draft")
        let undoCountBefore = ctrl.pages.canUndo

        // ---- 1. 用模板新建 ----
        T(ctrl.newProject(fromTemplate: tplInfo.id, store: templates, assetsDirectory: assets), "new project from template")
        let d1 = ctrl.draftInfo?.id
        T(d1 != nil && d1 != d0 && ctrl.pages.pageCount == 1, "template replaced the project with a new draft")
        T(!ctrl.undoToast.isHidden && ctrl.pages.nextUndoName == L10n.t("collage.undo.newFromTemplate", "用模板新建"), "toast with Undo and a named undo step")
        let rowsAfterApply = (try? drafts.rows(active: nil))?.map(\.info.id) ?? []
        T(rowsAfterApply.contains(d0!) && rowsAfterApply.contains(d1!), "old draft still exists in Recent after applying")
        // 先填入，再撤销填入，再撤销模板
        ctrl.setPhotoBox(Array(made.prefix(3)))
        let applied = ctrl.pages.project
        ctrl.fillEmptyFramesInOrder(photos: Array(made.prefix(3)), match: false, aspect: { _ in 1 })
        T(ctrl.pages.project != applied, "fill in order changed the new project")
        ctrl.performUndo()
        T(ctrl.pages.project == applied && ctrl.pages.pageCount == 1, "one undo reverts the fill and keeps the template")
        ctrl.performUndo()
        T(ctrl.pages.pageCount == 3 && ctrl.pages.project == beforeProject && ctrl.pages.currentID == beforeCurrent,
          "next undo returns to the exact previous project (pages, masters, current page)")
        T(ctrl.draftInfo?.id == d0, "previous draft is the active draft again")
        let rowsAfterUndo = (try? drafts.rows(active: nil))?.map(\.info.id) ?? []
        T(rowsAfterUndo.contains(d0!) && !rowsAfterUndo.contains(d1!) && drafts.trashedRows().contains { $0.row.info.id == d1! },
          "old draft kept once; the template draft moved to Recently Deleted, no duplicate")
        T(ctrl.pages.canUndo || !undoCountBefore, "earlier history is still available")
        ctrl.performRedo()
        T(ctrl.pages.pageCount == 1 && ctrl.draftInfo?.id == d1 && ctrl.pages.project == applied, "redo re-applies the template")
        let rowsAfterRedo = (try? drafts.rows(active: nil))?.map(\.info.id) ?? []
        T(rowsAfterRedo.contains(d0!) && rowsAfterRedo.contains(d1!) && drafts.trashedCount == 0, "after redo both drafts are listed, none in the trash")
        ctrl.performRedo()
        T(ctrl.pages.project != applied, "redo also re-applies the fill")
        ctrl.performUndo(); ctrl.performUndo()
        T(ctrl.pages.project == beforeProject && ctrl.photoBoxURLs == beforeBox, "undo again: exact project and photo box order")
        // 提示条上的撤销
        T(ctrl.newProject(fromTemplate: tplInfo.id, store: templates, assetsDirectory: assets), "apply again")
        ctrl.undoToast.debugClickUndo()
        spin(0.1)
        T(ctrl.pages.project == beforeProject && ctrl.draftInfo?.id == d0 && ctrl.photoBoxURLs == beforeBox, "toast Undo returns to the previous project")
        // 用这个排版新建
        T(ctrl.newProject(layoutOf: beforeProject, name: "layout-src"), "new project from a layout")
        T(ctrl.pages.nextUndoName == L10n.t("collage.undo.newFromLayout", "用这个排版新建"), "layout step is named")
        ctrl.performUndo()
        T(ctrl.pages.project == beforeProject && ctrl.draftInfo?.id == d0, "undo of new-from-layout restores the previous project")
        ctrl.performRedo()
        ctrl.performUndo()
        T(ctrl.pages.project == beforeProject, "redo then undo of new-from-layout is stable")

        // ---- 2. 导入模板 ----
        let exported = work.appendingPathComponent("export.flipiclayout")
        T((try? ctrl.exportTemplate(tplInfo.id, to: exported, store: templates)) != nil, "template exported to a file")
        let countBefore = templates.rows().count
        T(ctrl.importTemplateFile(exported, store: templates) && templates.rows().count == countBefore + 1, "template imported")
        T(!ctrl.undoToast.isHidden && ctrl.pages.nextUndoName == L10n.t("collage.undo.importTemplate", "导入模板"), "import shows a toast with Undo and a named step")
        ctrl.undoToast.debugClickUndo()
        T(templates.rows().count == countBefore && templates.trashedCount >= 1, "toast Undo moves the imported template to Recently Deleted")
        T(ctrl.importTemplateFile(exported, store: templates) && templates.rows().count == countBefore + 1, "imported again")
        ctrl.performUndo()
        T(templates.rows().count == countBefore, "Cmd+Z removes the imported template")
        ctrl.performRedo()
        T(templates.rows().count == countBefore + 1, "redo brings it back")
        ctrl.performUndo()

        // ---- 3. 更新为当前拼图 ----
        let infoBefore = templates.info(tplInfo.id)
        let projectBefore = try? templates.project(tplInfo.id)
        T(ctrl.updateTemplateFromCurrent(tplInfo.id, store: templates), "template updated from the current project")
        let projectUpdated = try? templates.project(tplInfo.id)
        T(projectUpdated != projectBefore && projectUpdated?.pages.count == 3, "update replaced the template content (3 pages)")
        T(!ctrl.undoToast.isHidden && ctrl.pages.nextUndoName == L10n.t("collage.undo.updateTemplate", "更新模板"), "update shows a toast with Undo")
        ctrl.undoToast.debugClickUndo()
        T((try? templates.project(tplInfo.id)) == projectBefore && templates.info(tplInfo.id)?.frameCount == infoBefore?.frameCount,
          "toast Undo restores the previous template content")
        ctrl.performRedo()
        T((try? templates.project(tplInfo.id)) == projectUpdated, "redo re-applies the update")
        ctrl.performUndo()
        T((try? templates.project(tplInfo.id)) == projectBefore, "Cmd+Z restores the previous template content again")
        T((try? templates.instantiate(tplInfo.id, assetsDirectory: assets)) != nil, "restored template still instantiates")
        window.makeFirstResponder(ctrl.canvasView)
        ctrl.undoToast.hide()
    }
}
