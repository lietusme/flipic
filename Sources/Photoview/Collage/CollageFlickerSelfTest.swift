import AppKit
import Foundation

/// 画布闲置闪烁回归：真实大小的照片、3x2 模板网格、2:3 竖版，什么都不动，
/// 采样重绘次数、缩略图解码/淘汰、页面缩略图渲染、自动保存，并确认格子一旦画清晰就不再退回低清占位。
extension CollageSelfTest {
    @MainActor static func verifyIdleFlicker(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL, inChain: Bool = false) async {
        guard let window = ctrl.window, urls.count >= 6 else { check(false, "Flicker: fixtures"); return }
        func nap(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
        let idle = Double(ProcessInfo.processInfo.environment["FLICKER_IDLE"] ?? "") ?? (inChain ? 6 : 20)
        let canvas = ctrl.canvasView
        let dock = ctrl.trayDock
        let pages = ctrl.pages
        window.setContentSize(NSSize(width: 1600, height: 1000))

        func scenario(_ name: String, pageCount: Int, stripCollapsed: Bool, trayHeight: CGFloat) async {
            resetCollageTestState(ctrl, urls)
            ctrl.present(photoURLs: urls)
            ctrl.switchMode(to: .template)
            ctrl.applyCustomGrid(cols: 3, rows: 2, alsoRatio: .r2x3)
            while pages.pageCount < pageCount { pages.addPage(); await nap(0.2) }
            if pageCount > 1 { pages.select(pages.project.pages[0].id) }
            pages.strip?.setCollapsed(stripCollapsed)
            dock.setTrayHeight(trayHeight)
            canvas.fitCanvasToWindow()
            window.layoutIfNeeded()
            // 等首屏全部清晰：6 格都命中 1200 档。
            let items = ctrl.state.templateItems.compactMap { $0 }.filter { !$0.isPlaceholder }
            var ready = false
            for _ in 0..<400 {
                canvas.needsDisplay = true
                canvas.displayIfNeeded()
                if items.allSatisfy({ CollageRenderer.cachedPreview(url: $0.url, minPixel: 1200) != nil }) { ready = true; break }
                await nap(0.05)
            }
            await nap(2.0)   // 页面缩略图、草稿保存等收尾
            CollageDiag.reset()
            let t0 = CollageDiag.snapshot()
            var fallbackSeen = 0
            let start = Date()
            while Date().timeIntervalSince(start) < idle {
                await nap(0.25)
                for it in items where CollageRenderer.cachedPreview(url: it.url, minPixel: 1200) == nil { fallbackSeen += 1 }
            }
            let t1 = CollageDiag.snapshot()
            NSLog("FLICKER[%@] cells=%d ready=%d idle=%.0fs %@ cellsMissing1200Samples=%d", name, items.count, ready ? 1 : 0, idle, t1.line, fallbackSeen)
            _ = t0
            check(ready, "Flicker[\(name)]: all cells sharp before idling")
            check(t1.degradedAfterSharp == 0 && fallbackSeen == 0, "Flicker[\(name)]: no cell falls back to a placeholder while idle (degraded=\(t1.degradedAfterSharp) samples=\(fallbackSeen))")
            check(t1.draws <= 3 && t1.decodes == 0 && t1.thumbRenders == 0 && t1.autosaves == 0,
                  "Flicker[\(name)]: idle activity is ~zero (\(t1.line))")
        }

        // 托盘里照片很多：硬链接出 N 张不同路径的真实大图，托盘滚过一遍，再闲置。
        func manyPhotosScenario(_ count: Int) async {
            let fm = FileManager.default
            let dir = out.appendingPathComponent("flicker-many", isDirectory: true)
            try? fm.removeItem(at: dir)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var many: [URL] = []
            for i in 0..<count {
                let dst = dir.appendingPathComponent(String(format: "m%04d.jpg", i))
                if (try? fm.linkItem(at: urls[i % urls.count], to: dst)) == nil { try? fm.copyItem(at: urls[i % urls.count], to: dst) }
                many.append(dst)
            }
            defer { try? fm.removeItem(at: dir) }
            resetCollageTestState(ctrl, many)
            ctrl.present(photoURLs: many)
            ctrl.switchMode(to: .template)
            ctrl.applyCustomGrid(cols: 3, rows: 2, alsoRatio: .r2x3)
            dock.setTrayHeight(420)
            canvas.fitCanvasToWindow()
            window.layoutIfNeeded()
            let items = ctrl.state.templateItems.compactMap { $0 }.filter { !$0.isPlaceholder }
            for _ in 0..<400 {
                canvas.needsDisplay = true; canvas.displayIfNeeded()
                if items.allSatisfy({ CollageRenderer.cachedPreview(url: $0.url, minPixel: 1200) != nil }) { break }
                await nap(0.05)
            }
            CollageDiag.reset()
            // 用户看着托盘从头拖到尾，再停下。采样不能碰缓存（读取会刷新 NSCache 的新旧顺序），
            // 只在最后让画布真实重绘一次，数有几格画的时候没命中清晰档。
            let span = dock.debugContentWidth
            for step in 0...60 { dock.debugScroll(toX: span * CGFloat(step) / 60); await nap(1.0) }
            // 托盘拉到最高时缩略图 640 档：整排滚过一遍等价于把这些全解一遍。
            for u in many { _ = CollageRenderer.loadCGImage(url: u, maxPixel: 640, useCache: true) }
            let scrolled = CollageDiag.snapshot()
            CollageDiag.reset()
            await nap(idle)
            let quiet = CollageDiag.snapshot()
            CollageDiag.reset()
            canvas.needsDisplay = true; canvas.displayIfNeeded()
            let afterRedraw = CollageDiag.snapshot()
            let alive1200 = items.filter { CollageRenderer.cachedPreview(url: $0.url, minPixel: 1200) != nil }.count
            // 共享缓存可被淘汰，判据是这一次重绘是否真的为每张照片拿到 1200 档。
            let served = CollageDiag.sharpHits(items, pixels: 1200)
            let fallbackSeen = max(afterRedraw.misses, items.count - served)
            NSLog("FLICKER[many-%d] redraw draws=%d shared1200=%d served1200=%d/%d misses=%d", count,
                  afterRedraw.draws, alive1200, served, items.count, afterRedraw.misses)
            let t1 = quiet
            NSLog("FLICKER[many-%d] scrolling: %@ ; idle: %@ ; cells missed 1200 on first redraw after scrolling=%d", count, scrolled.line, t1.line, fallbackSeen)
            check(items.count == 6 && afterRedraw.draws > 0 && fallbackSeen == 0, "Flicker[many-\(count)]: canvas cells stay sharp while the tray scrolls and idles (missing samples=\(fallbackSeen))")
            check(t1.draws <= 3 && t1.decodes == 0, "Flicker[many-\(count)]: idle after scrolling is quiet (\(t1.line))")

            // 负对照：两处缓存都清掉后，首次重绘必须能检出这六个缺失。
            CollageRenderer.releasePinned()
            CollageRenderer.debugEvictPreviewCache()
            CollageDiag.reset()
            canvas.needsDisplay = true; canvas.displayIfNeeded()
            let cold = CollageDiag.snapshot()
            let coldHits = CollageDiag.sharpHits(items, pixels: 1200)
            check(cold.draws > 0 && cold.misses >= items.count && coldHits == 0,
                  "Flicker[many-\(count)]: cold redraw detects all missing cells (hits=\(coldHits) misses=\(cold.misses))")

        }

        // 压力：共享缓存被别处的解码占满（缩小到装不下 6 格，或托盘/页面缩略图持续进来）。
        // 画布每 0.5 秒重绘一次（等价于任何一次缩略图回来触发的重绘），数「有格子没拿到清晰图」的重绘次数。
        func pressureScenario(_ name: String, pinned: Bool, limitMB: Int?, churn: Bool) async {
            let fm = FileManager.default
            let dir = out.appendingPathComponent("flicker-pressure", isDirectory: true)
            try? fm.removeItem(at: dir)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: dir); CollageRenderer.debugPinDisabled = false; CollageRenderer.debugSetPreviewCostLimit(192 << 20) }
            var many: [URL] = []
            for i in 0..<(churn ? 300 : 12) {
                let dst = dir.appendingPathComponent(String(format: "c%04d.jpg", i))
                if (try? fm.linkItem(at: urls[i % urls.count], to: dst)) == nil { try? fm.copyItem(at: urls[i % urls.count], to: dst) }
                many.append(dst)
            }
            CollageRenderer.debugPinDisabled = !pinned
            CollageRenderer.releasePinned()
            CollageRenderer.clearPreviewCache()
            if let limitMB { CollageRenderer.debugSetPreviewCostLimit(limitMB << 20) }
            resetCollageTestState(ctrl, many)
            ctrl.present(photoURLs: many)
            ctrl.switchMode(to: .template)
            ctrl.applyCustomGrid(cols: 3, rows: 2, alsoRatio: .r2x3)
            window.layoutIfNeeded()
            let items = ctrl.state.templateItems.compactMap { $0 }.filter { !$0.isPlaceholder }
            // 首屏：等到出现过一次 6 格全清晰的重绘。
            var firstSharp = false
            for _ in 0..<600 {
                let missesBefore = CollageDiag.snapshot().misses
                canvas.needsDisplay = true; canvas.displayIfNeeded()
                if CollageDiag.snapshot().misses == missesBefore, CollageDiag.snapshot().draws > 0,
                   items.allSatisfy({ CollageRenderer.cachedPreview(for: $0) != nil }) { firstSharp = true; break }
                await nap(0.1)
            }
            await nap(1.0)
            CollageDiag.reset()
            var churnIndex = 6
            var redraws = 0, badRedraws = 0
            let start = Date()
            while Date().timeIntervalSince(start) < idle {
                if churn { for _ in 0..<25 { _ = CollageRenderer.loadCGImage(url: many[churnIndex % many.count], maxPixel: 640, useCache: true); churnIndex += 1 } }
                let before = CollageDiag.snapshot().misses
                canvas.needsDisplay = true; canvas.displayIfNeeded()
                redraws += 1
                if CollageDiag.snapshot().misses > before { badRedraws += 1 }
                await nap(0.5)
            }
            let t = CollageDiag.snapshot()
            NSLog("FLICKER[%@] pinned=%d firstSharp=%d redraws=%d redrawsWithFallbackCell=%d %@ pinnedEntries=%d", name, pinned ? 1 : 0, firstSharp ? 1 : 0, redraws, badRedraws, t.line, CollageRenderer.debugPinnedCount)
            if pinned { check(firstSharp && badRedraws == 0, "Flicker[\(name)]: no redraw leaves a cell without its sharp image (bad=\(badRedraws)/\(redraws))") }
        }

        let only = ProcessInfo.processInfo.environment["FLICKER_ONLY"]
        let all: [(String, Int, Bool, CGFloat)] = [
            ("p1-strip-short", 1, false, 150), ("p1-strip-tall", 1, false, 420),
            ("p1-collapsed-short", 1, true, 150), ("p3-strip-short", 3, false, 150), ("p3-strip-tall", 3, false, 420),
        ]
        let chainSet: Set<String> = ["p1-strip-short", "p3-strip-tall"]
        for s in all where (inChain ? chainSet.contains(s.0) : false) || only == s.0 || (!inChain && only == nil && ProcessInfo.processInfo.environment["FLICKER_SKIPBASIC"] == nil) { await scenario(s.0, pageCount: s.1, stripCollapsed: s.2, trayHeight: s.3) }
        if only == "pressure" || only == nil || inChain {
            await pressureScenario("small-cache-before", pinned: false, limitMB: 20, churn: false)
            await pressureScenario("small-cache-after", pinned: true, limitMB: 20, churn: false)
            await pressureScenario("tray-churn-before", pinned: false, limitMB: nil, churn: true)
            await pressureScenario("tray-churn-after", pinned: true, limitMB: nil, churn: true)
        }
        if !inChain && (only == nil || only == "many") { await manyPhotosScenario(Int(ProcessInfo.processInfo.environment["FLICKER_MANY"] ?? "") ?? 200) }
        dock.setTrayHeight(150)
        resetCollageTestState(ctrl, urls)
    }

    static func runFlickerOnly(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL, finish: @escaping () -> Void) {
        ctrl.present(photoURLs: urls)
        Task { @MainActor in
            await verifyIdleFlicker(ctrl, urls, out)
            finish()
        }
    }
}
