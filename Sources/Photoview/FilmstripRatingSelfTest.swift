#if DEBUG
import AppKit

extension ViewerViewController {
    /// scripts/test_app.sh run <隔离副本> zh-Hans --filmstripratingtest <截图目录>
    func runFilmstripRatingTest(out: URL) async {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("strip-stars-" + UUID().uuidString)
        var checks = 0, failures = 0
        func check(_ ok: Bool, _ name: String) {
            checks += 1
            if !ok { failures += 1 }
            print("STRIPSTARS \(ok ? "PASS" : "FAIL") \(name)")
            fflush(stdout)
        }
        func pause(_ ms: UInt64 = 350) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
        let cv = filmstrip.collectionView
        func cell(_ i: Int) -> FilmstripItem? {
            cv.item(at: IndexPath(item: i, section: 0)) as? FilmstripItem
        }
        func values(_ indices: Range<Int>) -> [Int] { indices.map { cell($0)?.debugRating ?? -1 } }
        func ready() async {
            await pause(220)
            for _ in 0..<80 {
                if filmstripRatings.pendingCount == 0 && !cv.visibleItems().isEmpty { break }
                await pause(50)
            }
            view.window?.layoutIfNeeded()
        }
        func snap(_ name: String) async {
            guard let w = view.window, let screen = NSScreen.screens.first else { check(false, "no window"); return }
            let f = w.convertToScreen(filmstrip.convert(filmstrip.bounds, to: nil))
            let rect = CGRect(x: f.minX, y: screen.frame.maxY - f.maxY, width: f.width, height: f.height)
            let file = out.appendingPathComponent(name + ".png")
            // 静默窗口有时只截到一部分。每张合成测试图都有亮色背景，逐格检查，空图不通过。
            for attempt in 0..<5 {
                if attempt > 0 { await pause(160) }
                guard let image = CGWindowListCreateImage(rect, [.optionIncludingWindow], CGWindowID(w.windowNumber), .bestResolution) else { continue }
                let bitmap = NSBitmapImageRep(cgImage: image)
                let scale = CGFloat(image.width) / f.width
                let cells = cv.visibleItems().map { $0.view.convert($0.view.bounds, to: filmstrip) }
                    .filter { $0.minX >= 0 && $0.maxX <= f.width }
                guard !cells.isEmpty, cells.allSatisfy({ cell in
                    [0.25, 0.5, 0.75].contains { fraction in
                        let x = Int((cell.minX + cell.width * fraction) * scale)
                        guard let c = bitmap.colorAt(x: x, y: image.height / 2)?.usingColorSpace(.sRGB) else { return false }
                        return c.alphaComponent > 0.5 && c.brightnessComponent > 0.26
                    }
                }) else { continue }
                guard let dest = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) else { break }
                CGImageDestinationAddImage(dest, image, nil)
                check(CGImageDestinationFinalize(dest), "capture " + name)
                return
            }
            check(false, "incomplete capture " + name)
        }
        func verifyFrames(_ item: FilmstripItem, _ name: String, _ count: Int) {
            item.view.layoutSubtreeIfNeeded()
            let rects = item.debugBadgeFrames
            let ok = rects.count == count && rects.allSatisfy { key, rect in
                !rect.isEmpty && item.view.bounds.contains(rect) && rects.allSatisfy { $0.key == key || !$0.value.intersects(rect) }
            }
            check(ok, name + (ok ? "" : " \(rects)"))
        }
        let total = 240
        let initial = [3, 5, 1, 2, 4, 0, 4]
        func file(_ i: Int) -> URL {
            root.appendingPathComponent(String(format: "img-%03d", i) + (i == 6 ? ".CR3" : ".jpg"))
        }
        do {
            guard QuietTest.on, Bundle.main.bundleIdentifier != "com.xmasdong.photoview" else {
                check(false, "use scripts/test_app.sh"); NSApp.terminate(nil); return
            }
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            try fm.createDirectory(at: out, withIntermediateDirectories: true)
            for i in 0..<total {
                if i < initial.count {
                    let ctx = CGContext(data: nil, width: 420, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                    let hue = CGFloat(i) / 7
                    ctx.setFillColor(NSColor(calibratedHue: hue, saturation: 0.32, brightness: 0.92, alpha: 1).cgColor)
                    ctx.fill(CGRect(x: 0, y: 0, width: 420, height: 300))
                    ctx.setFillColor(NSColor.white.cgColor)
                    ctx.fillEllipse(in: CGRect(x: 220, y: 166, width: 69, height: 69))
                    ctx.setFillColor(NSColor(calibratedHue: hue, saturation: 0.52, brightness: 0.52, alpha: 1).cgColor)
                    ctx.fillEllipse(in: CGRect(x: -100, y: -220, width: 690, height: 360))
                    let data = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .jpeg, properties: [:])!
                    try data.write(to: file(i))
                    if initial[i] > 0 { check(Rating.write(initial[i], to: file(i)), "seed \(i)") }
                } else {
                    try fm.copyItem(at: file(i % 6), to: file(i))
                }
            }
            check(fm.fileExists(atPath: Rating.sidecarURL(for: file(6)).path), "RAW sidecar exists")
            _ = Rating.writeLabel(.red, to: file(1))
            folder.sortKey = .name
            folder.sortReversed = false
            FilmstripView.thumbSize = 64
            FilmstripView.isOff = false
            FormatBadgeStyle.enabled = false
            RawFormatKind.showThumbBadge = true
            Rating.toggleSameStarClears = true
            Self.showRatingBadge = false
            SettingsWindowController.notify("thumbs")
            view.window?.setContentSize(NSSize(width: 1000, height: 660))
            open(url: root)
            await ready()
            guard folder.count == total, cell(6) != nil else {
                check(false, "folder \(folder.count), visible \(cv.visibleItems().count)")
                throw CocoaError(.fileReadUnknown)
            }
            check(values(0..<7) == initial, "existing ratings and RAW XMP with large badge off \(values(0..<7))")
            let n = filmstripRatings.requestCount
            check(n > 0 && n <= cv.visibleItems().count, "reads \(n), visible \(cv.visibleItems().count), total \(total)")
            check(knownRating(for: file(160)) == nil, "offscreen rating not loaded")
            await snap("existing")
            perform(.rate5)
            check(cell(0)?.debugRating == 5 && currentRating == 5, "rate immediately")
            perform(.rate5)
            check(cell(0)?.debugRating == 0 && cell(0)?.debugBadgeFrames["stars"] == nil, "toggle to clear")
            performViewerUndo(nil)
            check(cell(0)?.debugRating == 5, "undo clear")
            redo(nil)
            check(cell(0)?.debugRating == 0, "redo clear")
            perform(.rate3)
            filmstripClicked(0, [])
            filmstripClicked(3, .shift)
            perform(.rate4)
            check(values(0..<4) == [4,4,4,4] && stripPicked.count == 4, "multi edit and selection")
            performViewerUndo(nil)
            check(values(0..<4) == [3,5,1,2], "undo restores individual ratings")
            redo(nil)
            check(values(0..<4) == [4,4,4,4], "multi redo")
            perform(.rate0)
            check(values(0..<4) == [0,0,0,0], "multi clear")
            performViewerUndo(nil)
            filmstripClicked(1, [])
            perform(.rate5)
            await pause()
            check(currentRating == 5 && cell(1)?.debugRating == 5, "pending reads cannot revert an edit")
            await snap("edited-fast")
            await pause(1000)
            check((0..<4).allSatisfy { cell($0)?.debugHasThumb == true }, "photos remain after repeated writes")
            check(values(0..<4) == [4,5,4,4], "stars remain after writes")
            await snap("edited")
            showStartPage()
            open(url: root)
            await ready()
            check(values(0..<7) == [4,5,4,4,4,0,4], "reopen persisted ratings \(values(0..<7))")
            goTo(1)
            await ready()
            check(folder.current?.tagColors.contains(.red) == true, "XMP color still loads when selecting a cached thumbnail")
            FormatBadgeStyle.enabled = true
            SettingsWindowController.notify("formatBadge")
            for size in FilmstripView.thumbSizes {
                FilmstripView.thumbSize = size
                SettingsWindowController.notify("thumbs")
                await ready()
                guard let c = cell(1) else { check(false, "missing cell \(size)"); continue }
                check(c.view.bounds.size == NSSize(width: size, height: size), "square \(size) actual \(c.view.bounds.size)")
                c.setTagColors(TagColorSet(TagColor.allCases))
                c.setMarked(true)
                c.setRating(5)
                verifyFrames(c, "JPEG + 5 stars + 7 tags + mark at \(size)", 4)
                if let raw = cell(6) { verifyFrames(raw, "RAW + stars at \(size)", 2) }
                await pause(100)
                await snap("size-\(Int(size))")
                c.setFormat(url: URL(fileURLWithPath: "/clip.mov"), hiddenPartners: [])
                c.setDuration(3671)
                verifyFrames(c, "video + duration + 5 stars + 7 tags + mark at \(size)", 5)
                if size <= 64 {
                    await pause(80)
                    await snap("duration-\(Int(size))")
                }
            }
            FilmstripView.thumbSize = 64
            SettingsWindowController.notify("thumbs")
            await ready()
            let x = filmstrip.debugMaxScrollX
            let before = filmstripRatings.requestCount
            for step in 1...16 {
                filmstrip.contentView.scroll(to: NSPoint(x: x * CGFloat(step) / 16, y: 0))
                filmstrip.reflectScrolledClipView(filmstrip.contentView)
            }
            await ready()
            let endCells = cv.visibleItems().compactMap { $0 as? FilmstripItem }
            check(endCells.contains { $0.itemIndex == total - 1 } && endCells.allSatisfy {
                $0.itemIndex >= 7 && $0.debugRating == initial[$0.itemIndex % 6] && $0.itemURL == file($0.itemIndex)
            }, "fast scroll and recycled cells")
            check(filmstripRatings.requestCount - before <= endCells.count, "no reads for skipped pages")
            await snap("scrolled")
            toggleFilmstrip(nil)
            let hiddenReads = filmstripRatings.requestCount
            goTo(120)
            await pause()
            check(filmstrip.isHidden && filmstripRatings.requestCount == hiddenReads, "hidden strip has no reads")
            toggleFilmstrip(nil)
            await ready()
            check(cell(121)?.debugRating == 5, "unhide loads previously unseen neighbours")
            check(cell(121)?.view.bounds.size == NSSize(width: 64, height: 64), "unhide restores square cell")
            // 原地换掉缩略图对应的文件。AppKit 会先建新格子，再回调旧格子退出。
            goTo(121)
            await ready()
            goTo(120)
            await ready()
            check(folder.items[121].rating == 5, "rating in filter model before external edit")
            let replacement = try Data(contentsOf: file(5))
            try replacement.write(to: file(121), options: .atomic)
            folderDidChange()
            await ready()
            check(cell(121)?.debugHasThumb == true && cell(121)?.debugRating == 0, "replacement reloads pixels and clears stale stars")
            check(folder.items[121].rating != 5, "replacement invalidates stale filter value")
            let pair = root.appendingPathComponent("pair")
            try fm.createDirectory(at: pair, withIntermediateDirectories: false)
            let jpg = pair.appendingPathComponent("one.jpg")
            let raw = pair.appendingPathComponent("one.CR3")
            try fm.copyItem(at: file(5), to: jpg)
            try fm.copyItem(at: file(6), to: raw)
            _ = Rating.write(2, to: jpg)
            _ = Rating.write(3, to: raw)
            open(url: pair)
            await ready()
            check(values(0..<2) == [3,2], "same stem starts with distinct RAW and JPG ratings")
            perform(.rate5)
            check(values(0..<2) == [5,5], "same stem updates both cells immediately")
            await pause()
            check(Rating.read(raw) == 5 && Rating.read(jpg) == 5, "RAW sidecar and embedded JPEG persisted")
            performViewerUndo(nil)
            await pause()
            check(values(0..<2) == [3,2] && Rating.read(raw) == 3 && Rating.read(jpg) == 2, "pair undo restores distinct ratings")
            // 使用测试文件夹的只读权限制造写入失败，不改任何真实照片或图库。
            try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: pair.path)
            defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pair.path) }
            perform(.rate1)
            await pause(600)
            check(values(0..<2) == [3,2] && currentRating == 3, "read-only folder restores actual ratings")
            let newDir = root.appendingPathComponent("other")
            try fm.createDirectory(at: newDir, withIntermediateDirectories: false)
            try fm.copyItem(at: file(5), to: newDir.appendingPathComponent(file(0).lastPathComponent))
            open(url: root)
            open(url: newDir)
            await ready()
            check(folder.count == 1 && cell(0)?.debugRating == 0, "same name in different folder")
        } catch { check(false, "fixtures \(error)") }
        showStartPage()
        try? fm.removeItem(at: root)
        print("STRIPSTARS summary checks=\(checks) failures=\(failures)")
        fflush(stdout)
        NSApp.terminate(nil)
    }
}
#endif
