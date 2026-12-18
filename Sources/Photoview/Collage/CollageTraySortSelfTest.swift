import AppKit
import ImageIO
import UniformTypeIdentifiers

extension CollageSelfTest {
    /// 托盘排序、托盘高度、大图预览、复制清晰度。
    @MainActor static func verifyTraySort(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) async {
        guard QuietTest.on, ctrl.imagePasteboard.name != NSPasteboard.general.name,
              let window = ctrl.window, urls.count >= 3 else {
            check(false, "TraySort: isolated pasteboard or fixtures missing"); return
        }
        func record(_ pass: Bool, _ name: String) { check(pass, "TraySort: " + name) }
        func wait(_ seconds: Double = 8, _ ready: () -> Bool) async -> Bool {
            let limit = Date().addingTimeInterval(seconds)
            while !ready(), Date() < limit { try? await Task.sleep(nanoseconds: 30_000_000) }
            return ready()
        }
        func nap(_ seconds: Double = 0.15) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        let defaults = UserDefaults.standard
        let board = ctrl.imagePasteboard
        let dock = ctrl.trayDock
        let canvas = ctrl.canvasView
        defer {
            defaults.removeObject(forKey: CollageTraySort.sortKey)
            defaults.removeObject(forKey: CollageTraySort.ascendingKey)
            defaults.removeObject(forKey: CollageTraySort.heightKey)
            defaults.removeObject(forKey: CollageCopyScale.key)
            CollageCopyScale.maxPixelsOverride = nil
            board.clearContents()
        }
        defaults.removeObject(forKey: CollageTraySort.sortKey)
        defaults.removeObject(forKey: CollageTraySort.ascendingKey)
        defaults.removeObject(forKey: CollageTraySort.heightKey)
        defaults.removeObject(forKey: CollageCopyScale.key)

        // ---- 夹具：真实 EXIF 拍摄时间，文件名顺序与时间顺序刻意相反 ----
        let fm = FileManager.default
        let dir = out.appendingPathComponent("tray-sort-fixture", isDirectory: true)
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        func makeJPEG(_ name: String, exifDate: String?) -> URL {
            let url = dir.appendingPathComponent(name)
            let w = 96, h = 64
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.7, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
            var props: [CFString: Any] = [:]
            if let exifDate { props[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: exifDate] }
            CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
            CGImageDestinationFinalize(dest)
            return url
        }
        let f10 = makeJPEG("IMG_10.jpg", exifDate: "2024:05:01 10:00:00")
        let f2 = makeJPEG("IMG_2.jpg", exifDate: "2024:05:03 09:00:00")
        let f1 = makeJPEG("IMG_1.jpg", exifDate: "2024:04:30 18:30:00")
        let f33 = makeJPEG("IMG_33.jpg", exifDate: nil)
        var comps = DateComponents(year: 2024, month: 5, day: 2, hour: 12)
        comps.timeZone = TimeZone.current
        if let mtime = Calendar.current.date(from: comps) {
            try? fm.setAttributes([.modificationDate: mtime, .creationDate: mtime], ofItemAtPath: f33.path)
        }
        let added = [f10, f2, f1, f33]
        func names(_ list: [URL]) -> [String] { list.map { $0.deletingPathExtension().lastPathComponent } }

        // ---- 纯排序逻辑 ----
        let natural = CollageTraySort.sorted(added, by: .name, ascending: true, dates: [:])
        record(names(natural) == ["IMG_1", "IMG_2", "IMG_10", "IMG_33"], "natural numeric order IMG_2 < IMG_10 (\(names(natural)))")
        record(names(CollageTraySort.sorted(added, by: .name, ascending: false, dates: [:])) == ["IMG_33", "IMG_10", "IMG_2", "IMG_1"],
               "name descending")
        record(CollageTraySort.sorted(added, by: .added, ascending: true, dates: [:]) == added &&
               CollageTraySort.sorted(added, by: .added, ascending: false, dates: [:]) == added.reversed(),
               "insertion order and its reverse")
        let exif = CollageTraySort.captureDate(of: f10), file = CollageTraySort.captureDate(of: f33)
        var c = Calendar.current.dateComponents([.year, .month, .day, .hour], from: exif ?? .distantPast)
        record(c.year == 2024 && c.month == 5 && c.day == 1 && c.hour == 10, "EXIF DateTimeOriginal is read")
        c = Calendar.current.dateComponents([.year, .month, .day], from: file ?? .distantPast)
        record(c.year == 2024 && c.month == 5 && c.day == 2, "file date is the fallback without EXIF")

        // ---- 托盘：默认文件名，随后切换并记住 ----
        ctrl.present(photoURLs: added)
        window.layoutIfNeeded()
        record(dock.sortMode == .name && dock.sortAscending && names(dock.photoURLs) == ["IMG_1", "IMG_2", "IMG_10", "IMG_33"],
               "default is file name ascending")
        record(ctrl.photoBoxURLs == added, "the box keeps insertion order underneath")
        dock.setSort(.added, ascending: true)
        record(dock.photoURLs == added, "tray follows insertion order")
        dock.setSort(.captureDate, ascending: true)
        let resolved = await wait { !dock.datesPending && names(dock.photoURLs) == ["IMG_1", "IMG_10", "IMG_33", "IMG_2"] }
        record(resolved, "capture time order read off the main thread (\(names(dock.photoURLs)))")
        dock.setSort(.captureDate, ascending: false)
        record(names(dock.photoURLs) == ["IMG_2", "IMG_33", "IMG_10", "IMG_1"], "capture time descending")
        let saved = CollageTraySort.saved
        record(saved.sort == .captureDate && !saved.ascending, "sort choice is persisted")
        // 排序后选中项跟着文件走。
        dock.setSort(.name, ascending: true)
        window.layoutIfNeeded()
        if let card = dock.visibleCards[2], let down = event(.leftMouseDown, card, window), let up = event(.leftMouseUp, card, window) {
            window.sendEvent(down); window.sendEvent(up)
        }
        record(names(dock.selectedURLs) == ["IMG_10"], "click selects the card")
        dock.setSort(.name, ascending: false)
        record(names(dock.selectedURLs) == ["IMG_10"] && dock.selectedIndices == IndexSet(integer: 1), "selection follows the file after re-sort")
        dock.setSort(.name, ascending: true)

        // ---- 一百五十张的速度 ----
        let many = (0..<155).map { URL(fileURLWithPath: "/nonexistent/IMG_\(($0 * 37) % 155).jpg") }
        let started = Date()
        for mode in CollageTraySort.allCases {
            _ = CollageTraySort.sorted(many, by: mode, ascending: true, dates: [:])
        }
        let big = (0..<2000).map { URL(fileURLWithPath: "/nonexistent/IMG_\(($0 * 7919) % 2000).jpg") }
        let bigSorted = CollageTraySort.sorted(big, by: .name, ascending: true, dates: [:])
        record(Date().timeIntervalSince(started) < 1.0 && names(Array(bigSorted.prefix(3))) == ["IMG_0", "IMG_1", "IMG_2"],
               "sorting 2000 names stays fast")

        // ---- 托盘高度 ----
        window.setContentSize(NSSize(width: 1280, height: 900))
        window.layoutIfNeeded()
        dock.setTrayHeight(118)
        window.layoutIfNeeded()
        let shortFrame = dock.frame.height
        let shortCard = dock.visibleCards.values.first?.frame.height ?? 0
        snapshotWindow(window, to: out.appendingPathComponent("tray-short.png"))
        dock.setTrayHeight(260)
        window.layoutIfNeeded()
        dock.layoutSubtreeIfNeeded()
        let tallCard = dock.visibleCards.values.first?.frame.height ?? 0
        record(shortFrame == 118 && abs(dock.frame.height - 260) < 1 && tallCard > shortCard * 2.2,
               "tray grows and thumbnails scale (card \(Int(shortCard)) -> \(Int(tallCard)))")
        record(defaults.double(forKey: CollageTraySort.heightKey) == 260 && dock.heightPreference == 260, "tray height is persisted")
        let wide = dock.visibleCards.values.first.map { $0.frame.width } ?? 0
        record(wide > 78, "card width scales with height (\(Int(wide)))")
        let thumbRaised = await wait { dock.visibleCards.values.allSatisfy { $0.thumbPixel >= 400 } }
        record(thumbRaised, "thumbnails request a larger decode when tall")
        snapshotWindow(window, to: out.appendingPathComponent("tray-tall.png"))
        dock.setTrayHeight(9999)
        record(dock.heightPreference == CollageTrayDockView.maxHeight, "height clamps to the maximum")
        dock.setTrayHeight(10)
        record(dock.heightPreference == CollageTrayDockView.minHeight, "height clamps to the minimum")
        // 小窗口里画布仍可用。
        dock.setTrayHeight(CollageTrayDockView.maxHeight)
        window.setContentSize(NSSize(width: 1060, height: 640))
        window.layoutIfNeeded()
        await nap(0.1)
        window.layoutIfNeeded()
        record(canvas.frame.height >= CollageTrayDockView.minCanvasHeight - 1,
               "canvas keeps at least \(Int(CollageTrayDockView.minCanvasHeight)) pt in a small window (\(Int(canvas.frame.height)))")
        // 真实拖动分隔条。
        window.setContentSize(NSSize(width: 1280, height: 900))
        dock.setTrayHeight(150)
        window.layoutIfNeeded()
        if let divider = dock.subviews.first(where: { $0 is CollageTrayDivider }) {
            let p = divider.convert(NSPoint(x: divider.bounds.midX, y: divider.bounds.midY), to: nil)
            func ev(_ type: NSEvent.EventType, _ dy: CGFloat) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: NSPoint(x: p.x, y: p.y + dy), modifierFlags: [],
                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                   context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
            }
            if let d = ev(.leftMouseDown, 0), let m = ev(.leftMouseDragged, 60), let u = ev(.leftMouseUp, 60) {
                divider.mouseDown(with: d); divider.mouseDragged(with: m); divider.mouseUp(with: u)
            }
            window.layoutIfNeeded()
            record(abs(dock.frame.height - 210) < 1.5, "dragging the divider up 60 pt raises the tray to 210 (\(dock.frame.height))")
        } else { record(false, "divider missing") }
        dock.setTrayHeight(118)
        window.layoutIfNeeded()

        // ---- 大图预览 ----
        ctrl.present(photoURLs: urls)
        window.layoutIfNeeded()
        let canvasBefore = ctrl.state
        let canvasCountBefore = dock.canvasCount
        func key(_ code: UInt16, _ chars: String) -> NSEvent? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                             context: nil, characters: chars, charactersIgnoringModifiers: chars,
                             isARepeat: false, keyCode: code)
        }
        func send(_ code: UInt16, _ chars: String) { if let e = key(code, chars) { window.sendEvent(e) } }
        // 焦点在画布时空格留给画布（抓手），不开预览。
        window.makeFirstResponder(canvas)
        send(49, " ")
        record(!dock.isPreviewOpen && window.firstResponder === canvas, "Space with canvas focus does not open the preview")
        record(canvas.isSpaceHeld, "Space with canvas focus holds the pan hand")
        if let up = NSEvent.keyEvent(with: .keyUp, location: .zero, modifierFlags: [],
                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                     context: nil, characters: " ", charactersIgnoringModifiers: " ",
                                     isARepeat: false, keyCode: 49) { window.sendEvent(up) }
        record(!canvas.isSpaceHeld, "Releasing space ends the pan hand")
        if let card = dock.visibleCards[0], let down = event(.leftMouseDown, card, window), let up = event(.leftMouseUp, card, window) {
            window.sendEvent(down); window.sendEvent(up)
        }
        record(dock.hasPhotoFocus && dock.selectedIndices == IndexSet(integer: 0), "clicking a tray photo focuses the tray")
        send(49, " ")
        record(dock.isPreviewOpen && dock.previewURL == dock.photoURLs[0], "Space with tray focus opens the preview")
        let full = await wait { dock.previewView?.hasFullImage == true }
        record(full, "preview decodes a large image in the background")
        record(ctrl.state.freeformItems == canvasBefore.freeformItems && dock.canvasCount == canvasCountBefore,
               "previewing does not add anything to the canvas")
        window.layoutIfNeeded()
        snapshotWindow(window, to: out.appendingPathComponent("tray-preview.png"))
        send(124, String(UnicodeScalar(NSRightArrowFunctionKey)!))
        record(dock.previewURL == dock.photoURLs[1] && dock.selectedIndices == IndexSet(integer: 1), "right arrow moves to the next photo")
        send(123, String(UnicodeScalar(NSLeftArrowFunctionKey)!))
        record(dock.previewURL == dock.photoURLs[0], "left arrow moves back")
        send(53, "\u{1b}")
        record(!dock.isPreviewOpen && dock.selectedIndices == IndexSet(integer: 0), "Esc closes the preview and keeps the selection")
        send(49, " ")
        send(49, " ")
        record(!dock.isPreviewOpen, "Space toggles the preview off")
        send(49, " ")
        window.makeFirstResponder(canvas)
        record(!dock.isPreviewOpen, "moving focus to the canvas closes the preview")
        // 空格仍属于画布：画布有焦点时事件交给画布，不会被托盘截走。
        window.makeFirstResponder(dock)
        window.makeFirstResponder(canvas)
        send(49, " ")
        record(!dock.isPreviewOpen, "canvas Space shortcut is untouched")

        // ---- 复制清晰度 ----
        ctrl.present(photoURLs: Array(urls.prefix(3)))
        ctrl.switchMode(to: .freeform)
        var state = ctrl.state
        state.background = .solid("#FFFFFF")
        state.canvasPreset = .r2x3
        for i in state.freeformItems.indices {
            state.freeformItems[i].frame = CGRect(x: 0.1 + CGFloat(i) * 0.04, y: 0.1 + CGFloat(i) * 0.2,
                                                  width: 0.25, height: 0.16)
        }
        ctrl.commitState(state, actionName: "TraySort copy fixture")
        canvas.fitCanvasToWindow()
        window.makeFirstResponder(canvas)
        func decode(_ type: NSPasteboard.PasteboardType = .png) -> NSBitmapImageRep? {
            guard let data = board.data(forType: type), let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            return NSBitmapImageRep(cgImage: cg)
        }
        func copyPage(transparent: Bool) async -> NSBitmapImageRep? {
            board.clearContents()
            ctrl.lastCopyMessage = ""
            if transparent { ctrl.copyTransparentCanvas() } else { ctrl.copyCollageImage() }
            let ready = await wait { board.types?.contains(.png) == true && !ctrl.copyInProgress }
            guard ready else { return nil }
            return decode()
        }
        let page1 = CollageRenderer.outputSize(for: ctrl.state, scope: .transparentCanvas, highResScale: 1).size
        CollageCopyScale.current = 1
        let one = await copyPage(transparent: true)
        record(one?.pixelsWide == Int(page1.width) && one?.pixelsHigh == Int(page1.height), "1x copy matches the canvas size")
        record(ctrl.lastCopyMessage.contains("1×") && ctrl.lastCopyMessage.contains("\(Int(page1.width)) × \(Int(page1.height)) px"),
               "HUD shows 1x and pixel size (\(ctrl.lastCopyMessage))")
        CollageCopyScale.current = 2
        let two = await copyPage(transparent: true)
        record(two?.pixelsWide == 2 * Int(page1.width) && two?.pixelsHigh == 2 * Int(page1.height),
               "2x copy has exactly 2x pixels (\(two?.pixelsWide ?? 0) x \(two?.pixelsHigh ?? 0))")
        let corner = two?.colorAt(x: 2, y: 2)?.usingColorSpace(.sRGB)
        record(two?.hasAlpha == true && corner?.alphaComponent == 0, "2x copy keeps the transparent background")
        record(ctrl.lastCopyMessage.contains("2×") && ctrl.lastCopyMessage.contains("\(2 * Int(page1.width)) × \(2 * Int(page1.height)) px") &&
               !ctrl.lastCopyMessage.contains(L10n.t("collage.flow.copyCapped", "已缩小至安全上限")),
               "HUD shows 2x, pixel size and no cap note (\(ctrl.lastCopyMessage))")
        CollageCopyScale.current = 3
        let three = await copyPage(transparent: true)
        record(three?.pixelsWide == 3 * Int(page1.width) && three?.pixelsHigh == 3 * Int(page1.height), "3x copy has exactly 3x pixels")
        // 选区复制
        CollageCopyScale.current = 2
        canvas.selectAllFreeformItems()
        let selection = ctrl.selectedFreeformItems()
        let sel1 = CollageRenderer.outputSize(for: ctrl.state, scope: .selection(selection), highResScale: 1).size
        board.clearContents()
        ctrl.canvasDidRequestCopySelection(asJPEG: false)
        _ = await wait { board.types?.contains(.png) == true && !ctrl.copyInProgress }
        let selImage = decode()
        record(selImage != nil && abs((selImage?.pixelsWide ?? 0) - 2 * Int(sel1.width)) <= 2 &&
               abs((selImage?.pixelsHigh ?? 0) - 2 * Int(sel1.height)) <= 2 && selImage?.hasAlpha == true,
               "selection copy at 2x keeps alpha (\(selImage?.pixelsWide ?? 0) x \(selImage?.pixelsHigh ?? 0))")
        record(ctrl.lastCopyMessage.contains("2×") && ctrl.lastCopyMessage.contains("PNG") &&
               ctrl.lastCopyMessage.contains("\(selImage?.pixelsWide ?? 0) × \(selImage?.pixelsHigh ?? 0) px"),
               "selection HUD shows PNG, 2x and size (\(ctrl.lastCopyMessage))")
        // 拖出 PNG 同样用 2×
        let drag = CollagePNGDrag(state: ctrl.state, selection: selection) { }
        let dragged = await wait { fm.fileExists(atPath: drag.file.path) }
        if dragged, let src = CGImageSourceCreateWithURL(drag.file as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0
            record(abs(w - 2 * Int(sel1.width)) <= 2, "drag-out PNG uses the remembered 2x (\(w))")
        } else { record(false, "drag-out PNG file") }
        drag.cancel()
        // 上限
        CollageCopyScale.current = 3
        CollageCopyScale.maxPixelsOverride = 1_000_000
        let capped = await copyPage(transparent: true)
        let pixels = (capped?.pixelsWide ?? 0) * (capped?.pixelsHigh ?? 0)
        let ratio = Double(capped?.pixelsWide ?? 1) / Double(max(1, capped?.pixelsHigh ?? 1))
        record(pixels > 0 && pixels <= 1_000_000 && abs(ratio - Double(page1.width / page1.height)) < 0.01,
               "cap keeps the aspect and stays under the pixel limit (\(capped?.pixelsWide ?? 0) x \(capped?.pixelsHigh ?? 0))")
        record(ctrl.lastCopyMessage.contains(L10n.t("collage.flow.copyCapped", "已缩小至安全上限")) && ctrl.lastCopyMessage.contains("3×"),
               "HUD says the copy was capped (\(ctrl.lastCopyMessage))")
        CollageCopyScale.maxPixelsOverride = nil
        // 计划本身
        let plan = CollageCopyScale.plan(state: ctrl.state, scope: .transparentCanvas, scale: 1)
        record(plan?.capped == false && plan?.size == page1, "plan at 1x is uncapped")
        // 复制菜单有清晰度选项，并勾选当前值。
        let menu = NSMenu()
        CollageCopyScale.addMenuItems(to: menu, target: ctrl)
        CollageCopyScale.current = 2
        let ticked = menu.items.filter { $0.action == #selector(CollageWindowController.chooseCopyScale(_:)) }
            .filter { _ = ctrl.validateMenuItem($0); return $0.state == .on }.map(\.title)
        record(menu.items.filter { $0.tag >= 0 && $0.action != nil }.count == 4 && ticked == ["2×"], "copy menu lists 1x/1.5x/2x/3x and ticks 2x")
        if let item = menu.items.first(where: { $0.title == "3×" }) { ctrl.chooseCopyScale(item) }
        record(CollageCopyScale.current == 3, "choosing a menu item remembers the scale")
        CollageCopyScale.current = 1
        ctrl.present(photoURLs: urls)
    }

    private static func event(_ type: NSEvent.EventType, _ card: NSView, _ window: NSWindow) -> NSEvent? {
        let point = card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil)
        return NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                  context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
    }
}
