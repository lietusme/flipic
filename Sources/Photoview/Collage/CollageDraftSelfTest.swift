import AppKit

/// Run through scripts/test_app.sh with an isolated bundle and a private temporary directory.
/// Phases run in separate processes. The driver kills the second copy after the autosave indicator.
enum CollageDraftSelfTest {
    private static var checks = 0
    private struct Failure: Error { let reason: String }
    private static func check(_ value: Bool, _ title: String) throws {
        guard value else { throw Failure(reason: title) }
        checks += 1
        print("DRAFT PASS", title)
        fflush(stdout)
    }

    private static func wait(_ seconds: Double = 0.14, until condition: () -> Bool = { false }) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline && !condition() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    private static func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }

    /// 模板页的渲染期副本不写入草稿，比较时去掉。
    private static func plain(_ s: CollageDocumentState) -> CollageDocumentState { var s = s; s.masterLayer = nil; return s }

    static func run(phase: String, path: String) {
        do {
            let dir = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
            guard QuietTest.on, Bundle.main.bundleIdentifier?.hasPrefix("com.xmasdong.photoview.draft") == true,
                  dir.path.hasPrefix("/tmp/flipic-drafts.") || dir.path.hasPrefix("/private/tmp/flipic-drafts.") else { exit(2) }
            let root = dir.appendingPathComponent("library")
            let store = CollageDraftStore(root: root, imports: dir.appendingPathComponent("clips"))
            CollageDraftStore.shared = store
            #if FLIPIC_PRO
            License.debugSetTrialStart(daysAgo: 1)
            #endif
            try exercise(phase, dir: dir, store: store)
            print("DRAFT \(phase) PASS checks=\(checks)")
            fflush(stdout)
            NSApp.terminate(nil)
        } catch {
            print("DRAFT FAIL", phase, error)
            fflush(stdout)
            exit(1)
        }
    }

    /// 同一测试目录由启动、强制退出、重启三个隔离进程依次访问。
    private static func verifyOutputs(phase: String, dir: URL, photo: URL) throws {
        let root = dir.appendingPathComponent("persistent-outputs")
        let legacy = dir.appendingPathComponent("old-cache")
        let cache = legacy.appendingPathComponent("collage-1357ACDF.png")
        let fm = FileManager.default
        guard let cg = CollageRenderer.loadCGImage(url: photo, maxPixel: 80, useCache: false) else { throw Failure(reason: "output sample") }
        if phase == "start" {
            try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
            try check(CollageRenderer.write(cgImage: cg, to: cache, format: .png), "old cache fixture")
            try Data().write(to: legacy.appendingPathComponent("collage-DEADBEEF.png"))
            let box = CollageOutputStore(directory: root, legacy: legacy)
            try check(box.entries.count == 1 && box.entries[0].url != cache && fm.fileExists(atPath: cache.path), "copy only valid legacy PNG, preserve cache")
            var item = CollageItem(url: photo, frame: CGRect(x: 0, y: 0, width: 1, height: 1))
            item.contentScale = 1.6
            let payload = CollageReusableGroupPayload(groupName: "Editable", items: [item], aspectRatio: 1.4, layoutMeta: nil)
            try check(box.save(cgImage: cg, preferredName: "Gallery", reusableGroup: payload) != nil, "persist output with group payload")
            return
        }
        let box = CollageOutputStore(directory: root, legacy: legacy)
        guard let group = box.entries.first(where: { $0.name == "Gallery" }) else { throw Failure(reason: "stored group") }
        try check(group.availableGroup?.items.first?.contentScale == 1.6 && fm.fileExists(atPath: group.url.path),
                  "reload editable group and rendered image")
        if phase == "crash" {
            try check(box.entries.count == 2, "migration is idempotent across processes")
            for i in 1...41 {
                guard box.save(cgImage: cg, preferredName: "Saved \(i)") != nil else { throw Failure(reason: "save outputs") }
            }
        } else {
            try check(box.entries.count == 43 && box.entries.first?.name == "Saved 41", "forced quit preserves all 43 entries including oldest")
            let orphan = root.appendingPathComponent("collage-FACEB00C.png")
            try fm.copyItem(at: group.url, to: orphan)
            let repaired = CollageOutputStore(directory: root, legacy: legacy)
            try check(repaired.entries.count == 44 && repaired.entry(forURL: orphan) != nil,
                      "PNG saved before index commit is restored")
            try check(repaired.remove(id: group.id, keepingInUsePaths: [group.url.path]), "defer removal of active file")
            let reopened = CollageOutputStore(directory: root, legacy: legacy)
            try check(reopened.entries.count == 43 && reopened.entry(forURL: group.url) == nil && fm.fileExists(atPath: group.url.path),
                      "reopening does not resurrect deferred removals")
            try check(reopened.clearAll() && CollageOutputStore(directory: root, legacy: legacy).entries.isEmpty &&
                      fm.fileExists(atPath: cache.path), "clear persists without reimport or deleting cache")
            let restored = CollageOutputStore(directory: root, legacy: legacy)
            guard let flat = restored.save(cgImage: cg, preferredName: "Fallback") else { throw Failure(reason: "fallback PNG") }
            try Data([0,1,2]).write(to: root.appendingPathComponent("index.plist"))
            let recovered = CollageOutputStore(directory: root)
            try check(recovered.entries.map(\.url) == [flat.url], "missing or damaged index recovers rendered PNG")
        }
    }

    private static func exercise(_ phase: String, dir: URL, store: CollageDraftStore) throws {
        let editor = CollageWindowController.shared
        let browser = CollageDraftBrowser.shared
        let files = (1...11).map { dir.appendingPathComponent(String(format: "images/%02d.jpg", $0)) }
        let expected = dir.appendingPathComponent("expected.plist")
        let fm = FileManager.default
        let editedName = "山野 · 旅行 2026"
        func capture(_ window: NSWindow?, _ name: String) {
            guard let window else { return }
            wait()
            let file = dir.appendingPathComponent(name + ".png")
            // Capture the window title and save status as well as the editor content.
            if let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber),
                                                   [.bestResolution, .boundsIgnoreFraming]),
               let dest = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, image, nil)
                if CGImageDestinationFinalize(dest) { return }
            }
            CollageSelfTest.snapshotWindow(window, to: file)
        }
        func saveExpected() throws {
            guard let info = editor.draftInfo else { throw Failure(reason: "inactive") }
            var doc = CollageDraft(info: info, state: editor.state, photos: editor.photoBoxURLs)
            doc.state.masterLayer = nil
            doc.project = editor.pages.persistableProject()
            try PropertyListEncoder().encode(doc).write(to: expected, options: .atomic)
        }
        /// 每一页的成品像素，跨强制退出前后逐字节比较。
        func pagePNGs() throws -> [Data] {
            try editor.pages.exportPages(.all).map { page in
                guard let image = CollageRenderer.renderFinalCGImage(state: page.state),
                      let data = CollageRenderer.encoded(image, as: "public.png" as CFString) else { throw Failure(reason: "render page \(page.number)") }
                return data
            }
        }
        func verifyExpected() throws {
            let ref = try PropertyListDecoder().decode(CollageDraft.self, from: Data(contentsOf: expected))
            try check(editor.draftInfo == ref.info, "same document and revision")
            try check(plain(editor.state) == ref.state, "all layouts, source slots, layers, group geometry, crops and background equal")
            try check(editor.pages.persistableProject() == ref.project, "every page, master page and link equal")
            try check(editor.photoBoxURLs == ref.photos, "photo tray order equal, including unused photos")
            try check(editor.undoCount == 0 && editor.redoCount == 0, "no cross-document undo")
        }
        func cell(_ id: UUID) throws -> CollageDraftCell {
            guard let view = browser.window?.contentView else { throw Failure(reason: "browser") }
            wait()
            guard let item = views(view).compactMap({ $0 as? CollageDraftCell }).first(where: { $0.id == id }) else {
                throw Failure(reason: "visible draft row")
            }
            return item
        }
        func action(_ id: UUID, _ index: Int) throws {
            guard let item = try cell(id).menu?.item(at: index), let selector = item.action,
                  NSApp.sendAction(selector, to: item.target, from: item) else { throw Failure(reason: "row action") }
            wait(0.3)
        }
        func sheetButton(_ title: String, text: String? = nil) throws {
            guard let view = browser.window?.attachedSheet?.contentView else { throw Failure(reason: "expected sheet") }
            let children = views(view)
            if let text {
                guard let field = children.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable }) else { throw Failure(reason: "rename field") }
                field.stringValue = text
            }
            guard let button = children.compactMap({ $0 as? NSButton }).first(where: { $0.title == title }) else {
                throw Failure(reason: "sheet action " + title)
            }
            button.performClick(nil)
            wait(0.34)
        }
        func openList() throws {
            guard let item = NSApp.mainMenu?.items.flatMap({ $0.submenu?.items ?? [] }).first(where: { $0.title == CollageDraftBrowser.title + "…" }),
                  let selector = item.action, NSApp.sendAction(selector, to: item.target, from: item) else { throw Failure(reason: "File menu") }
            wait()
            try check(browser.window?.isVisible == true, "File menu opens drafts with no selected photos")
        }
        func render(_ name: String) throws {
            guard let image = CollageRenderer.renderFinalCGImage(state: editor.state),
                  CollageRenderer.write(cgImage: image, to: dir.appendingPathComponent(name), format: .png) else {
                throw Failure(reason: "render export; missing=\(CollageRenderer.missingSourceURLs(in: editor.state, scope: .canvas).map(\.path)) bg=\(editor.state.background) mode=\(editor.state.mode)")
            }
        }
        try verifyOutputs(phase: phase, dir: dir, photo: files[0])
        switch phase {
        case "start":
            let start = ViewerWindowController()
            start.showWindow(nil)
            capture(start.window, "start")
            guard let content = start.window?.contentView,
                  let button = views(content).first(where: { $0.identifier?.rawValue == "collage.recent" }) as? NSButton else {
                throw Failure(reason: "start button")
            }
            button.performClick(nil)
            try check(browser.window?.isVisible == true && browser.rows.isEmpty, "empty library via start button")
            capture(browser.window, "empty")
            browser.window?.orderOut(nil)
            start.window?.orderOut(nil)
            editor.present(photoURLs: Array(files.prefix(5)))
            editor.applyCustomGrid(cols: 2, rows: 1, alsoRatio: nil)
            let grid = editor.state
            let gridID = editor.draftInfo!.id
            editor.present(photoURLs: Array(files[5..<8]))
            try check(try store.load(gridID).draft.state == grid && grid.photoSlots.count == 5, "switch flushes hidden template slots")
            editor.switchMode(to: .strip)
            var strip = editor.state
            strip.stripDirection = .horizontal
            strip.stripItems.reverse()
            strip.stripSpacing = 31
            strip.stripItems[0].stripScale = 0.72
            strip.stripItems[0].contentScale = 1.6
            editor.commitState(strip, actionName: "strip")
            let stripID = editor.draftInfo!.id
            editor.performUndo()
            try check(try store.load(stripID).draft.state == editor.state, "undo persisted")
            editor.performRedo()
            editor.window?.performClose(nil)
            try check(try store.load(stripID).draft.state == strip && !store.hasInterruptedDraft, "redo + close flush, clean exit")
            editor.present(photoURLs: Array(files[8...]), initialCanvasURLs: Array(files[8...9]))
            editor.switchMode(to: .freeform)
            editor.selectFreeformItems(ids: Set(editor.state.freeformItems.map(\.id)))
            let gid = editor.applyLocalTemplateToSelection(kind: .grid(cols: 2, rows: 1), spacingH: 39, spacingV: 12)
            try check(gid != nil, "editable group")
            var doc = editor.state
            doc.background = .image(dir.appendingPathComponent("images/bg_sand.jpg"))
            doc.freeformItems[0].contentScale = 1.32
            doc.freeformItems[0].contentOffset = CGPoint(x: 0.09, y: -0.05)
            doc.freeformItems[1].monochrome = true
            doc.freeformItems[1].opacity = 0.78
            doc.freeformItems[1].rotationDegrees = 7
            editor.commitState(doc, actionName: "style")
            editor.applyTextLayer(CollageTextLayer(text: "MOUNTAIN   /   12", fontSize: 108, colorHex: "#39312C"))
            guard let view = editor.window?.contentView,
                  let recent = views(view).first(where: { $0.identifier?.rawValue == "collage.recent" }) as? NSButton else {
                throw Failure(reason: "editor button")
            }
            recent.performClick(nil)
            wait(6) { browser.rows.count == 3 && browser.rows.allSatisfy { $0.thumbnail != nil } }
            try check(browser.rows.count == 3 && browser.rows.allSatisfy { $0.thumbnail != nil }, "three distinct thumbnails")
            try check(browser.rows.map(\.info.mode) == [.freeform, .strip, .template], "latest edit first")
            let previews = try browser.rows.compactMap { try $0.thumbnail.map { try Data(contentsOf: $0) } }
            try check(Set(previews).count == 3, "unique preview bytes for all three layouts")
            for doc in browser.rows {
                let item = try cell(doc.info.id)
                try check(item.detail.frame.width >= 130 && item.resume.frame.maxX < item.more.frame.minX &&
                          item.preview.image != nil && item.resume.frame.width <= 210, "draft row layout " + doc.info.mode.title)
            }
            let id = editor.draftInfo!.id
            try action(id, 0)
            try sheetButton(L10n.t("alert.renameButton", "重命名"), text: editedName)
            try check(editor.draftInfo?.name == editedName, "rename through real sheet updates active draft")
            capture(browser.window, "library")
            browser.window?.orderOut(nil)
            editor.applyTextLayer(CollageTextLayer(text: "EXPLORE     THE     HILLS", fontSize: 68), replacing: editor.state.freeformItems.last!.id)
            // 多页：第二页加文字，建一张模板页并应用到全部页面，回到第一页。
            let firstPage = editor.pages.currentID
            editor.pages.addPage()
            var pageTwo = editor.state
            pageTwo.background = .solid("#C9D6C5")
            pageTwo.choseSolidColor = true
            editor.commitState(pageTwo, actionName: "page two")
            editor.pages.newMaster()
            var master = editor.state
            master.background = .solid("#E8DFD0")
            master.choseSolidColor = true
            editor.commitState(master, actionName: "master")
            let masterID = editor.pages.currentID
            editor.pages.leaveMaster()
            editor.pages.applyMasterToAll(masterID)
            editor.pages.select(firstPage)
            try check(editor.pages.pageCount == 2 && editor.pages.project.masters.count == 1 && editor.pages.currentID == firstPage,
                      "project with two pages and a master page before the abrupt exit")
            try saveExpected() // Terminate immediately after an edit; no explicit store flush.
        case "crash", "recover":
            let recovery = phase == "recover"
            try check(store.hasInterruptedDraft == recovery, "correct clean/abnormal shutdown detection")
            if recovery {
                try check(CollageDraftBrowser.showInterruptedIfNeeded() && browser.window?.isVisible == true,
                          "startup offers recovery before normal Open dialog")
            } else {
                try check(!CollageDraftBrowser.showInterruptedIfNeeded(), "clean restart does not show crash recovery")
                try openList()
            }
            guard let row = browser.rows.first else { throw Failure(reason: "saved rows") }
            try check(row.interrupted == recovery && row.info.name == editedName, "recovery flag and rename survive relaunch")
            if recovery { capture(browser.window, "recovery") }
            let id = row.info.id
            try cell(id).resume.performClick(nil)
            try check(editor.window?.isVisible == true && browser.window?.isVisible == false, "row opens editable canvas")
            try verifyExpected()
            if !recovery {
                editor.applyTextLayer(CollageTextLayer(text: "山野  /  THE HILLS", fontSize: 118), replacing: editor.state.freeformItems.last!.id)
                try check(editor.pages.pageCount == 2 && editor.pages.project.masters.count == 1 && editor.undoCount == 1,
                          "relaunched draft opens with both pages and the master page")
                // 重开后再加一页，它也必须撑过 SIGKILL。
                let firstPage = editor.pages.currentID
                editor.pages.addPage()
                var pageThree = editor.state
                pageThree.background = .solid("#D8C9C0")
                pageThree.choseSolidColor = true
                editor.commitState(pageThree, actionName: "page three")
                editor.pages.select(firstPage)
                try saveExpected()
                for (n, data) in try pagePNGs().enumerated() { try data.write(to: dir.appendingPathComponent("before-page\(n + 1).png")) }
                wait(5) { editor.window?.subtitle == L10n.t("draft.saved", "已存到本机") }
                try check(editor.window?.subtitle == L10n.t("draft.saved", "已存到本机"), "autosave completed without closing")
                try render("before.png")
                try String(getpid()).write(to: dir.appendingPathComponent("ready"), atomically: true, encoding: .utf8)
                wait(45)
                throw Failure(reason: "driver did not interrupt the test copy")
            }
            try render("after.png")
            try check(editor.pages.pageCount == 3 && editor.pages.project.masters.count == 1, "SIGKILL keeps all three pages and the master page")
            let afterPages = try pagePNGs()
            for (n, data) in afterPages.enumerated() {
                try check(try Data(contentsOf: dir.appendingPathComponent("before-page\(n + 1).png")) == data, "page \(n + 1) pixels identical across SIGKILL")
            }
            try check(Set(afterPages).count == 3, "pages render differently from each other")
            try check(editor.pages.project.pages.allSatisfy { $0.masterID != nil }, "master links survive SIGKILL")
            try check(try Data(contentsOf: dir.appendingPathComponent("before.png")) == Data(contentsOf: dir.appendingPathComponent("after.png")), "pixel export identical across SIGKILL")
            capture(editor.window, "restored")
            try openList()
            try action(id, 1)
            guard let copy = browser.rows.first, copy.info.id != id else { throw Failure(reason: "copy") }
            try check(try store.load(copy.info.id).draft.state == plain(editor.state), "duplicate with all layers")
            try cell(copy.info.id).resume.performClick(nil)
            editor.applyTextLayer(CollageTextLayer(text: "COPY ONLY"), replacing: editor.state.freeformItems.last!.id)
            try check(try store.load(id).draft.state != plain(editor.state), "changes to duplicate isolated")
            try openList()
            try check(browser.rows.count == 4, "four drafts before deleting")
            try action(copy.info.id, 5)
            try check(browser.window?.attachedSheet == nil, "deleting a draft asks no confirmation")
            try check(editor.draftInfo == nil && browser.rows.count == 3 && !store.hasInterruptedDraft, "delete active draft closes and detaches editor")
            try check(store.trashedCount == 1 && !browser.toast.isHidden, "deleted draft waits in Recently Deleted with an Undo toast")
            try check(!store.hasInterruptedDraft && !browser.rows.contains { $0.info.id == copy.info.id }, "recovery ignores the deleted draft")
            try cell(id).resume.performClick(nil)
            try verifyExpected()
            for entry in browser.rows where entry.info.id != id {
                let saved = try store.load(entry.info.id).draft
                try editor.resumeDraft(entry.info.id, from: nil)
                try check(plain(editor.state) == saved.state && editor.photoBoxURLs == saved.photos,
                          "reopen original " + saved.state.mode.title)
                try check(saved.project == nil && editor.pages.pageCount == 1 && editor.pages.project.masters.isEmpty,
                          "old single-canvas draft opens as a one-page project " + saved.state.mode.title)
                if saved.state.mode == .template {
                    editor.applyCustomGrid(cols: 3, rows: 2, alsoRatio: nil)
                    try check(editor.state.templateItems.compactMap { $0?.url } == Array(files.prefix(5)), "expand grid restores hidden photos")
                }
            }
            try check(files.allSatisfy { fm.fileExists(atPath: $0.path) } && fm.fileExists(atPath: dir.appendingPathComponent("after.png").path), "originals and export untouched")
            try verifyFiles(editor: editor, store: store, dir: dir, files: files)
            try stress(store, dir: dir, files: files)
        default: throw Failure(reason: "unknown phase")
        }
    }

    private static func verifyFiles(editor: CollageWindowController, store: CollageDraftStore, dir: URL, files: [URL]) throws {
        guard let image = CollageRenderer.loadCGImage(url: files[0], maxPixel: 350, useCache: false),
              let output = CollageOutputStore.shared.save(cgImage: image) else { throw Failure(reason: "box") }
        editor.present(photoURLs: [files[0]])
        editor.switchMode(to: .strip)
        editor.canvasDidDropFiles([output.url], outputEntryID: output.id, at: nil, insertIndex: 1, canvasNormalizedPoint: nil)
        let id = editor.draftInfo!.id
        editor.present(photoURLs: [files[1]])
        editor.trayDock.switchTab(.outputBox)
        // 清空成品盒不再弹确认：条目进最近删除，仍在画布上使用的文件留在原地。
        editor.trayDock.onClearCurrentTab?()
        wait(0.36)
        try check(editor.window?.attachedSheet == nil, "clearing the output box asks no confirmation")
        let trashedFile = CollageOutputStore.shared.trashURL.appendingPathComponent(output.url.lastPathComponent)
        try check(CollageOutputStore.shared.entries.isEmpty && FileManager.default.fileExists(atPath: trashedFile.path),
                  "cleared output moves to .Trash instead of being erased")
        editor.performUndo()
        wait(0.2)
        try check(CollageOutputStore.shared.entry(forID: output.id) != nil && FileManager.default.fileExists(atPath: output.url.path),
                  "undo restores the saved output")
        editor.trayDock.onClearCurrentTab?()
        wait(0.2)
        try check(CollageOutputStore.shared.entries.isEmpty, "clear again empties the output box")
        editor.trayDock.switchTab(.photoBox)
        let copy = try store.duplicate(id)
        try store.delete(id)
        try editor.resumeDraft(copy.id, from: nil)
        try check(editor.state.stripItems.count == 2 && !FileManager.default.fileExists(atPath: output.url.path)
                  && CollageRenderer.missingSourceURLs(in: editor.state).isEmpty, "copy retains cached output after clearing box and deleting original draft")
        editor.window?.performClose(nil)
        let current = dir.appendingPathComponent("library/\(copy.id.uuidString)/draft.plist")
        _ = try store.rename(copy.id, to: "Name")
        try Data("bad".utf8).write(to: current, options: .atomic)
        try check(try store.load(copy.id).backup, "damaged checkpoint falls back to previous snapshot")
        try editor.resumeDraft(copy.id, from: nil)
        editor.switchMode(to: .template)
        editor.window?.performClose(nil)
        try check(try !store.load(copy.id).backup, "recovered document remains editable")
        try store.delete(copy.id)
        try check((try? store.load(copy.id)) == nil, "no resurrection from backup")
        let unavailable = dir.appendingPathComponent("missing.jpg")
        editor.present(photoURLs: [files[2]])
        editor.trayDock.onDropExternalToPhotoBox?([files[3], files[4]])
        let trayDoc = try store.load(editor.draftInfo!.id).draft
        try check(trayDoc.photos == Array(files[2...4]), "tray-only additions autosave")
        editor.trayDock.onDeletePhotoBoxURL?(files[3])
        editor.window?.performClose(nil)
        try editor.resumeDraft(trayDoc.info.id, from: nil)
        try check(editor.photoBoxURLs == [files[2], files[4]], "single tray removal survives immediate close and resume")
        editor.trayDock.onClearCurrentTab?()
        let noTray = try store.load(trayDoc.info.id).draft
        try check(noTray.photos.isEmpty && noTray.state == trayDoc.state, "clear tray does not clear canvas")
        var state = editor.state
        state.background = .image(unavailable)
        editor.commitState(state, actionName: "offline")
        let offline = editor.draftInfo!.id
        editor.window?.performClose(nil)
        try editor.resumeDraft(offline, from: nil)
        try check(editor.state == state && CollageRenderer.missingSourceURLs(in: state) == [unavailable] &&
                  CollageRenderer.renderFinalCGImage(state: state) == nil, "offline source preserved and incomplete export blocked")
        editor.window?.performClose(nil)
        try check(!store.hasInterruptedDraft, "no stale recovery on normal close")
        editor.present(photoURLs: [files[6]])
        editor.switchMode(to: .strip)
        let clips = dir.appendingPathComponent("clips")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setData(try Data(contentsOf: files[7]), forType: .init("public.jpeg"))
        try check(editor.pasteImages(from: board, directory: clips), "paste clipboard image")
        let pastedID = editor.draftInfo!.id
        editor.window?.performClose(nil)
        try FileManager.default.removeItem(at: clips)
        try editor.resumeDraft(pastedID, from: nil)
        let pastedURL = editor.state.stripItems.last!.url
        try check(editor.state.stripItems.count == 2 && editor.photoBoxURLs.last == pastedURL &&
                  FileManager.default.isReadableFile(atPath: pastedURL.path), "pasted photo survives removal of import cache")
        try check(CollageDestinations.source([pastedURL]) == nil && CollageDestinations.source([pastedURL, files[6]])?.path ==
                  files[6].deletingLastPathComponent().path, "export skips private draft assets")
        editor.window?.performClose(nil)

        // 非默认比例来自本地底图。改成纸纹、关闭再打开后，移除纸纹也应保留该比例和原底色。
        editor.present(photoURLs: [files[0]])
        editor.switchMode(to: .freeform)
        editor.setCanvasPreset(.followBackground)
        editor.chooseSolid("#BDD4C0")
        editor.trayDock.onUseAsBackground?(files[1])
        let size = CollageRenderer.canvasPixelSize(for: editor.state)
        guard let root = editor.window?.contentView,
              CollageSelfTest.selectBackgroundTab(L10n.t("collage.bgTab.paper", "纸纹"), in: root),
              let card = views(root).first(where: { $0.accessibilityLabel() == CollagePaperStyle.gilded.title }),
              card.accessibilityPerformPress(), let paperID = editor.draftInfo?.id else { throw Failure(reason: "paper picker") }
        let paper = editor.state
        editor.window?.performClose(nil)
        try editor.resumeDraft(paperID, from: nil)
        try check(editor.state == paper && paper.background == .paper(.gilded) && paper.underlyingSolidHex == "#BDD4C0" &&
                  paper.retainedBackgroundAspect != nil && CollageRenderer.canvasPixelSize(for: editor.state) == size,
                  "resume paper with its previous solid color and custom size")
        let remove = views(root).compactMap { $0 as? NSButton }.first { $0.title == L10n.t("collage.bg.remove", "移除底图") }
        remove?.performClick(nil)
        try check(editor.state.background == .solid("#BDD4C0") && editor.state.freeformItems == paper.freeformItems &&
                  CollageRenderer.canvasPixelSize(for: editor.state) == size, "remove resumed paper without changing layout")
        editor.window?.performClose(nil)
        try check(try store.load(paperID).draft.state.background == .solid("#BDD4C0"), "removed paper stays removed on disk")

        try editor.resumeDraft(paperID, from: nil)
        guard CollageSelfTest.selectBackgroundTab(L10n.t("collage.paper.festive", "喜庆"), in: root),
              let seal = views(root).first(where: { $0.accessibilityLabel() == CollagePaperStyle.brocadeXi.title }),
              seal.accessibilityPerformPress() else { throw Failure(reason: "festive paper picker") }
        let festive = editor.state
        _ = CollageSelfTest.selectBackgroundTab(L10n.t("collage.paper.classic", "经典"), in: root)
        _ = CollageSelfTest.selectBackgroundTab(L10n.t("collage.bgTab.solid", "纯色"), in: root)
        editor.window?.performClose(nil)
        try editor.resumeDraft(paperID, from: nil)
        guard let restored = views(root).first(where: { $0.accessibilityLabel() == CollagePaperStyle.brocadeXi.title })
        else { throw Failure(reason: "resume festive paper picker") }
        try check(editor.state == festive && festive.background == .paper(.brocadeXi) &&
                  CollageRenderer.canvasPixelSize(for: editor.state) == size, "resume festive paper, picker and canvas size")
        try check(restored.accessibilityPerformPress() && editor.state.background == .solid("#BDD4C0")
                  && editor.state.freeformItems == paper.freeformItems, "second press removes resumed festive paper")
        editor.window?.performClose(nil)
    }

    private static func stress(_ store: CollageDraftStore, dir: URL, files: [URL]) throws {
        let info = CollageDraftInfo(id: UUID(), name: "Test", edited: Date(), mode: .template)
        var doc = CollageDraft(info: info, state: CollageDocumentState(), photos: files)
        for i in 0..<120 {
            doc.info.revision = UUID()
            doc.state.templateSpacingH = CGFloat(i)
            store.save(doc) { _ in }
        }
        try store.flush()
        try check(try store.load(info.id).draft == doc, "120 rapid edits retain latest revision")
        let prior = doc
        doc.info.revision = UUID()
        doc.photos.append(CollageOutputStore.directory.appendingPathComponent(UUID().uuidString + ".png"))
        store.save(doc) { _ in }
        var failed = false
        do { try store.flush() } catch { failed = true }
        try check(failed, "failed asset write surfaced")
        try check(try store.load(info.id).draft == prior, "failed save leaves previous draft intact")
        doc = prior
        doc.info.revision = UUID()
        doc.state.templateMarginH = 36
        store.save(doc) { _ in }
        try store.flush()
        try check(try store.load(info.id).draft == doc, "retry succeeds")
        store.finish(info.id)
        try store.delete(info.id)
        wait(0.55)
        try check(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("library/" + info.id.uuidString).path),
                  "delayed preview cannot resurrect deleted draft")
        let blocked = dir.appendingPathComponent("read-only")
        try Data([0]).write(to: blocked)
        let unwritable = CollageDraftStore(root: blocked)
        unwritable.save(doc) { _ in }
        var rejected = false
        do { try unwritable.flush() } catch { rejected = true }
        try check(rejected, "unwritable draft root surfaces an error")
    }
}
