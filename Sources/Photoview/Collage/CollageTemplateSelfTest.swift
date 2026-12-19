import AppKit
import CoreGraphics
import Foundation

/// 我的模板：由项目生成模板、编号、用模板新建、按顺序填入、单文件导出导入、版本拒绝、
/// 草稿副本互不影响、用这个排版新建、空相框导出透明并提醒，以及验收截图。
extension CollageSelfTest {
    private static func tspin(_ t: TimeInterval = 0.2) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }

    private static func pngFile(_ url: URL, color: NSColor, size: CGSize) {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor.white.setFill()
        NSRect(x: size.width * 0.2, y: size.height * 0.3, width: size.width * 0.3, height: size.height * 0.4).fill()
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func slices(_ data: Data) -> [Data] {
        guard data.count > 2048 else { return [data] }
        return [0, data.count / 3, data.count / 2, data.count - 300].map { data.subdata(in: $0..<($0 + 256)) }
    }

    private static func contains(_ haystack: Data, anyOf photos: [URL]) -> String? {
        for url in photos {
            guard let bytes = try? Data(contentsOf: url) else { continue }
            if slices(bytes).contains(where: { haystack.range(of: $0) != nil }) { return url.lastPathComponent }
            if let name = url.lastPathComponent.data(using: .utf8), haystack.range(of: name) != nil { return url.lastPathComponent }
        }
        return nil
    }

    private static func photoItem(_ url: URL, _ frame: CGRect) -> CollageItem {
        var item = CollageItem(url: url, frame: frame)
        item.imageAspect = CollageRenderer.imageAspect(for: url)
        return item
    }

    private static func textItem(_ text: CollageTextLayer, _ frame: CGRect) -> CollageItem {
        var item = CollageItem(url: URL(string: "flipic-text://local/" + UUID().uuidString)!, frame: frame)
        item.textLayer = text
        return item
    }

    /// 三页项目：自由拼（嵌套组合、旋转翻转、竖排和弧形文字、模板页图层的页面副本）、
    /// 模板网格（两格有照片、两格空）、长图（三张），其中两页链接同一张模板页。
    private struct TemplateFixture {
        var project: CollageProject
        var texts: [CollageTextLayer]
        var groups: [CollageGroup]
        var logo: URL
        var backdrop: URL
    }

    private static func templateFixture(photos p: [URL], work: URL) -> TemplateFixture {
        let logo = work.appendingPathComponent("studio-logo.png")
        let backdrop = work.appendingPathComponent("backdrop.png")
        pngFile(logo, color: NSColor(red: 0.8, green: 0.2, blue: 0.2, alpha: 1), size: CGSize(width: 240, height: 120))
        pngFile(backdrop, color: NSColor(red: 0.9, green: 0.88, blue: 0.8, alpha: 1), size: CGSize(width: 320, height: 480))

        var vertical = CollageTextLayer(text: "春日婚礼")
        vertical.vertical = true; vertical.fontSize = 90
        var arc = CollageTextLayer(text: "Forever and always")
        arc.arc = 40; arc.fontSize = 60

        // 嵌套组合：外层 A，内层 B。
        let outer = CollageGroup(name: "A")
        let inner = CollageGroup(name: "B", parentID: outer.id)

        var s1 = CollageDocumentState()
        s1.mode = .freeform
        s1.canvasPreset = .r3x2
        s1.background = .solid("#EFE8DC")
        s1.choseSolidColor = true
        var f1 = photoItem(p[0], CGRect(x: 0.06, y: 0.08, width: 0.40, height: 0.35))
        f1.groupID = inner.id; f1.cornerRadius = 10; f1.strokePreset = .medium
        var f2 = photoItem(p[1], CGRect(x: 0.55, y: 0.06, width: 0.38, height: 0.40))
        f2.groupID = outer.id; f2.flipH = true; f2.flipV = true; f2.opacity = 0.8
        f2.fitMode = .fit; f2.aspectLock = .r3x4; f2.contentScale = 1.6; f2.contentOffset = CGPoint(x: 0.2, y: -0.1)
        var f3 = photoItem(p[2], CGRect(x: 0.06, y: 0.60, width: 0.40, height: 0.30))
        f3.groupID = inner.id; f3.rotationDegrees = 12; f3.aspectLock = .original
        var f4 = photoItem(p[3], CGRect(x: 0.55, y: 0.62, width: 0.35, height: 0.30))
        f4.rotationDegrees = -8; f4.shadowEnabled = true; f4.strokePreset = .bold
        f4.strokeColorHex = CollageStrokeColor.gold.rawValue; f4.cornerRadius = 24
        let vText = textItem(vertical, CGRect(x: 0.92, y: 0.10, width: 0.06, height: 0.5))
        let aText = textItem(arc, CGRect(x: 0.2, y: 0.46, width: 0.5, height: 0.1))
        var logoCopy = photoItem(logo, CGRect(x: 0.8, y: 0.9, width: 0.1, height: 0.05))
        let masterLogoID = UUID()
        logoCopy.masterSourceID = masterLogoID
        // 故意打乱数组顺序：编号只看位置。
        s1.freeformItems = [f4, f2, vText, f3, aText, f1, logoCopy]
        s1.freeformGroups = [outer, inner]
        s1.hiddenMasterItems = [masterLogoID]
        for item in [f1, f2, f3, f4, logoCopy] { s1.upsertPhotoSlot(slotID: item.sourceSlotID, url: item.url, imageAspect: item.imageAspect) }
        // 别的模式里也有照片，同样不能带进模板。
        s1.templateItems = [photoItem(p[5], CGRect(x: 0, y: 0, width: 0.5, height: 0.5))]
        s1.stripItems = [photoItem(p[6], CGRect(x: 0, y: 0, width: 1, height: 1))]

        var s2 = CollageDocumentState()
        s2.mode = .template
        s2.useCustomGrid = true; s2.customCols = 2; s2.customRows = 2
        s2.background = .paper(.xuanWarm)
        s2.templateCornerRadius = 14; s2.templateStroke = .thin
        let cells = s2.activeTemplateSpec.cells
        var t0 = photoItem(p[4], cells[0]); t0.fitMode = .fit
        let t2 = photoItem(p[5], cells[2])
        s2.templateItems = [t0, nil, t2, nil]
        s2.upsertPhotoSlot(slotID: t0.sourceSlotID, url: t0.url, imageAspect: t0.imageAspect)
        s2.upsertPhotoSlot(slotID: t2.sourceSlotID, url: t2.url, imageAspect: t2.imageAspect)

        var s3 = CollageDocumentState()
        s3.mode = .strip
        s3.background = .image(backdrop)
        s3.stripSpacing = 20; s3.stripCornerRadius = 8
        s3.stripItems = [photoItem(p[6], .zero), photoItem(p[7], .zero), photoItem(p[8], .zero)]
        for item in s3.stripItems { s3.upsertPhotoSlot(slotID: item.sourceSlotID, url: item.url, imageAspect: item.imageAspect) }

        var masterState = CollageDocumentState()
        masterState.mode = .freeform
        var masterLogo = CollageItem(url: logo, frame: CGRect(x: 0.8, y: 0.9, width: 0.1, height: 0.05))
        masterLogo.id = masterLogoID
        masterLogo.imageAspect = 2
        masterState.freeformItems = [masterLogo, textItem(CollageTextLayer(text: "Studio"), CGRect(x: 0.05, y: 0.93, width: 0.2, height: 0.04))]
        masterState.upsertPhotoSlot(slotID: masterLogo.sourceSlotID, url: logo, imageAspect: 2)

        var project = CollageProject(state: s1)
        project.pages.append(CollagePage(state: s2))
        project.pages.append(CollagePage(state: s3))
        let master = CollagePage(name: "Studio", state: masterState)
        project.masters = [master]
        project.pages[0].masterID = master.id
        project.pages[2].masterID = master.id
        return TemplateFixture(project: project, texts: [vertical, arc], groups: [outer, inner], logo: logo, backdrop: backdrop)
    }

    /// 编号 -> 照片地址（已填入的相框）。
    private static func filledByNumber(_ project: CollageProject) -> [Int: String] {
        var map: [Int: String] = [:]
        for page in project.pages {
            for item in page.state.activeItems where !item.isPlaceholder && item.textLayer == nil {
                if let n = item.placeholderNumber { map[n] = item.url.path }
            }
        }
        return map
    }

    private static func numbers(_ project: CollageProject) -> [Int] {
        project.pages.flatMap { $0.state.activeItems.filter(\.isPlaceholder).compactMap(\.placeholderNumber) }.sorted()
    }

    static func verifyTemplates(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) {
        guard let window = ctrl.window, urls.count >= 9 else { check(false, "Template: fixtures"); return }
        let fm = FileManager.default
        let lang = (Locale.preferredLanguages.first ?? "xx").replacingOccurrences(of: "-", with: "_")
        let work = out.appendingPathComponent("template-work-\(lang)", isDirectory: true)
        try? fm.removeItem(at: work)
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)
        let imports = work.appendingPathComponent("imports", isDirectory: true)

        // ---- 0. 自动化测试不碰用户的模板库；之后用临时目录 ----
        check(CollageTemplateStore.shared == nil, "Template: the real library is never created in a test run")
        let store = CollageTemplateStore(root: work.appendingPathComponent("library", isDirectory: true))
        let savedTemplateStore = CollageTemplateStore.shared
        let savedDraftStore = CollageDraftStore.shared
        let draftStore = CollageDraftStore(root: work.appendingPathComponent("drafts", isDirectory: true),
                                           imports: work.appendingPathComponent("clips", isDirectory: true))
        CollageTemplateStore.shared = store
        CollageDraftStore.shared = draftStore
        defer {
            CollageTemplateStore.shared = savedTemplateStore
            CollageDraftStore.shared = savedDraftStore
        }
        UserDefaults.standard.removeObject(forKey: CollageFillOrder.matchKey)
        window.setContentSize(NSSize(width: 1320, height: 840))
        ctrl.present(photoURLs: urls)
        tspin(0.4)

        let fixture = templateFixture(photos: urls, work: work)
        let source = fixture.project

        // ---- 1. 从三页项目生成模板：照片都变空相框，其余原样 ----
        let build = CollageTemplateMaker.make(from: source)
        let made = build.project
        check(made.pages.count == 3 && made.masters.count == 1 && build.frameCount == 11,
              "Template: 3 pages + master become a template with 11 numbered frames (got \(build.frameCount))")
        check(made.pages[0].masterID == made.masters[0].id && made.pages[2].masterID == made.masters[0].id && made.pages[1].masterID == nil,
              "Template: master links are kept")
        let leftover = CollageTemplateMaker.referencedFiles(in: made).filter { CollageTemplateAsset.name(of: URL(fileURLWithPath: $0)) == nil }
        check(leftover.isEmpty, "Template: no real file path is left in the template project (\(leftover.count) found)")
        check(Set(build.assets.values.map(\.lastPathComponent)) == ["studio-logo.png", "backdrop.png"] && build.assets.count == 2,
              "Template: only master-page and backdrop images are carried as assets")
        let p1 = made.pages[0].state, o1 = source.pages[0].state
        let photosOnP1 = p1.freeformItems.filter { $0.textLayer == nil && $0.masterSourceID == nil }
        check(photosOnP1.count == 4 && photosOnP1.allSatisfy(\.isPlaceholder), "Template: every photo on the freeform page is an empty frame")
        func same(_ a: CollageItem, _ b: CollageItem) -> Bool {
            a.id == b.id && a.frame == b.frame && a.aspectLock == b.aspectLock && a.rotationDegrees == b.rotationDegrees
                && a.flipH == b.flipH && a.flipV == b.flipV && a.cornerRadius == b.cornerRadius && a.strokePreset == b.strokePreset
                && a.strokeColorHex == b.strokeColorHex && a.shadowEnabled == b.shadowEnabled && a.opacity == b.opacity
                && a.fitMode == b.fitMode && a.groupID == b.groupID && a.locked == b.locked
        }
        var kept = true
        for (a, b) in zip(o1.freeformItems, p1.freeformItems) where a.textLayer == nil && a.masterSourceID == nil { kept = kept && same(a, b) }
        check(kept && o1.freeformItems.count == p1.freeformItems.count, "Template: frame rect, ratio lock, rotation, flip, corners, stroke, shadow, opacity, crop mode and group are kept")
        check(p1.freeformItems.filter { $0.isPlaceholder }.allSatisfy { $0.contentScale == 1 && $0.contentOffset == .zero },
              "Template: the photo's own crop is dropped")
        check(p1.freeformGroups == o1.freeformGroups && p1.freeformGroups.contains { $0.parentID != nil },
              "Template: nested group structure is kept")
        let texts = p1.freeformItems.compactMap(\.textLayer)
        check(texts == o1.freeformItems.compactMap(\.textLayer) && texts.contains { $0.vertical } && texts.contains { $0.arc == 40 },
              "Template: vertical and arc text layers are kept as-is")
        check(p1.freeformItems.contains { $0.masterSourceID != nil && !$0.isPlaceholder } && p1.hiddenMasterItems == o1.hiddenMasterItems,
              "Template: a page-level copy of a master layer is kept")
        check(p1.background == o1.background && made.pages[1].state.background == .paper(.xuanWarm),
              "Template: backgrounds and paper are kept")
        check(p1.templateItems.allSatisfy { $0 == nil } && p1.stripItems.isEmpty && p1.photoSlots.count == 1,
              "Template: photos hidden in other modes are not carried")
        let p2 = made.pages[1].state
        check(p2.templateItems.count == 4 && p2.templateItems.allSatisfy { $0?.isPlaceholder == true }
              && p2.templateItems[0]?.fitMode == .fit && p2.templateCornerRadius == 14 && p2.templateStroke == .thin,
              "Template: grid cells (including empty ones) become frames and keep fit mode, corners and stroke")
        let p3 = made.pages[2].state
        check(p3.stripItems.count == 3 && p3.stripItems.allSatisfy(\.isPlaceholder) && p3.stripSpacing == 20, "Template: strip items become frames")
        check(made.masters[0].state.freeformItems.count == 2 && !made.masters[0].state.freeformItems[0].isPlaceholder,
              "Template: master-page image and text stay real")

        // ---- 2. 编号：先分页，再自上而下、自左而右 ----
        check(numbers(made) == Array(1...11), "Template: frames are numbered 1...11 without gaps")
        let n1 = p1.freeformItems.first { $0.frame.origin == CGPoint(x: 0.06, y: 0.08) }?.placeholderNumber
        let n2 = p1.freeformItems.first { $0.frame.origin == CGPoint(x: 0.55, y: 0.06) }?.placeholderNumber
        let n3 = p1.freeformItems.first { $0.frame.origin == CGPoint(x: 0.06, y: 0.60) }?.placeholderNumber
        let n4 = p1.freeformItems.first { $0.frame.origin == CGPoint(x: 0.55, y: 0.62) }?.placeholderNumber
        check([n1, n2, n3, n4] == [1, 2, 3, 4], "Template: page 1 reading order is top-left, top-right, bottom-left, bottom-right (\(String(describing: [n1, n2, n3, n4])))")
        check(p2.templateItems.compactMap { $0?.placeholderNumber } == [5, 6, 7, 8] && p3.stripItems.compactMap(\.placeholderNumber) == [9, 10, 11],
              "Template: numbering continues across pages in cell and list order")

        // ---- 3. 空相框导出透明、复制不报缺图；预览模式不画 ----
        var withPhoto = p1
        withPhoto.masterLayer = nil
        withPhoto.freeformItems.removeAll { $0.masterSourceID != nil }
        check(CollageRenderer.missingSourceURLs(in: withPhoto).isEmpty && CollageRenderer.renderFinalCGImage(state: withPhoto) != nil,
              "Template: empty frames are not reported as missing sources and the export renders")
        var clean = CollageDocumentState()
        clean.mode = .freeform; clean.canvasPreset = .r1x1; clean.background = .solid("#FFFFFF")
        var hole = CollageItem(url: CollageItem.placeholderURL, frame: CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.4))
        hole.placeholderNumber = 1; hole.rotationDegrees = 20; hole.flipH = true; hole.shadowEnabled = true; hole.opacity = 0.5
        clean.freeformItems = [hole, photoItem(urls[2], CGRect(x: 0.55, y: 0.55, width: 0.4, height: 0.4))]
        if let img = CollageRenderer.renderFinalCGImage(state: clean),
           let clear = CollageRenderer.renderFinalCGImage(state: clean, scope: .transparentCanvas) {
            func px(_ i: CGImage, _ fx: CGFloat, _ fy: CGFloat) -> [UInt8] {
                var p = [UInt8](repeating: 0, count: 4)
                let ctx = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                let x = Int(fx * CGFloat(i.width)), y = Int(fy * CGFloat(i.height))
                ctx.draw(i, in: CGRect(x: -x, y: -(i.height - 1 - y), width: i.width, height: i.height))
                return p
            }
            let white = px(img, 0.3, 0.3), alpha = px(clear, 0.3, 0.3), photo = px(clear, 0.75, 0.75)
            check(white[0] > 250 && white[1] > 250 && white[2] > 250 && alpha[3] == 0 && photo[3] == 255,
                  "Template: empty frames export as background (opaque) / fully transparent (PNG), photos untouched (\(white) \(alpha) \(photo))")
        } else { check(false, "Template: export render") }
        let thumb = CollageRenderer.renderFinalCGImage(state: clean, allowMissingFallback: true, thumbnail: true, showPlaceholders: true)
        let plainThumb = CollageRenderer.renderFinalCGImage(state: clean, allowMissingFallback: true, thumbnail: true)
        check(thumb != nil && plainThumb != nil && thumb!.dataProvider?.data != plainThumb!.dataProvider?.data,
              "Template: thumbnails show numbered frames only when asked")

        // ---- 4. 模板库：保存、缩略图、改名、更新、删除 ----
        var libraryRows = store.rows()
        check(libraryRows.isEmpty, "Template: library starts empty")
        guard let info = try? store.add(build, name: "  Wedding Classic  ") else { check(false, "Template: add"); return }
        check(info.name == "Wedding Classic" && info.frameCount == 11 && info.pageCount == 3, "Template: saved with trimmed name, frame and page count")
        libraryRows = store.rows()
        check(libraryRows.count == 1 && libraryRows[0].thumbnail.flatMap { NSImage(contentsOf: $0) }.map { $0.size.width > 10 } == true,
              "Template: thumbnail is generated")
        check((try? store.project(info.id)) == made, "Template: stored project reads back identical (Codable round trip)")
        let storeFiles = (try? fm.subpathsOfDirectory(atPath: store.root.path)) ?? []
        check(storeFiles.contains { $0.hasSuffix("assets/a001.png") } && !storeFiles.contains { urls.map(\.lastPathComponent).contains(($0 as NSString).lastPathComponent) },
              "Template: assets are copied inside the template folder, no photo files")
        check((try? store.rename(info.id, to: "Wedding Soft"))?.name == "Wedding Soft" && store.info(info.id)?.name == "Wedding Soft", "Template: rename")
        check((try? store.rename(info.id, to: "   ")) == nil, "Template: empty name is rejected")

        // ---- 5. 用模板新建：全部空相框，素材复制到导入目录 ----
        check(ctrl.newProject(fromTemplate: info.id, store: store, assetsDirectory: imports), "Template: new project from template opens")
        tspin(0.4)
        check(ctrl.pages.pageCount == 3 && ctrl.pages.project.masters.count == 1 && ctrl.pages.project.emptyFrameCount == 11,
              "Template: the new project has 3 pages, the master and 11 empty frames")
        check(ctrl.pages.project.pages.map(\.id) != made.pages.map(\.id) && ctrl.state.mode == .freeform && ctrl.state.emptyFrameCount == 4,
              "Template: new project gets fresh page ids and opens on page 1")
        let importedAssets = (try? fm.contentsOfDirectory(atPath: imports.path)) ?? []
        check(importedAssets.count == 2 && importedAssets.allSatisfy { $0.hasPrefix("tpl-") }, "Template: assets are copied out of the library (\(importedAssets.count))")
        let realMaster = ctrl.pages.project.masters[0].state.freeformItems[0].url
        check(fm.fileExists(atPath: realMaster.path) && realMaster.path.hasPrefix(imports.path), "Template: master image points at a real copied file")
        check(ctrl.draftInfo != nil && ctrl.draftInfo?.name == "Wedding Soft", "Template: the new project is a draft named after the template")
        if let id = ctrl.draftInfo?.id {
            tspin(0.3)
            _ = try? draftStore.flush()
            let loaded = try? draftStore.load(id)
            check(loaded?.draft.project?.emptyFrameCount == 11, "Template: empty frames survive the draft file and its validation")
        }
        check(ctrl.trayDock.photoURLs.count == 9, "Template: the photo tray keeps its photos for filling")
        ctrl.refreshAllUI()
        tspin(0.3)
        let libraryView = findLibrary(in: window.contentView)
        check(libraryView?.rows.count == 1, "Template: sidebar library lists the template")
        check(ctrl.trayDock.subviewsContain(title: L10n.t("tpl.fill", "按顺序填入")), "Template: the tray offers Fill in Order while frames are empty")

        // 编辑画布：有空相框时画出编号，预览成品时不画。
        let canvas = ctrl.canvasView
        canvas.fitCanvasToWindow()
        window.layoutIfNeeded()
        tspin(0.3)
        snapshotWindow(window, to: out.appendingPathComponent("template-new-\(lang).png"))
        let before = canvasBitmap(ctrl)
        canvas.isPreviewingFinal = true
        let previewing = canvasBitmap(ctrl)
        canvas.isPreviewingFinal = false
        check(before != nil && previewing != nil && before!.bitmapData != nil && !sameBitmap(before!, previewing!),
              "Template: edit canvas draws numbered frames, final preview does not")

        // ---- 6. 按顺序填入：不横竖匹配，按编号跨页 ----
        let tray = ctrl.trayDock.photoURLs
        let gather = { ctrl.pages.project }
        let result = ctrl.fillEmptyFramesInOrder(photos: nil, match: false)
        tspin(0.3)
        check(result == CollageFillOrder.Result(filled: 9, leftoverPhotos: 0, leftoverFrames: 2), "Template: 9 photos fill 9 of 11 frames (\(result))")
        let map = filledByNumber(gather())
        check((1...9).allSatisfy { map[$0] == tray[$0 - 1].path }, "Template: photos go in by frame number across pages, in tray order")
        check(numbers(gather()) == [10, 11], "Template: leftover frames 10 and 11 stay empty")
        let filled1 = ctrl.pages.project.pages[0].state.freeformItems.filter { $0.placeholderNumber == 2 }.first
        check(filled1?.flipH == true && filled1?.flipV == true && filled1?.fitMode == .fit && filled1?.opacity == 0.8
              && filled1?.contentScale == 1 && filled1?.aspectLock == .r3x4, "Template: a filled frame keeps flip, crop mode, opacity and ratio lock")
        check(ctrl.state.freeformItems.filter { $0.textLayer == nil && $0.masterSourceID == nil && !$0.isPlaceholder }.count == 4
              && ctrl.state.photoSlots.contains { $0.url == tray[0] }, "Template: the open page shows the photos and records them in its slot ledger")
        ctrl.performUndo()
        tspin(0.2)
        check(ctrl.pages.project.emptyFrameCount == 11 && ctrl.state.emptyFrameCount == 4, "Template: one undo empties every frame again")
        ctrl.performRedo()
        tspin(0.2)
        check(ctrl.pages.project.emptyFrameCount == 2 && ctrl.state.emptyFrameCount == 0, "Template: redo fills them again")
        ctrl.canvasView.fitCanvasToWindow()
        tspin(0.3)
        snapshotWindow(window, to: out.appendingPathComponent("template-filled-\(lang).png"))
        // 已经用过的照片不会再被「全部」重复使用。
        check(ctrl.photosForFillInOrder() == [], "Template: photos already placed are skipped when filling from the whole tray")
        let again = ctrl.fillEmptyFramesInOrder()
        check(again.filled == 0 && ctrl.pages.project.emptyFrameCount == 2, "Template: nothing is filled when every photo is already used")
        let extra = ctrl.fillEmptyFramesInOrder(photos: [urls[0], urls[1], urls[2]], match: false)
        check(extra == CollageFillOrder.Result(filled: 2, leftoverPhotos: 1, leftoverFrames: 0) && ctrl.pages.project.emptyFrameCount == 0,
              "Template: an explicit selection can reuse photos; leftover photos are reported (\(extra))")
        // 两步填入，两次撤销。再撤销一次就会回到用模板新建之前的项目（见 UndoDelete 自测）。
        ctrl.performUndo(); ctrl.performUndo()
        tspin(0.2)
        check(ctrl.pages.project.emptyFrameCount == 11, "Template: two undos return to the untouched template")

        // ---- 7. 横竖匹配（纯排序逻辑，用已知比例） ----
        let slotsA: [CGFloat] = [1.5, 0.67, 1.5, 0.67]
        let photosA: [CGFloat] = [0.67, 1.5, 0.67, 1.5]
        let plain = CollageFillOrder.assign(slotAspects: slotsA, photoAspects: photosA, match: false).map(\.photo)
        let matched = CollageFillOrder.assign(slotAspects: slotsA, photoAspects: photosA, match: true).map(\.photo)
        check(plain == [0, 1, 2, 3] && matched == [1, 0, 3, 2], "Template: orientation match puts landscape in landscape frames (\(matched)); off keeps order (\(plain))")
        check(CollageFillOrder.assign(slotAspects: [1.5, 1.5], photoAspects: [0.67, 0.67, 1.0], match: true).map(\.photo) == [2, 0],
              "Template: squares fit anywhere, otherwise order is kept when no match exists")
        check(CollageFillOrder.assign(slotAspects: [1.5, 0.67, 1.5], photoAspects: [0.67, 1.5], match: true).count == 2,
              "Template: match never fills more frames than photos")
        var matchProject = CollageTemplateMaker.instantiate(CollageTemplateMaker.make(from: source).project) { _ in nil }
        matchProject.pages = [matchProject.pages[0]]
        var aspects: [URL: CGFloat] = [:]
        let order = [urls[0], urls[2], urls[4], urls[3]]    // 竖 横 横 竖
        for u in order { aspects[u] = CollageRenderer.imageAspect(for: u) }
        // 页 1 的四个相框：横、竖、横、横（按编号）。
        var shaped = matchProject.pages[0].state
        for i in shaped.freeformItems.indices where shaped.freeformItems[i].isPlaceholder {
            switch shaped.freeformItems[i].placeholderNumber {
            case 1, 3, 4: shaped.freeformItems[i].frame = CGRect(x: shaped.freeformItems[i].frame.minX, y: shaped.freeformItems[i].frame.minY, width: 0.4, height: 0.2)
            default: shaped.freeformItems[i].frame = CGRect(x: shaped.freeformItems[i].frame.minX, y: shaped.freeformItems[i].frame.minY, width: 0.2, height: 0.4)
            }
        }
        matchProject.pages[0].state = shaped
        var onProject = matchProject, offProject = matchProject
        let on = CollageFillOrder.fill(&onProject, photos: order, match: true, aspect: { aspects[$0] ?? 1 })
        let off = CollageFillOrder.fill(&offProject, photos: order, match: false, aspect: { aspects[$0] ?? 1 })
        let onMap = filledByNumber(onProject), offMap = filledByNumber(offProject)
        check(on.filled == 4 && off.filled == 4 && (1...4).map({ offMap[$0] }) == order.map(\.path), "Template: off fills strictly in tray order")
        // 相框 1、3、4 横，2 竖：开启匹配时横框拿横图，竖框拿竖图，最后一张没有同向的就按顺序。
        check(onMap[1] == urls[2].path && onMap[2] == urls[0].path && onMap[3] == urls[4].path && onMap[4] == urls[3].path,
              "Template: on, the portrait frame gets a portrait photo and landscape frames get landscape ones")

        // ---- 8. 单文件导出：不含任何照片，能原样导入 ----
        let fileURL = work.appendingPathComponent("Wedding.flipiclayout")
        do { try ctrl.exportTemplate(info.id, to: fileURL, store: store) } catch { check(false, "Template: export file \(error)") }
        let fileData = (try? Data(contentsOf: fileURL)) ?? Data()
        check(fileData.count > 500 && fileData.prefix(8) == Data("bplist00".utf8), "Template: export is one binary property list file (\(fileData.count) bytes)")
        let leaked = contains(fileData, anyOf: Array(urls.prefix(10)))
        check(leaked == nil, "Template: the exported file contains no photo bytes or photo names (found: \(leaked ?? "none"))")
        let logoBytes = (try? Data(contentsOf: fixture.logo)) ?? Data()
        check(!logoBytes.isEmpty && fileData.range(of: logoBytes) != nil, "Template: the scan does see the master logo (positive control)")
        let other = CollageTemplateStore(root: work.appendingPathComponent("library-two", isDirectory: true))
        do {
            let imported = try other.importFile(fileData)
            check(imported.name == "Wedding Soft" && imported.frameCount == 11 && imported.id != info.id, "Template: import creates a new entry with the same name")
            check((try? other.project(imported.id)) == (try? store.project(info.id)), "Template: imported project equals the exported one")
            let a = try Data(contentsOf: store.root.appendingPathComponent(info.id.uuidString + "/assets/a001.png"))
            let b = try Data(contentsOf: other.root.appendingPathComponent(imported.id.uuidString + "/assets/a001.png"))
            check(a == b && other.rows().first?.thumbnail != nil, "Template: imported assets and thumbnail match")
            let reopened = try other.instantiate(imported.id, assetsDirectory: work.appendingPathComponent("imports-two"))
            check(reopened.project.emptyFrameCount == 11, "Template: an imported template makes a working project")
        } catch { check(false, "Template: import round trip \(error)") }
        check(ctrl.importTemplateFile(fileURL, store: store) && store.rows().count == 2, "Template: window import adds the file to the library")

        // ---- 9. 版本与损坏 ----
        var future = (try? CollageTemplateFile.decode(fileData)) ?? CollageTemplateFile(name: "x", created: Date(), project: made, assets: [:])
        future.version = CollageTemplateFile.currentVersion + 1
        let futureData = (try? future.encoded()) ?? Data()
        do { _ = try CollageTemplateFile.decode(futureData); check(false, "Template: a future version is rejected") }
        catch { check((error as? CollageTemplateFile.Failure) == .newerVersion && !error.localizedDescription.isEmpty, "Template: a future version is rejected with a friendly message (\(error.localizedDescription))") }
        check((try? other.importFile(futureData)) == nil && other.rows().count == 1, "Template: a rejected import adds nothing to the library")
        do { _ = try CollageTemplateFile.decode(Data("hello".utf8)); check(false, "Template: junk rejected") }
        catch { check((error as? CollageTemplateFile.Failure) == .notTemplate, "Template: a non-template file is rejected") }
        var evil = future; evil.version = 1; evil.assets = ["../escape.png": Data([1])]
        do { _ = try CollageTemplateFile.decode(try evil.encoded()); check(false, "Template: unsafe asset name rejected") }
        catch { check((error as? CollageTemplateFile.Failure) == .damaged, "Template: asset names that escape the folder are rejected") }
        var stray = future; stray.version = 1
        stray.project.pages[0].state.freeformItems.append(photoItem(urls[0], CGRect(x: 0, y: 0, width: 0.1, height: 0.1)))
        do { _ = try CollageTemplateFile.decode(try stray.encoded()); check(false, "Template: file with a real photo path rejected") }
        catch { check((error as? CollageTemplateFile.Failure) == .damaged, "Template: a file that smuggles a real photo path is rejected") }

        // ---- 10. 草稿：创建副本互相独立 ----
        ctrl.present(photoURLs: urls, initialCanvasURLs: Array(urls.prefix(4)))
        tspin(0.3)
        ctrl.pages.addPage()
        ctrl.checkpoint()
        tspin(0.2)
        _ = try? draftStore.flush()
        if let origID = ctrl.draftInfo?.id {
            let origState = try? draftStore.load(origID).draft
            do {
                let copy = try draftStore.duplicate(origID)
                check(copy.id != origID && copy.name == L10n.f("draft.copyName", "%@ 副本", origState?.info.name ?? ""), "Draft: copy has its own id and name (\(copy.name))")
                check(copy.pageCount == origState?.info.pageCount, "Draft: copy keeps the page count")
                try ctrl.resumeDraft(copy.id, from: nil)
                tspin(0.3)
                check(ctrl.draftInfo?.id == copy.id && ctrl.pages.pageCount == 2, "Draft: the copy opens in the editor")
                check(ctrl.photoBoxURLs == origState?.photos, "Draft: the copy keeps the photo tray")
                var edited = ctrl.pages.project.pages[0].state
                edited.background = .solid("#123456")
                ctrl.pages.select(ctrl.pages.project.pages[0].id)
                var cur = ctrl.state
                cur.background = edited.background
                cur.freeformItems = []
                cur.templateItems = Array<CollageItem?>(repeating: nil, count: cur.templateItems.count)
                ctrl.commitState(cur, actionName: "edit copy")
                ctrl.checkpoint()
                _ = try draftStore.flush()
                let origAfter = try draftStore.load(origID).draft
                let copyAfter = try draftStore.load(copy.id).draft
                check(origAfter.state == origState?.state && origAfter.project == origState?.project,
                      "Draft: editing the copy leaves the original untouched")
                check(copyAfter.state.background == .solid("#123456") && copyAfter.state != origAfter.state, "Draft: the copy holds the edit")
            } catch { check(false, "Draft: copy flow \(error)") }

            // ---- 11. 用这个排版新建（不进模板库） ----
            let rowsBefore = store.rows().count
            if let layout = try? draftStore.load(origID).draft {
                let project = layout.project ?? CollageProject(state: layout.state)
                let opened = ctrl.newProject(layoutOf: project, name: layout.info.name)
                tspin(0.3)
                check(opened && ctrl.pages.project.emptyFrameCount > 0 && ctrl.pages.pageCount == project.pages.count,
                      "Draft: New from This Layout opens a project with empty frames and the same page count")
                let stillPhotos = ctrl.pages.project.allStates.flatMap(\.activeItems).filter { !$0.isPlaceholder && $0.textLayer == nil }
                check(stillPhotos.isEmpty && store.rows().count == rowsBefore, "Draft: no photo is carried over and the library is unchanged")
                check(ctrl.draftInfo?.id != origID && (try? draftStore.load(origID).draft.state) == origState?.state, "Draft: the original draft is still intact")
            } else { check(false, "Draft: load original") }
        } else { check(false, "Draft: no draft id") }

        // ---- 12. 导出面板的空相框提醒（不阻止导出） ----
        _ = ctrl.newProject(fromTemplate: info.id, store: store, assetsDirectory: imports)
        tspin(0.3)
        let panel = CollageExportPanel(selection: nil, source: nil, last: nil, controller: ctrl)
        check(!panel.emptyHint.isHidden && panel.emptyHint.stringValue.contains("4"),
              "Export: the sheet warns about empty frames (\(panel.emptyHint.stringValue))")
        check(panel.emptyFramesInOutput == 4, "Export: warning counts the frames on the page being exported")
        ctrl.fillEmptyFramesInOrder(photos: urls, match: false)
        tspin(0.2)
        let full = CollageExportPanel(selection: nil, source: nil, last: nil, controller: ctrl)
        check(full.emptyHint.isHidden && full.emptyFramesInOutput == 0, "Export: no warning once the page is full")

        // ---- 13. 库里的管理动作 ----
        _ = ctrl.newProject(fromTemplate: info.id, store: store, assetsDirectory: imports)
        var tighter = ctrl.state
        if let i = tighter.freeformItems.firstIndex(where: \.isPlaceholder) { tighter.freeformItems.remove(at: i) }
        ctrl.commitState(tighter, actionName: "drop frame")
        check(ctrl.updateTemplateFromCurrent(info.id, store: store) && store.info(info.id)?.frameCount == 10,
              "Template: update from current collage replaces the layout")
        let rowCount = store.rows().count
        ctrl.deleteTemplate(info.id, store: store)
        check(store.rows().count == rowCount - 1 && store.info(info.id) == nil
              && !fm.fileExists(atPath: store.root.appendingPathComponent(info.id.uuidString).path), "Template: delete removes the template folder")
        check(ctrl.pages.pageCount == 3 && ctrl.pages.project.masters.first.map { fm.fileExists(atPath: $0.state.freeformItems[0].url.path) } == true,
              "Template: a collage made earlier still works after its template is deleted")

        // ---- 14. 旧草稿兼容 ----
        let plainItem = CollageItem(url: urls[0], frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        if let data = try? PropertyListEncoder().encode(plainItem),
           let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] {
            check(dict["placeholderNumber"] == nil && (try? PropertyListDecoder().decode(CollageItem.self, from: data)) == plainItem,
                  "Template: items without the new field encode and decode as before")
        } else { check(false, "Template: legacy item round trip") }

        // ---- 15. 截图：模板库和草稿浏览窗口 ----
        for n in 0..<2 {   // 让库里有几个比例和底色不同的模板
            var vb = CollageTemplateMaker.make(from: source)
            let preset: CollageCanvasPreset = n == 0 ? .r3x4 : .r1x1
            let tint = n == 0 ? "#DCE6EE" : "#EEDCDC"
            vb.project.pages[0].state.canvasPreset = preset
            vb.project.pages[0].state.background = .solid(tint)
            vb.preview.pages[0].state.canvasPreset = preset
            vb.preview.pages[0].state.background = .solid(tint)
            _ = try? store.add(vb, name: n == 0 ? "Seaside Pair" : "Studio Album")
        }
        ctrl.present(photoURLs: urls, initialCanvasURLs: urls)
        tspin(0.3)
        ctrl.refreshAllUI()
        window.layoutIfNeeded()
        tspin(0.5)
        snapshotWindow(window, to: out.appendingPathComponent("template-library-\(lang).png"))
        CollageDraftBrowser.shared.show()
        tspin(1.4)
        if let w = CollageDraftBrowser.shared.window {
            snapshotWindow(w, to: out.appendingPathComponent("template-drafts-\(lang).png"))
            let menuTitles = draftMenuTitles(CollageDraftBrowser.shared)
            NSLog("COLLAGETEST draft menu: %@", menuTitles.joined(separator: " | "))
            check(menuTitles.contains(L10n.t("draft.makeCopy", "创建副本")) && menuTitles.contains(L10n.t("tpl.useLayout", "用这个排版新建"))
                  && menuTitles.contains(L10n.t("tpl.save", "存为我的模板…")), "Draft: right-click menu offers copy, new from layout and save as template (\(menuTitles.count) items)")
            w.orderOut(nil)
        }
        UserDefaults.standard.removeObject(forKey: CollageFillOrder.matchKey)
    }

    private static func findLibrary(in view: NSView?) -> CollageTemplateLibraryView? {
        guard let view else { return nil }
        if let found = view as? CollageTemplateLibraryView { return found }
        for sub in view.subviews { if let found = findLibrary(in: sub) { return found } }
        return nil
    }

    private static func canvasBitmap(_ ctrl: CollageWindowController) -> NSBitmapImageRep? {
        let v = ctrl.canvasView
        ctrl.window?.layoutIfNeeded()
        tspin(0.2)
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep
    }

    private static func sameBitmap(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Bool {
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh, let da = a.bitmapData, let db = b.bitmapData else { return false }
        return memcmp(da, db, a.bytesPerRow * a.pixelsHigh) == 0
    }

    private static func draftMenuTitles(_ browser: CollageDraftBrowser) -> [String] {
        guard let content = browser.window?.contentView else { return [] }
        func cells(_ v: NSView) -> [CollageDraftCell] {
            (v as? CollageDraftCell).map { [$0] } ?? v.subviews.flatMap(cells)
        }
        return cells(content).first?.menu?.items.map(\.title).filter { !$0.isEmpty } ?? []
    }
}

private extension NSView {
    func subviewsContain(title: String) -> Bool {
        if let b = self as? NSButton, b.title == title, !b.isHidden { return true }
        return subviews.contains { $0.subviewsContain(title: title) }
    }
}
