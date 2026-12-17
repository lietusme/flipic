import AppKit
import PDFKit

/// `--printtest <outDir> <folder>` 自动化 + 视觉自测：
/// 验证单张与多张（5 张）分页打印、每页 1/2/4 张排版、适应/铺满、自动旋转、文件名标注、
/// 未保存旋转继承、打印附件面板 UI、以及 ⌘P 菜单绑定无冲突；导出真实 PDF 并光栅化核验。
enum PhotoPrintSelfTest {
    private static var passCount = 0
    private static var failCount = 0

    private static func check(_ ok: Bool, _ msg: String) {
        if ok {
            passCount += 1
            NSLog("PRINTTEST PASS: %@", msg)
        } else {
            failCount += 1
            NSLog("PRINTTEST FAIL: %@", msg)
        }
    }

    static func run(outDir: String, folder: String) {
        passCount = 0
        failCount = 0

        let fm = FileManager.default
        let out = URL(fileURLWithPath: outDir)
        try? fm.createDirectory(at: out, withIntermediateDirectories: true)

        let dir = URL(fileURLWithPath: folder)
        let files = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .filter { !Video.isVideo($0) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        // 1. ⌘P 菜单绑定与快捷键保留校验
        let cmdP = KeyCombo(keyCode: 35, mods: .command, chars: "p")
        check(Shortcuts.isReserved(cmdP), "⌘P is reserved in Shortcuts")
        check(Shortcuts.owner(of: cmdP) == nil, "⌘P has zero shortcut conflict")
        var foundPrintMenu = false
        if let main = NSApp.mainMenu {
            for top in main.items {
                for it in top.submenu?.items ?? [] {
                    if it.action == #selector(ViewerViewController.printPhotos(_:)),
                       it.keyEquivalent.lowercased() == "p",
                       it.keyEquivalentModifierMask == .command {
                        foundPrintMenu = true
                    }
                }
            }
        }
        check(foundPrintMenu, "File -> Print (⌘P) menu item wired")

        // 2. 准备 5 张测试项（含一张未保存顺时针 90° 旋转）
        check(files.count >= 4, "found >=4 printable fixture images (got \(files.count))")
        let items: [PhotoPrinter.Item] = files.enumerated().map { idx, u in
            PhotoPrinter.Item(url: u, rotationTurns: idx == 1 ? 1 : 0)
        }

        // 3. 单张自动纸张方向
        if let first = items.first {
            let singleInfo = PhotoPrinter.makePrintInfo(for: [first])
            check(singleInfo.orientation == .landscape, "single landscape photo auto-selects landscape orientation")
            renderAndVerify(
                name: "01-single-1up",
                items: [first],
                perPage: 1,
                fill: false,
                autoRotate: true,
                showFilename: false,
                margin: .standard,
                orientation: singleInfo.orientation,
                expectedPages: 1,
                out: out
            )
        }

        // 4. 多选 4 张/页 + 文件名（5 张应出 2 页：第 1 页 4 张，第 2 页 1 张，拼版默认正向不横躺）
        let multiItems = items.count >= 5 ? Array(items.prefix(5)) : (items + Array(items.prefix(max(0, 5 - items.count))))
        check(multiItems.count == 5, "prepared 5-photo multi-select batch")

        renderAndVerify(
            name: "02-multi-4up-names",
            items: multiItems,
            perPage: 4,
            fill: false,
            autoRotate: false,
            showFilename: true,
            margin: .standard,
            orientation: .portrait,
            expectedPages: 2,
            out: out
        )

        // 5. 多选 2 张/页 + 铺满裁切 + 窄边距（5 张应出 3 页）
        renderAndVerify(
            name: "03-multi-2up-fill",
            items: multiItems,
            perPage: 2,
            fill: true,
            autoRotate: false,
            showFilename: true,
            margin: .narrow,
            orientation: .portrait,
            expectedPages: 3,
            out: out
        )

        // 6. 多选 1 张/页（5 张应出 5 页，第 2 张带 90° 临时旋转）
        renderAndVerify(
            name: "04-multi-1up",
            items: multiItems,
            perPage: 1,
            fill: false,
            autoRotate: true,
            showFilename: false,
            margin: .borderless,
            orientation: .landscape,
            expectedPages: 5,
            out: out
        )

        // 7. 附件面板渲染与协议检查
        let pi = PhotoPrinter.makePrintInfo(for: multiItems)
        let pv = PhotoPrintView(items: multiItems, printInfo: pi, perPage: 4, fillCell: false,
                                autoRotate: true, showFilename: true, marginStyle: .standard)
        let acc = PhotoPrintAccessoryController(printView: pv, isMulti: true)
        let accView = acc.view
        check(acc.keyPathsForValuesAffectingPreview().contains("perPage"), "accessory reports perPage preview keyPath")
        check(acc.localizedSummaryItems().count == 2, "accessory reports 2 localized summary items")
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 220),
                           styleMask: [.titled], backing: .buffered, defer: false)
        win.contentView?.addSubview(accView)
        if let cv = win.contentView {
            NSLayoutConstraint.activate([
                accView.topAnchor.constraint(equalTo: cv.topAnchor),
                accView.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
                accView.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
                accView.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
            ])
        }
        win.layoutIfNeeded()
        snapshotWindow(win, to: out.appendingPathComponent("05-print-accessory.png"))

        // 8. 预热速度与即时 Loading HUD 渲染校验
        let t0 = CFAbsoluteTimeGetCurrent()
        let preloaded = PhotoPrinter.preloadFastPreviews(for: multiItems, maxPixel: 1200)
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        let uniqueCount = Set(multiItems.map(PhotoPrinter.previewCacheKey)).count
        check(preloaded.count == uniqueCount, "preloaded all \(uniqueCount) unique fast previews (got \(preloaded.count), \(String(format: "%.1f", ms)) ms)")

        let hudWin = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 110),
                              styleMask: [.titled], backing: .buffered, defer: false)
        hudWin.appearance = NSAppearance(named: .darkAqua)
        let hud = PrintPrepHUD(text: L10n.f("print.preparingCount", "正在准备打印 %d 张照片…", 5))
        hud.translatesAutoresizingMaskIntoConstraints = false
        hudWin.contentView?.addSubview(hud)
        if let cv = hudWin.contentView {
            NSLayoutConstraint.activate([
                hud.centerXAnchor.constraint(equalTo: cv.centerXAnchor),
                hud.centerYAnchor.constraint(equalTo: cv.centerYAnchor),
            ])
        }
        hudWin.layoutIfNeeded()
        snapshotWindow(hudWin, to: out.appendingPathComponent("06-print-prep-hud.png"))

        NSLog("PRINTTEST summary: pass=%d fail=%d", passCount, failCount)
        NSApp.terminate(nil)
        exit(failCount == 0 ? 0 : 1)
    }

    private static func renderAndVerify(
        name: String,
        items: [PhotoPrinter.Item],
        perPage: Int,
        fill: Bool,
        autoRotate: Bool,
        showFilename: Bool,
        margin: PhotoPrinter.MarginStyle,
        orientation: NSPrintInfo.PaperOrientation,
        expectedPages: Int,
        out: URL
    ) {
        let pi = PhotoPrinter.makePrintInfo(for: items)
        pi.paperSize = NSSize(width: 595, height: 842) // A4
        pi.orientation = orientation
        let view = PhotoPrintView(
            items: items, printInfo: pi, perPage: perPage,
            fillCell: fill, autoRotate: autoRotate, showFilename: showFilename, marginStyle: margin
        )
        var range = NSRange(location: 0, length: 0)
        let knows = view.knowsPageRange(&range)
        check(knows && range.location == 1 && range.length == expectedPages,
              "\(name) knowsPageRange=1...\(expectedPages) (got \(range.location)...\(range.length))")

        let pdfURL = out.appendingPathComponent("\(name).pdf")
        try? FileManager.default.removeItem(at: pdfURL)
        pi.jobDisposition = .save
        pi.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = pdfURL
        let op = NSPrintOperation(view: view, printInfo: pi)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        let ran = op.run()
        let data = (try? Data(contentsOf: pdfURL)) ?? Data()

        let head = String(data: data.prefix(5), encoding: .ascii) ?? ""
        let doc = PDFDocument(data: data)
        check(ran && head == "%PDF-" && doc?.pageCount == expectedPages,
              "\(name) multi-page print PDF ok (ran=\(ran), bytes=\(data.count), pages=\(doc?.pageCount ?? -1))")

        // 光栅化第 1 页（及第 2 页若有）为 PNG 供肉眼核验
        if let doc {
            for pIdx in 0..<min(doc.pageCount, 2) {
                guard let page = doc.page(at: pIdx) else { continue }
                let pb = page.bounds(for: .mediaBox)
                let scale: CGFloat = 2.0
                let thumb = page.thumbnail(of: NSSize(width: pb.width * scale, height: pb.height * scale), for: .mediaBox)
                if let tiff = thumb.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: out.appendingPathComponent("\(name)-p\(pIdx + 1).png"), options: .atomic)
                }
            }
        }
    }

    private static func snapshotWindow(_ window: NSWindow, to url: URL) {
        window.layoutIfNeeded()
        guard let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        guard bounds.width > 1, bounds.height > 1,
              let fgRep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: fgRep)
        let outRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: fgRep.pixelsWide, pixelsHigh: fgRep.pixelsHigh,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        outRep.size = bounds.size
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: outRep) {
            NSGraphicsContext.current = ctx
            window.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSColor.windowBackgroundColor.setFill()
                NSRect(origin: .zero, size: bounds.size).fill()
            }
            let fgImg = NSImage(size: bounds.size)
            fgImg.addRepresentation(fgRep)
            fgImg.draw(in: NSRect(origin: .zero, size: bounds.size), from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        NSGraphicsContext.restoreGraphicsState()
        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: url, options: .atomic)
        }
    }
}
