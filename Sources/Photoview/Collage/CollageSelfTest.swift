import AppKit
import CoreGraphics
import Foundation

/// `--collagetest <outDir> <folder>` Round-2 全流程自动化 + 视觉 + 像素级验收自测：
/// 严格跑通用户 11 步最终验收流程 + 验证独立验收报告中的全部 8 个 P0 Bug！
enum CollageSelfTest {
    private static var passCount = 0
    private static var failCount = 0

    static func check(_ ok: Bool, _ msg: String) {
        if ok {
            passCount += 1
            NSLog("COLLAGETEST PASS: %@", msg)
        } else {
            failCount += 1
            NSLog("COLLAGETEST FAIL: %@", msg)
        }
    }

    /// 通过侧栏的真实控件切换，不能提前读取 CollageBackgroundLibrary.shared。
    static func selectBackgroundTab(_ title: String, in view: NSView) -> Bool {
        if let tabs = view as? NSSegmentedControl,
           let index = (0..<tabs.segmentCount).first(where: { tabs.label(forSegment: $0) == title }) {
            tabs.selectedSegment = index
            return tabs.sendAction(tabs.action, to: tabs.target)
        }
        return view.subviews.contains { selectBackgroundTab(title, in: $0) }
    }

    static func snapshotWindow(_ window: NSWindow, to url: URL) {
        window.layoutIfNeeded()
        guard let view = window.contentView else { return }
        snapshotView(view, to: url)
    }

    static func snapshotView(_ view: NSView, to url: URL) {
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        guard bounds.width > 1, bounds.height > 1,
              let fgRep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: fgRep)

        let outRep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: fgRep.pixelsWide, pixelsHigh: fgRep.pixelsHigh,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        outRep.size = bounds.size
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: outRep) {
            NSGraphicsContext.current = ctx
            NSColor(white: 0.10, alpha: 1).setFill()
            NSRect(origin: .zero, size: bounds.size).fill()
            let img = NSImage(size: bounds.size)
            img.addRepresentation(fgRep)
            img.draw(in: NSRect(origin: .zero, size: bounds.size), from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        NSGraphicsContext.restoreGraphicsState()
        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: url, options: .atomic)
        }
    }

    /// 采样导出的 CGImage 指定归一化区域（左上原点）的像素亮度标准差，检测是否意外退化成纯灰块 RGB(46,46,46)！
    /// 灰块 = 区域几乎无纹理（标准差低）且接近中性灰。照片本身可以是一大片纯色（例如一个铺满的橙色椭圆，
    /// 标准差只有 3），那是真实内容，不是缺图；缺图的占位块才是无色的灰。
    static func isGrayBlock(in cg: CGImage, normRect: CGRect, stdBelow: Double) -> Bool {
        let st = sampleRegionStdDev(in: cg, normRect: normRect)
        guard st.stdDev < stdBelow else { return false }
        let w = cg.width, h = cg.height
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return true }
        let inner = normRect.insetBy(dx: normRect.width * 0.12, dy: normRect.height * 0.12)
        let x0 = max(0, min(w - 1, Int(inner.minX * CGFloat(w)))), x1 = max(x0 + 1, min(w, Int(inner.maxX * CGFloat(w))))
        let y0 = max(0, min(h - 1, Int(inner.minY * CGFloat(h)))), y1 = max(y0 + 1, min(h, Int(inner.maxY * CGFloat(h))))
        var sum = 0.0, n = 0.0
        var y = y0
        while y < y1 {
            var x = x0
            while x < x1 {
                let o = (y * w + x) * 4
                let r = Int(ptr[o]), g = Int(ptr[o + 1]), b = Int(ptr[o + 2])
                sum += Double(max(r, g, b) - min(r, g, b)); n += 1
                x += max(1, (x1 - x0) / 24)
            }
            y += max(1, (y1 - y0) / 24)
        }
        return n == 0 || sum / n < 16
    }

    static func sampleRegionStdDev(in cg: CGImage, normRect: CGRect) -> (meanLuma: Double, stdDev: Double) {
        let w = cg.width, h = cg.height
        guard w > 8, h > 8 else { return (0, 0) }
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (0, 0) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return (0, 0) }

        // 内缩 12% 避开描边
        let inner = normRect.insetBy(dx: normRect.width * 0.12, dy: normRect.height * 0.12)
        let x0 = max(0, min(w - 1, Int((inner.minX * CGFloat(w)).rounded())))
        let x1 = max(x0 + 1, min(w, Int((inner.maxX * CGFloat(w)).rounded())))
        let y0 = max(0, min(h - 1, Int((inner.minY * CGFloat(h)).rounded())))
        let y1 = max(y0 + 1, min(h, Int((inner.maxY * CGFloat(h)).rounded())))

        let stepX = max(1, (x1 - x0) / 24)
        let stepY = max(1, (y1 - y0) / 24)
        var lumas: [Double] = []
        var y = y0
        while y < y1 {
            var x = x0
            while x < x1 {
                let off = (y * w + x) * 4
                let r = Double(ptr[off])
                let g = Double(ptr[off + 1])
                let b = Double(ptr[off + 2])
                lumas.append(0.299 * r + 0.587 * g + 0.114 * b)
                x += stepX
            }
            y += stepY
        }
        guard !lumas.isEmpty else { return (0, 0) }
        let mean = lumas.reduce(0, +) / Double(lumas.count)
        let variance = lumas.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(lumas.count)
        return (mean, sqrt(variance))
    }

    static func run(outDir: String, folder: String) {
        guard QuietTest.on, Bundle.main.bundleIdentifier?.hasPrefix("com.xmasdong.photoview.") == true,
              Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") == nil else {
            NSLog("COLLAGETEST FAIL: use scripts/test_app.sh with an isolated test bundle")
            exit(2)
        }
        passCount = 0
        failCount = 0

        let fm = FileManager.default
        let out = URL(fileURLWithPath: outDir)
        try? fm.createDirectory(at: out, withIntermediateDirectories: true)

        let dir = URL(fileURLWithPath: folder)
        let allFiles = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .filter { !Video.isVideo($0) && CollageBackgroundLibrary.isBackgroundImage($0) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        // 区分自定义底图（文件名含 bg_）与照片素材
        let bgURL = allFiles.first { $0.lastPathComponent.lowercased().contains("bg") } ?? allFiles.first
        let photoPool = allFiles.filter { $0 != bgURL }
        let ninePhotos: [URL] = {
            if photoPool.count >= 9 { return Array(photoPool.prefix(9)) }
            return (0..<9).map { photoPool[$0 % max(1, photoPool.count)] }
        }()
        let replacementURL = photoPool.count >= 10 ? photoPool[9] : (photoPool.last ?? allFiles.last!)

        // 临时解锁 Pro 试用（测完恢复）
        #if FLIPIC_PRO
        let savedTrialStart = UserDefaults.standard.object(forKey: "proTrialStart")
        let forcedTrial = !License.isUnlocked
        if forcedTrial { License.debugSetTrialStart(daysAgo: 1) }
        func restoreTrial() {
            if forcedTrial {
                if let t = savedTrialStart { UserDefaults.standard.set(t, forKey: "proTrialStart") }
                else { UserDefaults.standard.removeObject(forKey: "proTrialStart") }
            }
        }
        #else
        func restoreTrial() {}
        #endif

        // ============================================================
        // A. 核心数学与 Bug 修复单元测试
        // ============================================================

        // A1. 菜单项校验
        var foundMenu = false
        if let main = NSApp.mainMenu {
            for top in main.items {
                for it in top.submenu?.items ?? [] where it.action == #selector(ViewerViewController.openCollage(_:)) {
                    foundMenu = true
                }
            }
        }
        check(foundMenu, "A1: Tools -> Collage Studio menu item wired")

        // A2. 防脱框数学引擎 + 贴合态 canPan 检测（P1 #6）
        var allClamped = true
        let testFrames = [CGRect(x: 40, y: 60, width: 320, height: 480), CGRect(x: 0, y: 0, width: 600, height: 220), CGRect(x: 10, y: 10, width: 300, height: 300)]
        let testImages = [CGSize(width: 5464, height: 8192), CGSize(width: 6960, height: 4640), CGSize(width: 1200, height: 1200)]
        for f in testFrames {
            for img in testImages {
                for sc: CGFloat in [0.5, 1.0, 1.6, 4.0] {
                    for delta in [CGPoint(x: 9999, y: 9999), CGPoint(x: -9999, y: -9999)] {
                        let off = CollageCropMath.pannedOffset(current: .zero, delta: delta, imageSize: img, in: f, fitMode: .fill, contentScale: sc)
                        let pl = CollageCropMath.placement(imageSize: img, in: f, fitMode: .fill, contentScale: sc, contentOffset: off)
                        if pl.drawRect.minX > f.minX + 0.05 || pl.drawRect.maxX < f.maxX - 0.05 ||
                           pl.drawRect.minY > f.minY + 0.05 || pl.drawRect.maxY < f.maxY - 0.05 {
                            allClamped = false
                        }
                    }
                }
            }
        }
        let tightPlacement = CollageCropMath.placement(imageSize: CGSize(width: 1200, height: 1200),
                                                       in: CGRect(x: 0, y: 0, width: 300, height: 300),
                                                       fitMode: .fill, contentScale: 1.0, contentOffset: .zero)
        let zoomedPlacement = CollageCropMath.placement(imageSize: CGSize(width: 1200, height: 1200),
                                                        in: CGRect(x: 0, y: 0, width: 300, height: 300),
                                                        fitMode: .fill, contentScale: 1.4, contentOffset: .zero)
        check(allClamped && !tightPlacement.canPan && zoomedPlacement.canPan,
              "A2: CropMath clamps strictly & detects tight-fit (!canPan at 1.0x, canPan at 1.4x)")

        // A3. Bug 7（1:1 真实导出像素）+ Bug 8（九宫格三列等宽）校验
        let grid3x3 = CollageTemplates.customGrid(cols: 3, rows: 3)
        let rects3x3 = CollageTemplates.resolvedCellRects(
            for: grid3x3,
            in: CGRect(x: 0, y: 0, width: 2400, height: 2400),
            marginH: 48, marginV: 48, spacingH: 24, spacingV: 24
        )
        let col0W = rects3x3[0].width, col1W = rects3x3[1].width, col2W = rects3x3[2].width
        let actualGap01 = rects3x3[1].minX - rects3x3[0].maxX
        let actualGap12 = rects3x3[2].minX - rects3x3[1].maxX
        check(rects3x3.count == 9
              && abs(col0W - col1W) < 0.01 && abs(col1W - col2W) < 0.01
              && abs(actualGap01 - 24.0) < 0.01 && abs(actualGap12 - 24.0) < 0.01
              && abs(rects3x3[0].minX - 48.0) < 0.01,
              "A3 [Bug7+Bug8]: 3x3 columns strictly equal (\(String(format: "%.1f/%.1f/%.1f", col0W, col1W, col2W))) & exact 24.0px gap (got \(String(format: "%.1f", actualGap01))px)")

        // A4. 非规则模板（1主+3细节）下排三格同样严格等宽
        if let ed13 = CollageTemplates.allBuiltIn.first(where: { $0.id == "ed-1top-3bot" }) {
            let er = CollageTemplates.resolvedCellRects(
                for: ed13, in: CGRect(x: 0, y: 0, width: 2160, height: 2880),
                marginH: 40, marginV: 40, spacingH: 20, spacingV: 20
            )
            let w1 = er[1].width, w2 = er[2].width, w3 = er[3].width
            let g12 = er[2].minX - er[1].maxX
            check(abs(w1 - w2) < 0.05 && abs(w2 - w3) < 0.05 && abs(g12 - 20.0) < 0.05,
                  "A4 [Bug8 asym]: ed-1top-3bot bottom 3 cells equal width (\(String(format: "%.1f/%.1f/%.1f", w1, w2, w3))) & 20px gap")
        }

        // A5. Bug 6：重新自动排版必须保留已有缩放、偏移、旋转构图参数
        var cropSeed = ninePhotos.prefix(4).map { u -> CollageItem in
            var it = CollageItem(url: u, frame: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3))
            it.imageAspect = CollageRenderer.imageAspect(for: u)
            return it
        }
        cropSeed[0].contentScale = 1.75
        cropSeed[0].contentOffset = CGPoint(x: 0.35, y: -0.25)
        cropSeed[0].rotationDegrees = 4.5
        let reLaid = CollageTemplates.autoLayoutFreeform(items: cropSeed, canvasAspect: 0.75, landscapeBias: false, preserveCrops: true)
        check(abs(reLaid[0].contentScale - 1.75) < 0.001
              && abs(reLaid[0].contentOffset.x - 0.35) < 0.001
              && abs(reLaid[0].contentOffset.y + 0.25) < 0.001
              && abs(reLaid[0].rotationDegrees - 4.5) < 0.001,
              "A5 [Bug6]: autoLayoutFreeform preserves existing contentScale/contentOffset/rotation")

        // ============================================================
        // B. 11 步端到端真实窗口验收流程
        // ============================================================

        CollageOutputStore.shared.clearAll()
        let ctrl = CollageWindowController.shared

        if CommandLine.arguments.contains("--png-only") || CommandLine.arguments.contains("--output-regression-only") {
            Task { @MainActor in
                if CommandLine.arguments.contains("--output-regression-only") {
                    await verifyOutputRegression(ctrl, ninePhotos, out)
                } else {
                    await verifyPNG(ctrl, ninePhotos, out)
                }
                ctrl.window?.close()
                CollageOutputStore.finishTesting()
                restoreTrial()
                NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
                NSApp.terminate(nil)
            }
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--flicker-only") {
            // 用传入文件夹里的全部照片（含横图和 HEIC），不是前 9 张。
            let flickerPhotos = allFiles
            runFlickerOnly(ctrl, flickerPhotos, out) {
                ctrl.window?.close()
                CollageOutputStore.finishTesting()
                restoreTrial()
                NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
                NSApp.terminate(nil)
                exit(failCount == 0 ? 0 : 1)
            }
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--tray-only") {
            ctrl.present(photoURLs: ninePhotos)
            Task { @MainActor in
                await verifyTraySort(ctrl, ninePhotos, out)
                ctrl.window?.close()
                CollageOutputStore.finishTesting()
                restoreTrial()
                NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
                NSApp.terminate(nil)
                exit(failCount == 0 ? 0 : 1)
            }
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--pages-only") {
            ctrl.present(photoURLs: ninePhotos)
            Task { @MainActor in
                resetCollageTestState(ctrl, ninePhotos)
                await verifyPages(ctrl, ninePhotos, out)
                resetCollageTestState(ctrl, ninePhotos)
                await verifyApplyMaster(ctrl, ninePhotos, out)
                ctrl.window?.close()
                CollageOutputStore.finishTesting()
                restoreTrial()
                NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
                NSApp.terminate(nil)
            }
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--inspector-only") {
            ctrl.present(photoURLs: ninePhotos)
            resetCollageTestState(ctrl, ninePhotos)
            verifyInspector(ctrl, ninePhotos, out)
            ctrl.window?.close()
            CollageOutputStore.finishTesting()
            restoreTrial()
            NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
            NSApp.terminate(nil)
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--chain-tail") {
            ctrl.present(photoURLs: ninePhotos)
            let withPrecision = CommandLine.arguments.contains("--with-precision")
            let tail = {
                Task { @MainActor in
                    CollageCopyScale.current = 1
                    if !CommandLine.arguments.contains("--no-png") { resetCollageTestState(ctrl, ninePhotos); await verifyPNG(ctrl, ninePhotos, out) }
                    if !CommandLine.arguments.contains("--no-tray") { resetCollageTestState(ctrl, ninePhotos); await verifyTraySort(ctrl, ninePhotos, out) }
                    verifyEditingFeedback(ctrl, ninePhotos, out) {
                        resetCollageTestState(ctrl, ninePhotos)
                        verifyInspector(ctrl, ninePhotos, out)
                        resetCollageTestState(ctrl, ninePhotos)
                        verifyText(ctrl, ninePhotos, out)
                        ctrl.window?.close()
                        CollageOutputStore.finishTesting()
                        restoreTrial()
                        NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
                        NSApp.terminate(nil)
                    }
                }
            }
            if withPrecision { verifyPrecision(ctrl, ninePhotos, out) { _ = tail() } } else { _ = tail() }
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--editing-only") {
            ctrl.present(photoURLs: ninePhotos)
            resetCollageTestState(ctrl, ninePhotos)
            verifyEditingFeedback(ctrl, ninePhotos, out) {
                resetCollageTestState(ctrl, ninePhotos)
                verifyText(ctrl, ninePhotos, out)
                ctrl.window?.close()
                CollageOutputStore.finishTesting()
                restoreTrial()
                NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
                NSApp.terminate(nil)
            }
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--textflow-only") {
            ctrl.present(photoURLs: ninePhotos)
            verifyTextFlow(ctrl, ninePhotos, out)
            ctrl.window?.close()
            CollageOutputStore.finishTesting()
            restoreTrial()
            NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
            NSApp.terminate(nil)
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--text-only") {
            ctrl.present(photoURLs: ninePhotos)
            if CommandLine.arguments.contains("--with-inspector") { verifyInspector(ctrl, ninePhotos, out) }
            resetCollageTestState(ctrl, ninePhotos)
            verifyText(ctrl, ninePhotos, out)
            if CommandLine.arguments.contains("--then-pages") {
                Task { @MainActor in
                    resetCollageTestState(ctrl, ninePhotos)
                    await verifyPages(ctrl, ninePhotos, out)
                    resetCollageTestState(ctrl, ninePhotos)
                    await verifyApplyMaster(ctrl, ninePhotos, out)
                    resetCollageTestState(ctrl, ninePhotos)
                    verifyPreview(ctrl, ninePhotos, out)
                    resetCollageTestState(ctrl, ninePhotos)
                    verifyRotateFlip(ctrl, out)
                    ctrl.window?.close()
                    CollageOutputStore.finishTesting()
                    restoreTrial()
                    NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
                    NSApp.terminate(nil)
                }
                return
            }
            ctrl.window?.close()
            CollageOutputStore.finishTesting()
            restoreTrial()
            NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
            NSApp.terminate(nil)
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--groupnest-only") {
            ctrl.present(photoURLs: ninePhotos)
            resetCollageTestState(ctrl, ninePhotos)
            verifyGroupNesting(ctrl, ninePhotos, out)
            ctrl.window?.close()
            CollageOutputStore.finishTesting()
            restoreTrial()
            NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
            NSApp.terminate(nil)
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--undodelete-only") {
            ctrl.present(photoURLs: ninePhotos)
            resetCollageTestState(ctrl, ninePhotos)
            verifyUndoDelete(ctrl, out)
            ctrl.window?.close()
            CollageOutputStore.finishTesting()
            restoreTrial()
            NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
            NSApp.terminate(nil)
            exit(failCount == 0 ? 0 : 1)
        }

        if QuietTest.on && CommandLine.arguments.contains("--template-only") {
            resetCollageTestState(ctrl, ninePhotos)
            verifyTemplates(ctrl, ninePhotos, out)
            ctrl.window?.close()
            CollageOutputStore.finishTesting()
            restoreTrial()
            NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
            NSApp.terminate(nil)
            exit(failCount == 0 ? 0 : 1)
        }

        if QuietTest.on && CommandLine.arguments.contains("--preview-only") {
            resetCollageTestState(ctrl, ninePhotos)
            verifyPreview(ctrl, ninePhotos, out)
            ctrl.window?.close()
            CollageOutputStore.finishTesting()
            restoreTrial()
            NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
            NSApp.terminate(nil)
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--rotate-only") {
            ctrl.present(photoURLs: ninePhotos)
            resetCollageTestState(ctrl, ninePhotos)
            verifyRotateFlip(ctrl, out)
            ctrl.window?.close()
            CollageOutputStore.finishTesting()
            restoreTrial()
            NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
            NSApp.terminate(nil)
            return
        }

        if QuietTest.on && CommandLine.arguments.contains("--precision-only") {
            ctrl.present(photoURLs: ninePhotos)
            verifyPrecision(ctrl, ninePhotos, out) {
                ctrl.window?.close()
                CollageOutputStore.finishTesting()
                restoreTrial()
                NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
                NSApp.terminate(nil)
            }
            return
        }

        // Step 1 & 2: 导入 9 张横竖比例不同的照片进入自由拼 + 导入自定义底图
        check(ninePhotos.count == 9 && bgURL != nil, "Step 1-2 fixture: 1 custom bg + 9 distinct photos ready")
        ctrl.present(photoURLs: ninePhotos, initialCanvasURLs: ninePhotos, from: nil)
        ctrl.switchMode(to: .freeform)
        check(ctrl.state.freeformItems.count == 9,
              "Step 2 [Bug2]: All 9 selected photos loaded into Freeform (got \(ctrl.state.freeformItems.count))")

        // 1.0.92 首次点击底图库时，初始化通知曾导致侧栏递归访问单例。
        if let view = ctrl.window?.contentView {
            check(selectBackgroundTab(L10n.t("collage.bgTab.local", "底图库"), in: view),
                  "Background library: first click before any import")
        } else {
            check(false, "Background library: collage window missing")
        }

        // 导入自定义底图
        if let bg = bgURL {
            CollageBackgroundLibrary.shared.addImages([bg])
            check(CollageBackgroundLibrary.shared.imageURLs.contains { $0.path == bg.path },
                  "Background library: imported image available after first click")
            var sBg = ctrl.state
            sBg.background = .image(bg)
            sBg.canvasPreset = .r3x4
            ctrl.commitState(sBg, actionName: "set-custom-bg")
        }
        check(ctrl.state.background == .image(bgURL!), "Step 1: Custom background image applied")
        if let view = ctrl.window?.contentView {
            check(selectBackgroundTab(L10n.t("collage.bgTab.paper", "纸纹"), in: view),
                  "Background library: switch back to paper")
            let before = ctrl.state
            check(selectBackgroundTab(L10n.t("collage.paper.festive", "喜庆"), in: view) &&
                  selectBackgroundTab(L10n.t("collage.paper.classic", "经典"), in: view) && ctrl.state == before,
                  "Paper: browse both collections without changing local background")
        }

        // Bug 3 验证：再次点击「全部放入画布」绝不重复变成 15/18 张！
        ctrl.addAllPhotoBoxToCanvas()
        check(ctrl.state.freeformItems.count == 9,
              "Bug3: Clicking 'Add All to Canvas' again keeps 9 photos with zero duplicates (got \(ctrl.state.freeformItems.count))")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            if let w = ctrl.window {
                snapshotWindow(w, to: out.appendingPathComponent("01-step1-2-bg-and-9photos.png"))
            }

            // Step 3 & 4: 框选其中 4 张，点击「2×2」局部套用模板 + 统一间距 24px + 4px 黑色描边
            let other5IDs = Array(ctrl.state.freeformItems[4..<9]).map(\.id)
            let other5Before = Dictionary(uniqueKeysWithValues: ctrl.state.freeformItems[4..<9].map { ($0.id, $0.frame) })
            let bgBefore = ctrl.state.background
            let presetBefore = ctrl.state.canvasPreset

            let first4IDs = Set(ctrl.state.freeformItems[0..<4].map(\.id))
            ctrl.selectFreeformItems(ids: first4IDs)
            let localBounds = CGRect(x: 0.05, y: 0.05, width: 0.56, height: 0.41)
            let gidOpt = ctrl.applyLocalTemplateToSelection(
                kind: .grid(cols: 2, rows: 2),
                spacingH: 24, spacingV: 24,
                explicitBounds: localBounds
            )
            check(gidOpt != nil && ctrl.state.freeformGroups.count == 1,
                  "Step 3: Local 2x2 template created editable CollageGroup")

            let other5After = Dictionary(uniqueKeysWithValues: ctrl.state.freeformItems.filter { other5IDs.contains($0.id) }.map { ($0.id, $0.frame) })
            check(other5Before == other5After && ctrl.state.background == bgBefore && ctrl.state.canvasPreset == presetBefore,
                  "Step 3: Other 5 photos, custom background, and canvas size remained 100% untouched")

            // 设置统一 4px 黑色描边 + 轻微圆角 8px + 展陈投影
            ctrl.applyBatchStyleToSelection(actionName: "batch-black-stroke") {
                $0.strokePreset = .medium
                $0.strokeColorHex = CollageStrokeColor.black.rawValue
                $0.cornerRadius = 8
                $0.shadowEnabled = true
            }
            let grpMembers = ctrl.state.freeformItems.filter { $0.groupID == gidOpt }
            let exportSize = CollageRenderer.canvasPixelSize(for: ctrl.state)
            let gGapH = (grpMembers[1].frame.minX - grpMembers[0].frame.maxX) * exportSize.width
            let gGapV = (grpMembers[2].frame.minY - grpMembers[0].frame.maxY) * exportSize.height
            check(grpMembers.count == 4
                  && grpMembers.allSatisfy { $0.strokePreset == .medium && $0.strokeColorHex == CollageStrokeColor.black.rawValue }
                  && abs(gGapH - 24.0) < 0.8 && abs(gGapV - 24.0) < 0.8,
                  "Step 4 [Bug7]: 2x2 group has 4px black stroke & exact 24px H/V export spacing (got \(String(format: "%.1f", gGapH))x\(String(format: "%.1f", gGapV))px)")

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                if let w = ctrl.window {
                    snapshotWindow(w, to: out.appendingPathComponent("02-step3-4-local-2x2-group-inspector.png"))
                }

                // Step 5: 整体移动并等比例缩放该 2×2 组合
                guard let gid = gidOpt else { return }
                let undoBeforeStep5 = ctrl.undoCount
                let beforeMove = ctrl.state
                var afterMove = beforeMove
                let moveDX: CGFloat = 0.025, moveDY: CGFloat = 0.018
                for i in afterMove.freeformItems.indices where afterMove.freeformItems[i].groupID == gid {
                    afterMove.freeformItems[i].frame.origin.x += moveDX
                    afterMove.freeformItems[i].frame.origin.y += moveDY
                }
                if let gi = afterMove.freeformGroups.firstIndex(where: { $0.id == gid }) {
                    afterMove.freeformGroups[gi].layoutMeta?.bounds.origin.x += moveDX
                    afterMove.freeformGroups[gi].layoutMeta?.bounds.origin.y += moveDY
                }
                ctrl.canvasDidCommitState(from: beforeMove, to: afterMove, actionName: "move-group")

                let beforeScale = ctrl.state
                var afterScale = beforeScale
                let scaleFactor: CGFloat = 1.06
                if let gi = afterScale.freeformGroups.firstIndex(where: { $0.id == gid }),
                   let meta = afterScale.freeformGroups[gi].layoutMeta {
                    let b = meta.bounds
                    let nb = CGRect(x: b.minX, y: b.minY, width: b.width * scaleFactor, height: b.height * scaleFactor)
                    let mIDs = afterScale.freeformItems.filter { $0.groupID == gid }.map(\.id)
                    let res = CollageTemplates.applyLocalTemplate(
                        kind: meta.kind,
                        to: mIDs,
                        in: afterScale,
                        canvasSize: CollageRenderer.canvasPixelSize(for: afterScale),
                        spacingH: meta.spacingH,
                        spacingV: meta.spacingV,
                        explicitBounds: nb,
                        existingGroupID: gid
                    )
                    afterScale = res.newState
                }
                ctrl.canvasDidCommitState(from: beforeScale, to: afterScale, actionName: "scale-group")
                let scaledMembers = ctrl.state.freeformItems.filter { $0.groupID == gid }
                let scaledGapH = (scaledMembers[1].frame.minX - scaledMembers[0].frame.maxX) * exportSize.width
                check(ctrl.undoCount == undoBeforeStep5 + 2 && abs(scaledGapH - 24.0) < 0.8,
                      "Step 5 [Bug4+Bug7]: Whole-group move & proportional scale committed as 2 independent undo steps & preserved exact 24px gap (got \(String(format: "%.1f", scaledGapH))px)")

                // Step 6: 双击进入组合内部编辑，替换其中一张照片
                ctrl.enterGroupEdit(gid)
                check(ctrl.editingGroupID == gid && ctrl.selectedIDs.count == 1,
                      "Step 6: Entered group internal edit mode cleanly")

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    if let w = ctrl.window {
                        snapshotWindow(w, to: out.appendingPathComponent("03-step6-group-internal-edit.png"))
                    }

                    let repIdx = ctrl.state.freeformItems.firstIndex { $0.groupID == gid } ?? 0
                    let frameBeforeRep = ctrl.state.freeformItems[repIdx].frame
                    ctrl.placePhotosOnCanvas([replacementURL], replaceIndex: repIdx, insertIndex: nil)
                    let replacedItem = ctrl.state.freeformItems[repIdx]
                    check(replacedItem.url == replacementURL
                          && replacedItem.frame == frameBeforeRep
                          && replacedItem.groupID == gid
                          && replacedItem.strokePreset == .medium,
                          "Step 6: Replaced photo inside group while keeping frame, stroke & groupID intact")

                    // Bug 5 验证：自由拼替换照片后切到模板模式，模板必须立刻使用新照片！
                    ctrl.switchMode(to: .template)
                    let tplHasReplaced = ctrl.state.templateItems.compactMap({ $0?.url }).contains(replacementURL)
                    check(tplHasReplaced, "Bug5: Switching to Template mode inherits the replaced photo from Freeform")
                    ctrl.performUndo() // 回到自由拼继续流程
                    ctrl.exitGroupEdit()

                    // Step 7: 选择另外 3 张未编组照片，排成整齐一行并水平等距分布（顶对齐 + 同高 + 水平等距）
                    let ungroupedIndices = ctrl.state.freeformItems.indices.filter { ctrl.state.freeformItems[$0].groupID == nil }
                    let i0 = ungroupedIndices[0], i1 = ungroupedIndices[1], i2 = ungroupedIndices[2]
                    let i3 = ungroupedIndices[3], i4 = ungroupedIndices[4]
                    let threeIDs = [ctrl.state.freeformItems[i0].id, ctrl.state.freeformItems[i1].id, ctrl.state.freeformItems[i2].id]
                    var sPrep = ctrl.state
                    sPrep.freeformItems[i0].frame = CGRect(x: 0.055, y: 0.525, width: 0.25, height: 0.145)
                    sPrep.freeformItems[i1].frame = CGRect(x: 0.34,  y: 0.545, width: 0.25, height: 0.165)
                    sPrep.freeformItems[i2].frame = CGRect(x: 0.695, y: 0.515, width: 0.25, height: 0.135)
                    // 另外 2 张未编组照片排在右上侧空白区，零遮挡！
                    sPrep.freeformItems[i3].frame = CGRect(x: 0.685, y: 0.068, width: 0.26, height: 0.195)
                    sPrep.freeformItems[i4].frame = CGRect(x: 0.685, y: 0.288, width: 0.26, height: 0.195)
                    for idx in ungroupedIndices {
                        sPrep.freeformItems[idx].strokePreset = .thin
                        sPrep.freeformItems[idx].strokeColorHex = CollageStrokeColor.white.rawValue
                        sPrep.freeformItems[idx].shadowEnabled = true
                    }
                    ctrl.commitState(sPrep, actionName: "prep-step7")

                    ctrl.selectFreeformItems(ids: Set(threeIDs))
                    ctrl.applyAlignAction(.top)
                    ctrl.applyUniformSizeAction(.height)
                    ctrl.applyDistributeAction(.horizontal)

                    let f4 = ctrl.state.freeformItems.first { $0.id == threeIDs[0] }!.frame
                    let f5 = ctrl.state.freeformItems.first { $0.id == threeIDs[1] }!.frame
                    let f6 = ctrl.state.freeformItems.first { $0.id == threeIDs[2] }!.frame
                    let gapLeft = f5.minX - f4.maxX
                    let gapRight = f6.minX - f5.maxX
                    check(abs(f4.minY - f5.minY) < 0.001 && abs(f5.minY - f6.minY) < 0.001
                          && abs(f4.height - f5.height) < 0.001 && abs(gapLeft - gapRight) < 0.001,
                          "Step 7: 3 photos top-aligned, uniform height & horizontally equal-distributed (gapL=\(String(format: "%.4f", gapLeft)) gapR=\(String(format: "%.4f", gapRight)))")

                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        if let w = ctrl.window {
                            snapshotWindow(w, to: out.appendingPathComponent("04-step7-equal-distribute-3photos.png"))
                        }

                        // Step 8: 将 2×2 组合存入成品盒，再拖回画布（无损解包为可编辑组合！），并额外放一张成品图用于严格验证 Bug 1！
                        let gMemberIDs = Set(ctrl.state.freeformItems.filter { $0.groupID == gid }.map(\.id))
                        ctrl.selectFreeformItems(ids: gMemberIDs)
                        let savedGroupEntry = ctrl.saveSelectionToOutputBox(preferredName: "婚礼四宫格", synchronous: true)
                        check(savedGroupEntry != nil && savedGroupEntry?.reusableGroup?.items.count == 4,
                              "Step 8a: Saved 2x2 group to Output Box with 4-item non-destructive reusableGroup payload")

                        let countBeforeUnpack = ctrl.state.freeformItems.count
                        var unpackedGID: UUID? = nil
                        if let payload = savedGroupEntry?.reusableGroup {
                            unpackedGID = ctrl.unpackReusableGroup(payload, at: CGPoint(x: 0.72, y: 0.83))
                        }
                        // 把解包出来的组合缩放至右下角整洁不遮挡的黄金尺寸（保留其 24px 局部网格元信息！）
                        if let ugid = unpackedGID {
                            var sTidy = ctrl.state
                            let tidyBounds = CGRect(x: 0.515, y: 0.70, width: 0.43, height: 0.25)
                            let mIDs = sTidy.freeformItems.filter { $0.groupID == ugid }.map(\.id)
                            if let meta = sTidy.freeformGroups.first(where: { $0.id == ugid })?.layoutMeta {
                                let res = CollageTemplates.applyLocalTemplate(
                                    kind: meta.kind, to: mIDs, in: sTidy,
                                    canvasSize: CollageRenderer.canvasPixelSize(for: sTidy),
                                    spacingH: 18, spacingV: 18, explicitBounds: tidyBounds, existingGroupID: ugid
                                )
                                sTidy = res.newState
                                ctrl.commitState(sTidy, actionName: "position-unpacked-group")
                            }
                        }
                        check(unpackedGID != nil && ctrl.state.freeformItems.count == countBeforeUnpack + 4
                              && ctrl.state.freeformGroups.count == 2,
                              "Step 8b: Dragged/unpacked saved group back to Freeform canvas as live editable group (groups=\(ctrl.state.freeformGroups.count), items=\(ctrl.state.freeformItems.count))")

                        // 同时放置一张成品盒 PNG 位图卡片在左下角，用于 Step 9 严格验证 Bug 1（清空成品盒后绝不灰块！）
                        var flatOutputItemFrame: CGRect = .zero
                        var flatOutputPath: String = ""
                        if let entryURL = savedGroupEntry?.url {
                            flatOutputPath = entryURL.path
                            var sFlat = ctrl.state
                            var outItem = CollageItem(url: entryURL, frame: CGRect(x: 0.055, y: 0.70, width: 0.42, height: 0.25))
                            outItem.imageAspect = CollageRenderer.imageAspect(for: entryURL)
                            outItem.strokePreset = .thin
                            outItem.strokeColorHex = CollageStrokeColor.black.rawValue
                            outItem.shadowEnabled = true
                            sFlat.freeformItems.append(outItem)
                            flatOutputItemFrame = outItem.frame
                            ctrl.commitState(sFlat, actionName: "place-output-png-card")
                        }

                        // 同时把这张成品盒卡片验证用于长图拼接（P1 #7）
                        var stripTestState = CollageDocumentState()
                        stripTestState.mode = .strip
                        stripTestState.stripDirection = .vertical
                        stripTestState.stripBasePixels = 1600
                        stripTestState.stripMarginH = 32
                        stripTestState.stripMarginV = 32
                        stripTestState.stripSpacing = 24
                        stripTestState.stripCornerRadius = 10
                        stripTestState.stripStroke = .thin
                        stripTestState.background = .solid("#FFFFFF")
                        if let entryURL = savedGroupEntry?.url {
                            var si0 = CollageItem(url: entryURL, frame: CGRect(x: 0, y: 0, width: 1, height: 1))
                            si0.imageAspect = CollageRenderer.imageAspect(for: entryURL)
                            var si1 = CollageItem(url: ninePhotos[4], frame: CGRect(x: 0, y: 0, width: 1, height: 1))
                            si1.imageAspect = CollageRenderer.imageAspect(for: ninePhotos[4])
                            stripTestState.stripItems = [si0, si1]
                            if let cgStrip = CollageRenderer.renderFinalCGImage(state: stripTestState, highResScale: 1.0) {
                                let ok = CollageRenderer.write(cgImage: cgStrip, to: out.appendingPathComponent("08-export-strip-with-group.jpg"), format: .jpeg)
                                check(ok && cgStrip.width == 1600, "P1 #7: Reused Output Box group in Long Strip export (\(cgStrip.width)x\(cgStrip.height))")
                            }
                        }

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                            if let w = ctrl.window {
                                snapshotWindow(w, to: out.appendingPathComponent("05-step8-outputbox-reused.png"))
                            }

                            // Step 9: 清空成品盒，确认已有画布内容（含成品盒位图卡片与解包组合）预览与高清导出完全正常不灰块（Bug 1！）
                            ctrl.clearOutputBoxSafely()
                            check(CollageOutputStore.shared.entries.isEmpty,
                                  "Step 9a: Output Box cleared (entries=0)")
                            check(!flatOutputPath.isEmpty && FileManager.default.fileExists(atPath: flatOutputPath),
                                  "Step 9b [Bug1]: In-use Output Box file protected on disk after clearAll()")

                            // Step 10: 连续撤销 & 重做（每一步独立恢复，移动后撤销绝不把排版一起撤掉 — Bug 4！）
                            let stateA = ctrl.state
                            var stateB = stateA
                            stateB.freeformItems[7].frame.origin.x -= 0.02
                            ctrl.canvasDidCommitState(from: stateA, to: stateB, actionName: "test-move-1")

                            var stateC = stateB
                            stateC.freeformItems[7].strokePreset = .bold
                            ctrl.commitState(stateC, actionName: "test-stroke-2")

                            var stateD = stateC
                            stateD.freeformItems[7].frame.origin.y += 0.02
                            ctrl.canvasDidCommitState(from: stateC, to: stateD, actionName: "test-move-3")

                            ctrl.performUndo()
                            let u1 = (ctrl.state == stateC)
                            ctrl.performUndo()
                            let u2 = (ctrl.state == stateB)
                            ctrl.performUndo()
                            let u3 = (ctrl.state == stateA)
                            ctrl.performRedo()
                            let r1 = (ctrl.state == stateB)
                            ctrl.performRedo()
                            let r2 = (ctrl.state == stateC)
                            ctrl.performRedo()
                            let r3 = (ctrl.state == stateD)
                            // 回到干净构图 stateA
                            ctrl.performUndo(); ctrl.performUndo(); ctrl.performUndo()
                            check(u1 && u2 && u3 && r1 && r2 && r3 && ctrl.state == stateA,
                                  "Step 10 [Bug4]: 3-step consecutive Undo & Redo across moves/styles restored every step accurately")

                            // P1 #5 验证画布缩放与适合窗口
                            ctrl.canvasView.setCanvasZoom(1.5)
                            let zUp = abs(ctrl.canvasView.canvasZoom - 1.5) < 0.01
                            ctrl.canvasView.fitCanvasToWindow()
                            let zFit = abs(ctrl.canvasView.canvasZoom - 1.0) < 0.01
                            check(zUp && zFit, "P1 #5: Canvas zoom 150% & fit-to-window 100% verified")

                            // Step 11: 导出高清最终成品图，像素级验证照片数量、成品盒防灰块、清晰度与视觉一致性！
                            ctrl.selectFreeformItems(ids: [])
                            let finalCG = CollageRenderer.renderFinalCGImage(state: ctrl.state, highResScale: 1.0)
                            if let cg = finalCG {
                                let finalDst = out.appendingPathComponent("06-export-final-freeform-r2.jpg")
                                let ok = CollageRenderer.write(cgImage: cg, to: finalDst, format: .jpeg)
                                // 验证每一张照片（尤其是被清空成品盒后的那张成品卡！）像素标准差 > 10，绝无灰块！
                                let outCardStats = sampleRegionStdDev(in: cg, normRect: flatOutputItemFrame)
                                var allNonGray = true
                                for (n, it) in ctrl.state.freeformItems.enumerated() {
                                    let st = sampleRegionStdDev(in: cg, normRect: it.frame)
                                    if isGrayBlock(in: cg, normRect: it.frame, stdBelow: 5.0) {
                                        allNonGray = false
                                        NSLog("COLLAGETEST DIAG Step 11 item %d stdDev=%.2f frame=%@ photo=%@", n, st.stdDev, NSStringFromRect(it.frame), it.url.lastPathComponent)
                                    }
                                }
                                check(ok && cg.width == 2160 && cg.height == 2880
                                      && outCardStats.stdDev > 10.0 && allNonGray,
                                      "Step 11 [Bug1 verified]: Exported 2160x2880 final JPEG with 14 items & ZERO gray blocks (outputCard stdDev=\(String(format: "%.1f", outCardStats.stdDev)))")
                            } else {
                                check(false, "Step 11: Final high-res render failed")
                            }

                            // 额外导出 3×3 九宫格样张验证等宽三列 + 真实像素间距
                            var s3x3 = CollageDocumentState()
                            s3x3.mode = .template
                            s3x3.useCustomGrid = true
                            s3x3.customCols = 3
                            s3x3.customRows = 3
                            s3x3.canvasPreset = .r1x1
                            s3x3.background = .solid("#FFFFFF")
                            s3x3.templateMarginH = 48
                            s3x3.templateMarginV = 48
                            s3x3.templateSpacingH = 24
                            s3x3.templateSpacingV = 24
                            s3x3.templateCornerRadius = 10
                            s3x3.templateStroke = .thin
                            s3x3.templateStrokeColorHex = CollageStrokeColor.black.rawValue
                            s3x3.templateItems = (0..<9).map { i in
                                var it = CollageItem(url: ninePhotos[i], frame: s3x3.activeTemplateSpec.cells[i])
                                it.imageAspect = CollageRenderer.imageAspect(for: ninePhotos[i])
                                return it
                            }
                            if let cg3 = CollageRenderer.renderFinalCGImage(state: s3x3, highResScale: 1.0) {
                                let ok3 = CollageRenderer.write(cgImage: cg3, to: out.appendingPathComponent("07-export-3x3-equal-cols.jpg"), format: .jpeg)
                                check(ok3 && cg3.width == 2400 && cg3.height == 2400, "Bonus [Bug8]: Exported 2400x2400 3x3 equal-column JPEG")
                            }

                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                                if let w = ctrl.window {
                                    snapshotWindow(w, to: out.appendingPathComponent("06-win-final-r2.png"))
                                }
                                // 运行独立验收 v2 报告中的全部 4 大类（12 项）专项回归（真实鼠标拖动事件 + 真实快捷键 + 像素校验！）
                                runV2AuditRegressions(ctrl: ctrl, ninePhotos: ninePhotos, replacementURL: replacementURL, bgURL: bgURL, out: out)
                                // 运行独立验收 v3 报告中的全部 7 大类（10 项）专项回归（嵌套成品依赖、模板缩扩/绕道、复制分槽、选择范围、主动清空、组外换图、改比例重排！）
                                runV3AuditRegressions(ctrl: ctrl, ninePhotos: ninePhotos, replacementURL: replacementURL, bgURL: bgURL, out: out)
                                // 运行独立验收 v4 报告中的全部 3 大类（5 项）专项回归（全页模板不带回已移出/未选照片、缩扩模板保留构图、组内全选微调/缩放保留固定间距！）
                                runV4AuditRegressions(ctrl: ctrl, ninePhotos: ninePhotos, bgURL: bgURL, out: out)
                                if let bgURL { verifyPaperFeedback(ctrl, ninePhotos, bgURL, out) }
                                verifyViewportFeedback(ctrl, ninePhotos, out)
                                verifyTrayFeedback(ctrl, ninePhotos, out) {
                                    verifyLayoutFeedback(ctrl, ninePhotos, out)
                                    verifyCanvasSnap(ctrl, ninePhotos, out)
                                    resetCollageTestState(ctrl, ninePhotos)
                                    verifyGroupNesting(ctrl, ninePhotos, out)
                                    verifyPrecision(ctrl, ninePhotos, out) {
                                        Task { @MainActor in
                                            // 导出面板自测会记住 1.5×，复制自测按默认 1× 比对像素。
                                            CollageCopyScale.current = 1
                                            resetCollageTestState(ctrl, ninePhotos)
                                            await verifyPNG(ctrl, ninePhotos, out)
                                            resetCollageTestState(ctrl, ninePhotos)
                                            await verifyTraySort(ctrl, ninePhotos, out)
                                            resetCollageTestState(ctrl, ninePhotos)
                                            verifyEditingFeedback(ctrl, ninePhotos, out) {
                                                resetCollageTestState(ctrl, ninePhotos)
                                                verifyInspector(ctrl, ninePhotos, out)
                                                resetCollageTestState(ctrl, ninePhotos)
                                                verifyText(ctrl, ninePhotos, out)
                                                resetCollageTestState(ctrl, ninePhotos)
                                                verifyTextFlow(ctrl, ninePhotos, out)
                                                Task { @MainActor in
                                                    resetCollageTestState(ctrl, ninePhotos)
                                                    await verifyPages(ctrl, ninePhotos, out)
                                                    resetCollageTestState(ctrl, ninePhotos)
                                                    await verifyApplyMaster(ctrl, ninePhotos, out)
                                                    resetCollageTestState(ctrl, ninePhotos)
                                                    verifyPreview(ctrl, ninePhotos, out)
                                                    resetCollageTestState(ctrl, ninePhotos)
                                                    verifyRotateFlip(ctrl, out)
                                                    resetCollageTestState(ctrl, ninePhotos)
                                                    verifyTemplates(ctrl, ninePhotos, out)
                                                    resetCollageTestState(ctrl, ninePhotos)
                                                    verifyUndoDelete(ctrl, out)
                                                    resetCollageTestState(ctrl, ninePhotos)
                                                    await verifyIdleFlicker(ctrl, ninePhotos, out, inChain: true)
                                                    ctrl.window?.close()
                                                    CollageOutputStore.finishTesting()
                                                    restoreTrial()
                                                    NSLog("COLLAGETEST summary: pass=%d fail=%d", passCount, failCount)
                                                    NSApp.terminate(nil)
                                                    exit(failCount == 0 ? 0 : 1)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 独立验收 v2 报告 4 大类专项回归（真实 mouseDown/mouseDragged/mouseUp + 真实快捷键 + 像素级验证）

    static func canvasNormToWindowPt(_ norm: CGPoint, canvas: CollageCanvasView) -> NSPoint {
        let cr = canvas.canvasRectInView
        let viewPt = NSPoint(x: cr.minX + norm.x * cr.width,
                             y: cr.maxY - norm.y * cr.height)
        return canvas.convert(viewPt, to: nil)
    }

    static func dispatchMouseDrag(
        in ctrl: CollageWindowController,
        fromNorm startNorm: CGPoint,
        toNorm endNorm: CGPoint,
        steps: Int = 5,
        modifiers: NSEvent.ModifierFlags = []
    ) {
        guard let win = ctrl.window else { return }
        win.layoutIfNeeded()
        let canvas = ctrl.canvasView
        let p0 = canvasNormToWindowPt(startNorm, canvas: canvas)
        let pEnd = canvasNormToWindowPt(endNorm, canvas: canvas)
        if let evDown = NSEvent.mouseEvent(with: .leftMouseDown, location: p0, modifierFlags: modifiers,
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: win.windowNumber, context: nil,
                                           eventNumber: 1, clickCount: 1, pressure: 1.0) {
            canvas.mouseDown(with: evDown)
        }
        for s in 1...max(1, steps) {
            let t = CGFloat(s) / CGFloat(max(1, steps))
            let pt = NSPoint(x: p0.x + (pEnd.x - p0.x) * t, y: p0.y + (pEnd.y - p0.y) * t)
            if let evDrag = NSEvent.mouseEvent(with: .leftMouseDragged, location: pt, modifierFlags: modifiers,
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: win.windowNumber, context: nil,
                                               eventNumber: 1 + s, clickCount: 1, pressure: 1.0) {
                canvas.mouseDragged(with: evDrag)
            }
        }
        if let evUp = NSEvent.mouseEvent(with: .leftMouseUp, location: pEnd, modifierFlags: modifiers,
                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: win.windowNumber, context: nil,
                                         eventNumber: 10 + steps, clickCount: 1, pressure: 0.0) {
            canvas.mouseUp(with: evUp)
        }
    }

    private static func runV2AuditRegressions(
        ctrl: CollageWindowController,
        ninePhotos: [URL],
        replacementURL: URL,
        bgURL: URL?,
        out: URL
    ) {
        CollageOutputStore.shared.clearAll()

        // ------------------------------------------------------------------
        // R1a: 1–4 排成 2×2，加第 5 张在右下，只选左上组合并真实拖角缩小 5 步，第 5 张必须纹丝不动！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: Array(ninePhotos.prefix(5)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        if let bg = bgURL {
            var s = ctrl.state; s.background = .image(bg); ctrl.commitState(s, actionName: "r1-bg")
        }
        let g1IDs = Set(ctrl.state.freeformItems.map(\.id))
        ctrl.selectFreeformItems(ids: g1IDs)
        let gidA = ctrl.applyLocalTemplateToSelection(
            kind: .grid(cols: 2, rows: 2),
            spacingH: 36, spacingV: 24,
            explicitBounds: CGRect(x: 0.06, y: 0.06, width: 0.50, height: 0.44)
        )!
        // 添加第 5 张到右下
        ctrl.placePhotosOnCanvas([ninePhotos[4]], replaceIndex: nil, insertIndex: nil, dropNormCenter: CGPoint(x: 0.74, y: 0.76))
        var sFifth = ctrl.state
        let fifthIdx = sFifth.freeformItems.firstIndex { $0.groupID == nil } ?? (sFifth.freeformItems.count - 1)
        sFifth.freeformItems[fifthIdx].frame = CGRect(x: 0.54, y: 0.654, width: 0.38, height: 0.252)
        ctrl.commitState(sFifth, actionName: "r1a-place-fifth")
        let fifthBefore = ctrl.state.freeformItems.first { $0.groupID == nil }!

        // 只选左上组合 A，真实拖动其右下缩放手柄缩小
        let groupAIDs = Set(ctrl.state.freeformItems.filter { $0.groupID == gidA }.map(\.id))
        ctrl.selectFreeformItems(ids: groupAIDs)
        let boundsA = ctrl.state.freeformGroups.first { $0.id == gidA }!.layoutMeta!.bounds
        dispatchMouseDrag(in: ctrl,
                          fromNorm: CGPoint(x: boundsA.maxX, y: boundsA.maxY),
                          toNorm: CGPoint(x: boundsA.maxX - 0.14, y: boundsA.maxY - 0.12),
                          steps: 5)
        let fifthAfter = ctrl.state.freeformItems.first { $0.id == fifthBefore.id }
        let boundsAAfter = ctrl.state.freeformGroups.first { $0.id == gidA }!.layoutMeta!.bounds
        var r1aExportOK = false
        if let cg = CollageRenderer.renderFinalCGImage(state: ctrl.state, highResScale: 1.0),
           let fa = fifthAfter {
            _ = CollageRenderer.write(cgImage: cg, to: out.appendingPathComponent("r1a-after-shrink-photo5.jpg"), format: .jpeg)
            r1aExportOK = !isGrayBlock(in: cg, normRect: fa.frame, stdBelow: 8.0)
        }
        check(fifthAfter == fifthBefore && boundsAAfter.width < boundsA.width - 0.05 && r1aExportOK,
              "R1a [Audit#1a]: Real mouse-drag shrink of Group A left 5th photo bit-identical & visible in JPEG")

        // ------------------------------------------------------------------
        // R4a + R1b: 保存组合(H=48, V=24)到成品盒，拖回做第二组 B -> 立刻验证实际像素间距 48/24px ->
        //            只改纵距 24->36 验证横距仍为 48px -> 真实拖角缩小旧组合 A，确认第二组 B 4 张全纹丝不动！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        if let bg = bgURL {
            var s = ctrl.state; s.background = .image(bg); ctrl.commitState(s, actionName: "r4-bg")
        }
        ctrl.selectFreeformItems(ids: Set(ctrl.state.freeformItems.map(\.id)))
        let gidOrig = ctrl.applyLocalTemplateToSelection(
            kind: .grid(cols: 2, rows: 2),
            spacingH: 48, spacingV: 24,
            explicitBounds: CGRect(x: 0.06, y: 0.06, width: 0.56, height: 0.44)
        )!
        let saved48 = ctrl.saveSelectionToOutputBox(preferredName: "四宫格48x24", synchronous: true)
        let gidB = ctrl.unpackReusableGroup(saved48!.reusableGroup!, at: CGPoint(x: 0.72, y: 0.74))!
        let expPx = CollageRenderer.canvasPixelSize(for: ctrl.state)
        let bMembers = ctrl.state.freeformItems.filter { $0.groupID == gidB }
        let bGapH0 = (bMembers[1].frame.minX - bMembers[0].frame.maxX) * expPx.width
        let bGapV0 = (bMembers[2].frame.minY - bMembers[0].frame.maxY) * expPx.height
        check(abs(bGapH0 - 48.0) < 0.8 && abs(bGapV0 - 24.0) < 0.8,
              "R4a [Audit#4a]: Reused Output Box group IMMEDIATELY matches 48/24px (got \(String(format: "%.2f/%.2f", bGapH0, bGapV0))px)")

        // 只把纵向间距从 24 改为 36，横向间距保持 48 不跳变
        ctrl.updateSelectedGroupSpacing(spacingH: 48, spacingV: 36, commit: true)
        let bMembers2 = ctrl.state.freeformItems.filter { $0.groupID == gidB }
        let bGapH1 = (bMembers2[1].frame.minX - bMembers2[0].frame.maxX) * expPx.width
        let bGapV1 = (bMembers2[2].frame.minY - bMembers2[0].frame.maxY) * expPx.height
        check(abs(bGapH1 - 48.0) < 0.8 && abs(bGapV1 - 36.0) < 0.8,
              "R4a-2 [Audit#4a]: Changing V only 24->36 keeps H=48.0px (got \(String(format: "%.2f/%.2f", bGapH1, bGapV1))px)")

        // R4b: 对已排好网格的组合再按 ⌘G，原有 layoutMeta 绝不丢失！
        ctrl.groupSelectedItems()
        let metaKept = (ctrl.state.freeformGroups.first { $0.id == gidB }?.layoutMeta != nil)
        check(metaKept, "R4b [Audit#4b]: Pressing Cmd+G on existing grid group preserves layoutMeta")

        // R1b: 现在只选中旧组合 A，真实拖动其右下缩放手柄缩小 5 步，第二组 B 的 4 张照片必须 100% 纹丝不动！
        let groupBBefore = ctrl.state.freeformItems.filter { $0.groupID == gidB }
        let groupOrigIDs = Set(ctrl.state.freeformItems.filter { $0.groupID == gidOrig }.map(\.id))
        ctrl.selectFreeformItems(ids: groupOrigIDs)
        let boundsOrig = ctrl.state.freeformGroups.first { $0.id == gidOrig }!.layoutMeta!.bounds
        dispatchMouseDrag(in: ctrl,
                          fromNorm: CGPoint(x: boundsOrig.maxX, y: boundsOrig.maxY),
                          toNorm: CGPoint(x: boundsOrig.maxX - 0.16, y: boundsOrig.maxY - 0.12),
                          steps: 5)
        let groupBAfter = ctrl.state.freeformItems.filter { $0.groupID == gidB }
        var r1bExportOK = false
        if let cg = CollageRenderer.renderFinalCGImage(state: ctrl.state, highResScale: 1.0) {
            _ = CollageRenderer.write(cgImage: cg, to: out.appendingPathComponent("r1b-after-shrink-2groups.jpg"), format: .jpeg)
            r1bExportOK = groupBAfter.allSatisfy { !isGrayBlock(in: cg, normRect: $0.frame, stdBelow: 8.0) }
        }
        check(groupBAfter == groupBBefore && ctrl.state.freeformItems.count == 8 && r1bExportOK,
              "R1b [Audit#1b]: Real mouse-drag shrink of Group A left Group B (4 items) bit-identical & all 8 visible in JPEG")

        // R1c: 双击进入组合 A，只选中前两张成员并真实拖角缩小，下面两张成员必须 100% 纹丝不动！
        ctrl.enterGroupEdit(gidOrig)
        let aMembers = ctrl.state.freeformItems.filter { $0.groupID == gidOrig }
        let top2 = [aMembers[0], aMembers[1]]
        let bot2Before = [aMembers[2], aMembers[3]]
        ctrl.selectFreeformItems(ids: Set(top2.map(\.id)), editingGroup: gidOrig)
        let top2Union = top2[0].frame.union(top2[1].frame)
        dispatchMouseDrag(in: ctrl,
                          fromNorm: CGPoint(x: top2Union.maxX, y: top2Union.maxY),
                          toNorm: CGPoint(x: top2Union.maxX - 0.08, y: top2Union.maxY - 0.05),
                          steps: 4)
        let bot2After = bot2Before.compactMap { b in ctrl.state.freeformItems.first { $0.id == b.id } }
        let top0After = ctrl.state.freeformItems.first { $0.id == top2[0].id }!
        check(bot2After == bot2Before && top0After.frame.width < top2[0].frame.width - 0.01,
              "R1c [Audit#1c]: Inside-group partial selection (2 of 4) resize only scales selected 2, leaving bottom 2 untouched")

        // ------------------------------------------------------------------
        // R2a / R2b / R2c / R2d: 跨模式同步不串图、不重复、撤销再切不回退、满模板不覆盖
        // ------------------------------------------------------------------
        // R2a: 9 张自由拼，框选 1、2、4、5 做四宫格 -> 切长图把第 1 张换成 R -> 回自由拼，原组必须是 R、2、4、5！
        ctrl.present(photoURLs: ninePhotos, initialCanvasURLs: ninePhotos, from: nil)
        ctrl.switchMode(to: .freeform)
        let picked4Indices = [0, 1, 3, 4]
        let picked4IDs = Set(picked4Indices.map { ctrl.state.freeformItems[$0].id })
        ctrl.selectFreeformItems(ids: picked4IDs)
        let gidSync = ctrl.applyLocalTemplateToSelection(kind: .grid(cols: 2, rows: 2))!
        ctrl.switchMode(to: .strip)
        ctrl.placePhotosOnCanvas([replacementURL], replaceIndex: 0, insertIndex: nil)
        ctrl.switchMode(to: .freeform)
        let syncedGroupURLs = ctrl.state.freeformItems.filter { $0.groupID == gidSync }.map(\.url)
        let expectedGroupURLs = [replacementURL, ninePhotos[1], ninePhotos[3], ninePhotos[4]]
        check(syncedGroupURLs == expectedGroupURLs,
              "R2a [Audit#2a]: Replacing photo 1->R in Strip then returning to Freeform updates 2x2 group to [R,2,4,5] with zero scrambling")

        // R2b: 长图 1,2,3,4 删除第 1 张 -> 切自由拼必须只剩 2,3,4（绝不变成 2,3,4,4）
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .strip)
        ctrl.canvasView.selectedIndex = 0
        ctrl.canvasView.deleteSelectedItems()
        ctrl.switchMode(to: .freeform)
        let freeAfterStripDel = ctrl.state.freeformItems.map(\.url)
        check(freeAfterStripDel == [ninePhotos[1], ninePhotos[2], ninePhotos[3]],
              "R2b [Audit#2b]: Deleting photo 1 in Strip then switching to Freeform yields exact [2,3,4] (no 2,3,4,4 duplicate)")

        // R2c: 自由拼把第 1 张换为 R -> 首次切模板正确 -> 撤销切换 -> 再次切模板仍为 R！
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.placePhotosOnCanvas([replacementURL], replaceIndex: 0, insertIndex: nil)
        ctrl.switchMode(to: .template)
        let firstEntryOK = (ctrl.state.templateItems[0]?.url == replacementURL)
        ctrl.performUndo()
        ctrl.switchMode(to: .template)
        let secondEntryOK = (ctrl.state.templateItems[0]?.url == replacementURL)
        check(firstEntryOK && secondEntryOK,
              "R2c [Audit#2c]: Undoing mode switch & re-entering Template preserves replaced photo R")

        // R2d: 9 张素材 + 满 2×2 模板，连点两次「全部放入画布」，原 1–4 绝不被覆盖成 5–8！
        ctrl.present(photoURLs: ninePhotos, initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.selectTemplateByID("grid-2x2")
        let tplBefore = ctrl.state.templateItems.compactMap { $0?.url }
        ctrl.addAllPhotoBoxToCanvas()
        ctrl.addAllPhotoBoxToCanvas()
        let tplAfter = ctrl.state.templateItems.compactMap { $0?.url }
        check(tplBefore.count == 4 && tplAfter == tplBefore,
              "R2d [Audit#2d]: Clicking 'Add All' on full 2x2 template never overwrites existing 1–4 photos")

        // ------------------------------------------------------------------
        // R3a + R3b: 超长横拼 (1×) 与 超长纵拼 (1.5×) 导出完整不截断！
        // ------------------------------------------------------------------
        var sHoriz = CollageDocumentState()
        sHoriz.mode = .strip
        sHoriz.stripDirection = .horizontal
        sHoriz.stripBasePixels = 2160
        sHoriz.stripMarginH = 0; sHoriz.stripMarginV = 0; sHoriz.stripSpacing = 0
        sHoriz.stripItems = ninePhotos.map { u in
            var it = CollageItem(url: u, frame: CGRect(x: 0, y: 0, width: 1, height: 1))
            it.imageAspect = CollageRenderer.imageAspect(for: u)
            return it
        }
        let hLayout = CollageRenderer.stripLayout(for: sHoriz, highResScale: 1.0)
        if let cgH = CollageRenderer.renderFinalCGImage(state: sHoriz, highResScale: 1.0) {
            _ = CollageRenderer.write(cgImage: cgH, to: out.appendingPathComponent("r3a-strip-horizontal-9.jpg"), format: .jpeg)
            let lastNorm = CGRect(x: hLayout.itemRects.last!.minX / hLayout.canvasSize.width,
                                  y: 0.05,
                                  width: hLayout.itemRects.last!.width / hLayout.canvasSize.width,
                                  height: 0.90)
            let lastStats = sampleRegionStdDev(in: cgH, normRect: lastNorm)
            let width = sHoriz.stripItems.reduce(CGFloat.zero) { $0 + (2160 * max(0.2, min(5, $1.imageAspect))).rounded() }
            let scale = min(1, CollageRenderer.maxExportEdge / width)
            check(hLayout.itemRects.count == 9 && cgH.width == Int((width * scale).rounded())
                  && cgH.height == Int((2160 * scale).rounded()) && lastStats.stdDev > 8.0,
                  "R3a [Audit#3a]: 9-photo horizontal 1x strip exported full width \(cgH.width)x\(cgH.height) with 9th photo intact (stdDev=\(String(format: "%.1f", lastStats.stdDev)))")
        } else {
            check(false, "R3a: horizontal 9-photo strip render failed")
        }

        var sVert = sHoriz
        sVert.stripDirection = .vertical
        let vRaw = CollageRenderer.canvasPixelSize(for: sVert, highResScale: 1.5)
        let vEff = CollageRenderer.effectiveExportSize(for: sVert, highResScale: 1.5)
        let vLayout = CollageRenderer.stripLayout(for: sVert, highResScale: 1.5)
        if let cgV = CollageRenderer.renderFinalCGImage(state: sVert, highResScale: 1.5) {
            _ = CollageRenderer.write(cgImage: cgV, to: out.appendingPathComponent("r3b-strip-vertical-15x.jpg"), format: .jpeg)
            let lastNorm = CGRect(x: 0.05,
                                  y: vLayout.itemRects.last!.minY / vLayout.canvasSize.height,
                                  width: 0.90,
                                  height: vLayout.itemRects.last!.height / vLayout.canvasSize.height)
            let lastStats = sampleRegionStdDev(in: cgV, normRect: lastNorm)
            check(vRaw.height > 24000 && vEff.wasCapped && cgV.height == 24000
                  && cgV.width < 3240 && lastStats.stdDev > 8.0,
                  "R3b [Audit#3b]: 9-photo vertical 1.5x strip proportionally fitted \(Int(vRaw.width))x\(Int(vRaw.height)) -> \(cgV.width)x\(cgV.height) with 9th photo 100% intact (stdDev=\(String(format: "%.1f", lastStats.stdDev)))")
        } else {
            check(false, "R3b: vertical 9-photo 1.5x strip render failed")
        }

        // ------------------------------------------------------------------
        // R5: 窗口级 ⌘A 全选 & ⌘0 适合窗口快捷键（performKeyEquivalent 不被主菜单拦截）
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.selectFreeformItems(ids: [ctrl.state.freeformItems[0].id])
        var cmdAOK = false
        var cmd0OK = false
        if let win = ctrl.window {
            if let evA = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command],
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: win.windowNumber, context: nil,
                                          characters: "a", charactersIgnoringModifiers: "a",
                                          isARepeat: false, keyCode: 0) {
                _ = win.performKeyEquivalent(with: evA)
                cmdAOK = (ctrl.selectedIDs.count == 4)
            }
            ctrl.canvasView.setCanvasZoom(1.45)
            if let ev0 = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command],
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: win.windowNumber, context: nil,
                                          characters: "0", charactersIgnoringModifiers: "0",
                                          isARepeat: false, keyCode: 29) {
                _ = win.performKeyEquivalent(with: ev0)
                cmd0OK = (abs(ctrl.canvasView.canvasZoom - 1.0) < 0.01 && ctrl.canvasView.canvasPan == .zero)
            }
        }
        check(cmdAOK && cmd0OK, "R5 [Audit Shortcuts]: Window performKeyEquivalent handles Cmd+A (\(cmdAOK)) & Cmd+0 (\(cmd0OK))")
    }

    // MARK: - 独立验收 v3 报告 7 大类（10 项）专项回归

    private static func pixelDigest(of cg: CGImage) -> Data? {
        let w = cg.width, h = cg.height
        guard w > 0, h > 0, let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let ptr = ctx.data else { return nil }
        return Data(bytes: ptr, count: w * h * 4)
    }

    private static func runV3AuditRegressions(
        ctrl: CollageWindowController,
        ninePhotos: [URL],
        replacementURL: URL,
        bgURL: URL?,
        out: URL
    ) {
        CollageOutputStore.shared.clearAll()

        // ------------------------------------------------------------------
        // V3_1a [Priority 01]: 嵌套成品依赖保护（成品 A 放入组合 B -> 另开新批照片 -> 删除成品盒中的 A -> 解包 B 到空画布，A 文件仍完好且导出无灰块且与删除前完全一致！）
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.selectFreeformItems(ids: Set(ctrl.state.freeformItems.map(\.id)))
        _ = ctrl.applyLocalTemplateToSelection(
            kind: .grid(cols: 2, rows: 2), spacingH: 20, spacingV: 20,
            explicitBounds: CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.70)
        )
        let cgFlatA = CollageRenderer.renderFinalCGImage(state: ctrl.state, highResScale: 1.0)!
        let entryA = CollageOutputStore.shared.save(cgImage: cgFlatA, preferredName: "FlatA")!

        // 用新的一批图搭 2×2，把 A 放入左上格，整组存为可复用组合 B
        ctrl.present(photoURLs: Array(ninePhotos[4..<8]), initialCanvasURLs: Array(ninePhotos[4..<8]), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.selectFreeformItems(ids: Set(ctrl.state.freeformItems.map(\.id)))
        let gidBSetup = ctrl.applyLocalTemplateToSelection(
            kind: .grid(cols: 2, rows: 2), spacingH: 24, spacingV: 24,
            explicitBounds: CGRect(x: 0.08, y: 0.08, width: 0.78, height: 0.66)
        )!
        ctrl.enterGroupEdit(gidBSetup)
        let cell0Idx = ctrl.state.freeformItems.firstIndex { $0.groupID == gidBSetup }!
        ctrl.placePhotosOnCanvas([entryA.url], replaceIndex: cell0Idx, insertIndex: nil)
        ctrl.exitGroupEdit()
        let entryB = ctrl.saveSelectionToOutputBox(preferredName: "GroupB", synchronous: true)!

        // 另开全新一批照片（此时文档及撤销栈已完全不再引用 A！），先解包 B 导出基线图
        ctrl.present(photoURLs: Array(ninePhotos.prefix(2)), initialCanvasURLs: Array(ninePhotos.prefix(2)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.clearCurrentCanvas()
        _ = ctrl.unpackReusableGroup(entryB.reusableGroup!, at: CGPoint(x: 0.5, y: 0.5))
        let cgBeforeRemoveA = CollageRenderer.renderFinalCGImage(state: ctrl.state, highResScale: 1.0)
        if let cg0 = cgBeforeRemoveA {
            _ = CollageRenderer.write(cgImage: cg0, to: out.appendingPathComponent("v3-1a-nested-before.jpg"), format: .jpeg)
        }

        // 再另开全新一批照片（撤销栈完全清空、画布无 A！），单独删除成品盒中的 A，然后把 B 放回空画布并导出！
        ctrl.present(photoURLs: Array(ninePhotos.prefix(2)), initialCanvasURLs: Array(ninePhotos.prefix(2)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.clearCurrentCanvas()
        CollageOutputStore.shared.remove(id: entryA.id, keepingInUsePaths: ctrl.allProtectedFilePaths())
        let fileAStillExists = FileManager.default.fileExists(atPath: entryA.url.path)
        _ = ctrl.unpackReusableGroup(entryB.reusableGroup!, at: CGPoint(x: 0.5, y: 0.5))
        let missingAfterRemoveA = CollageRenderer.missingSourceURLs(in: ctrl.state)
        let cgAfterRemoveA = CollageRenderer.renderFinalCGImage(state: ctrl.state, highResScale: 1.0)
        var v31aMatch = false
        var cell0StdDev: Double = 0
        if let cg0 = cgBeforeRemoveA, let cg1 = cgAfterRemoveA {
            _ = CollageRenderer.write(cgImage: cg1, to: out.appendingPathComponent("v3-1a-nested-after.jpg"), format: .jpeg)
            let cell0 = ctrl.state.freeformItems.first { $0.url.path == entryA.url.path }!
            cell0StdDev = sampleRegionStdDev(in: cg1, normRect: cell0.frame).stdDev
            v31aMatch = (pixelDigest(of: cg0) == pixelDigest(of: cg1)) && cell0StdDev > 10.0
        }
        check(fileAStillExists && missingAfterRemoveA.isEmpty && v31aMatch,
              "V3_1a [Priority 01]: Removing flat output A while reusable group B remains protects A on disk & renders bit-identical JPEG (stdDev=\(String(format: "%.1f", cell0StdDev)))")

        // 验证最后删除 B 且无画布引用后，延迟清理也能回收 A 文件不漏磁盘
        ctrl.present(photoURLs: Array(ninePhotos.prefix(2)), initialCanvasURLs: Array(ninePhotos.prefix(2)), from: nil)
        CollageOutputStore.shared.remove(id: entryB.id, keepingInUsePaths: ctrl.allProtectedFilePaths())
        let cleanedAfterNoRef = !FileManager.default.fileExists(atPath: entryA.url.path)
        check(cleanedAfterNoRef,
              "V3_1a-gc [Priority 01]: Once final dependent group B & canvas references disappear, deferred file A is reclaimed cleanly")

        // ------------------------------------------------------------------
        // V3_1b [Priority 01 guard]: 若源图真被外部删除，导出渲染必须返回 nil 阻止静默生成灰块！
        // ------------------------------------------------------------------
        var missingDoc = ctrl.state
        missingDoc.mode = .freeform
        let ghostURL = URL(fileURLWithPath: "/tmp/flipic-nonexistent-photo-\(UUID().uuidString).jpg")
        missingDoc.freeformItems = [CollageItem(url: ghostURL, frame: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5))]
        let detectedMissing = CollageRenderer.missingSourceURLs(in: missingDoc)
        let blockedCG = CollageRenderer.renderFinalCGImage(state: missingDoc, highResScale: 1.0)
        check(detectedMissing.count == 1 && blockedCG == nil,
              "V3_1b [Priority 01 guard]: Missing source file is detected & blocks silent gray-block export (renderFinalCGImage == nil)")

        // ------------------------------------------------------------------
        // V3_2a [Priority 02a]: 9 图自由拼把 5,6,8,9 排成 2×2 -> 模板点 2×2 再扩到 3×3 只换第 1 张为 R -> 回自由拼：原组必须完整保留且只换第 1 张！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: ninePhotos, initialCanvasURLs: ninePhotos, from: nil)
        ctrl.switchMode(to: .freeform)
        if let bg = bgURL {
            var s = ctrl.state; s.background = .image(bg); ctrl.commitState(s, actionName: "v3-2a-bg")
        }
        let target5689IDs = Set([4, 5, 7, 8].map { ctrl.state.freeformItems[$0].id })
        ctrl.selectFreeformItems(ids: target5689IDs)
        let gid5689 = ctrl.applyLocalTemplateToSelection(
            kind: .grid(cols: 2, rows: 2), spacingH: 24, spacingV: 24,
            explicitBounds: CGRect(x: 0.44, y: 0.46, width: 0.50, height: 0.44)
        )!
        let photo1SlotID = ctrl.state.freeformItems.first { $0.url == ninePhotos[0] }!.sourceSlotID
        let group5689Before = ctrl.state.freeformItems.filter { $0.groupID == gid5689 }
        let group5689MetaBefore = ctrl.state.freeformGroups.first { $0.id == gid5689 }?.layoutMeta

        ctrl.switchMode(to: .template)
        ctrl.selectTemplateByID("grid-2x2")
        ctrl.selectTemplateByID("grid-3x3")
        ctrl.placePhotosOnCanvas([replacementURL], replaceIndex: 0, insertIndex: nil)
        ctrl.switchMode(to: .freeform)

        let group5689After = ctrl.state.freeformItems.filter { $0.groupID == gid5689 }
        let group5689MetaAfter = ctrl.state.freeformGroups.first { $0.id == gid5689 }?.layoutMeta
        let photo1After = ctrl.state.freeformItems.first { $0.sourceSlotID == photo1SlotID }
        if let cg = CollageRenderer.renderFinalCGImage(state: ctrl.state, highResScale: 1.0) {
            _ = CollageRenderer.write(cgImage: cg, to: out.appendingPathComponent("v3-2a-after-template-roundtrip.jpg"), format: .jpeg)
        }
        check(ctrl.state.freeformItems.count == 9
              && group5689After == group5689Before
              && group5689MetaAfter == group5689MetaBefore
              && photo1After?.url == replacementURL,
              "V3_2a [Priority 02a]: Template 2x2->3x3 expand + replace cell 0 keeps Freeform group (5,6,8,9) & frames 100% intact and only swaps photo 1->R")

        // ------------------------------------------------------------------
        // V3_2b [Priority 02b]: 自由拼把第 5 张换为 R -> 经过 2×2 模板中转 -> 长图换第 1 张为 9 -> 回自由拼：第 1 张为 9 且第 5 张仍为 R！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: ninePhotos, initialCanvasURLs: ninePhotos, from: nil)
        ctrl.switchMode(to: .freeform)
        let idx5 = ctrl.state.freeformItems.firstIndex { $0.url == ninePhotos[4] }!
        let slot5 = ctrl.state.freeformItems[idx5].sourceSlotID
        let slot1 = ctrl.state.freeformItems.first { $0.url == ninePhotos[0] }!.sourceSlotID
        ctrl.placePhotosOnCanvas([replacementURL], replaceIndex: idx5, insertIndex: nil)
        ctrl.switchMode(to: .template)
        ctrl.selectTemplateByID("grid-2x2")
        ctrl.switchMode(to: .strip)
        let stripHasRAt5 = ctrl.state.stripItems.first { $0.sourceSlotID == slot5 }?.url == replacementURL
        let stripIdx1 = ctrl.state.stripItems.firstIndex { $0.sourceSlotID == slot1 }!
        ctrl.placePhotosOnCanvas([ninePhotos[8]], replaceIndex: stripIdx1, insertIndex: nil)
        ctrl.switchMode(to: .freeform)
        let freeSlot1URL = ctrl.state.freeformItems.first { $0.sourceSlotID == slot1 }?.url
        let freeSlot5URL = ctrl.state.freeformItems.first { $0.sourceSlotID == slot5 }?.url
        check(stripHasRAt5 && freeSlot1URL == ninePhotos[8] && freeSlot5URL == replacementURL,
              "V3_2b [Priority 02b]: Detouring via 2x2 Template to Strip preserves Freeform 5->R and cleanly syncs Strip 1->9 back")

        // ------------------------------------------------------------------
        // V3_3 [Priority 03]: 自由拼复制第 1 张相框并把副本换为 R -> 5 个独立 sourceSlotID -> 切长图有 5 张含 R -> 长图把原 1 换为 9 -> 回自由拼副本仍为 R！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        let orig1Idx = ctrl.state.freeformItems.firstIndex { $0.url == ninePhotos[0] }!
        let orig1Slot = ctrl.state.freeformItems[orig1Idx].sourceSlotID
        ctrl.duplicateFreeform(at: orig1Idx)
        let copyIdx = ctrl.state.freeformItems.count - 1
        let copySlot = ctrl.state.freeformItems[copyIdx].sourceSlotID
        ctrl.placePhotosOnCanvas([replacementURL], replaceIndex: copyIdx, insertIndex: nil)
        let uniqueSlots = Set(ctrl.state.freeformItems.map(\.sourceSlotID))
        ctrl.switchMode(to: .strip)
        let stripCount = ctrl.state.stripItems.count
        let stripHasR = ctrl.state.stripItems.contains { $0.sourceSlotID == copySlot && $0.url == replacementURL }
        let stripOrig1Idx = ctrl.state.stripItems.firstIndex { $0.sourceSlotID == orig1Slot }!
        ctrl.placePhotosOnCanvas([ninePhotos[8]], replaceIndex: stripOrig1Idx, insertIndex: nil)
        ctrl.switchMode(to: .freeform)
        let finalOrig1 = ctrl.state.freeformItems.first { $0.sourceSlotID == orig1Slot }?.url
        let finalCopy = ctrl.state.freeformItems.first { $0.sourceSlotID == copySlot }?.url
        check(orig1Slot != copySlot && uniqueSlots.count == 5 && stripCount == 5 && stripHasR
              && finalOrig1 == ninePhotos[8] && finalCopy == replacementURL,
              "V3_3 [Priority 03]: Duplicated frame gets independent sourceSlotID (5 unique), appears in Strip, and stays R when original 1->9")

        // ------------------------------------------------------------------
        // V3_4a & V3_4b [Selection Scope]: 组内只选 2/4 改预设间距绝不动任何相框；组内全选 4/4 保存可复用组合 & 再按 ⌘G 均保留 layoutMeta！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.selectFreeformItems(ids: Set(ctrl.state.freeformItems.map(\.id)))
        let gidScope = ctrl.applyLocalTemplateToSelection(
            kind: .grid(cols: 2, rows: 2), spacingH: 48, spacingV: 24,
            explicitBounds: CGRect(x: 0.08, y: 0.08, width: 0.62, height: 0.50)
        )!
        ctrl.enterGroupEdit(gidScope)
        let membersScope = ctrl.state.freeformItems.filter { $0.groupID == gidScope }
        ctrl.selectFreeformItems(ids: Set(membersScope.prefix(2).map(\.id)), editingGroup: gidScope)
        let itemsBeforePreset = ctrl.state.freeformItems
        ctrl.updateSelectedGroupSpacing(spacingH: 130, spacingV: 24, commit: true)
        let itemsAfterPreset = ctrl.state.freeformItems
        check(itemsBeforePreset == itemsAfterPreset,
              "V3_4a [Selection Scope]: Adjusting preset spacing with 2 of 4 members selected inside group touches ZERO frames")

        // 组内全选 4/4 -> 保存可复用组合保留 layoutMeta，再按 ⌘G 也保留 layoutMeta
        ctrl.selectFreeformItems(ids: Set(membersScope.map(\.id)), editingGroup: gidScope)
        let savedInsideFull = ctrl.saveSelectionToOutputBox(preferredName: "组内全选", synchronous: true)
        let savedMetaOK = (savedInsideFull?.reusableGroup?.layoutMeta?.spacingH == 48
                           && savedInsideFull?.reusableGroup?.layoutMeta?.spacingV == 24)
        ctrl.groupSelectedItems()
        let regroupMetaOK = (ctrl.state.freeformGroups.first { $0.id == gidScope }?.layoutMeta?.spacingH == 48)
        check(savedMetaOK && regroupMetaOK,
              "V3_4b [Selection Scope]: Selecting all 4 members inside group edit preserves layoutMeta on Save to Output Box & Cmd+G")

        // ------------------------------------------------------------------
        // V3_5 [Secondary 05]: 照片盒 9 张、画布 4 张白底 -> 主动清空画布 -> 切长图再回自由拼：仍为 0 张且底色仍为纯白 #FFFFFF！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: ninePhotos, initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        var sWhite = ctrl.state
        sWhite.background = .solid("#FFFFFF")
        ctrl.commitState(sWhite, actionName: "v3-5-white")
        ctrl.clearCurrentCanvas()
        ctrl.switchMode(to: .strip)
        let stripAfterClear = ctrl.state.stripItems.count
        ctrl.switchMode(to: .freeform)
        check(stripAfterClear == 0
              && ctrl.state.freeformItems.isEmpty
              && ctrl.state.background == .solid("#FFFFFF"),
              "V3_5 [Clear Canvas]: Clearing Freeform -> Strip -> Freeform stays empty (0 items) & keeps #FFFFFF background")

        // ------------------------------------------------------------------
        // V3_6 [Secondary 06]: 组外直接替换组内第 0 格 -> 保持整组 4 张选中且不在组内编辑，后续拖动 4 张整体移动！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.selectFreeformItems(ids: Set(ctrl.state.freeformItems.map(\.id)))
        let gidDrop = ctrl.applyLocalTemplateToSelection(
            kind: .grid(cols: 2, rows: 2), spacingH: 24, spacingV: 24,
            explicitBounds: CGRect(x: 0.10, y: 0.10, width: 0.56, height: 0.44)
        )!
        let firstCellIdx = ctrl.state.freeformItems.firstIndex { $0.groupID == gidDrop }!
        let framesBeforeDropDrag = ctrl.state.freeformItems.map(\.frame)
        ctrl.placePhotosOnCanvas([replacementURL], replaceIndex: firstCellIdx, insertIndex: nil)
        let wholeGroupSelectedAfterDrop = (ctrl.editingGroupID == nil && ctrl.selectedIDs.count == 4)
        let c0 = ctrl.state.freeformItems[firstCellIdx].frame
        dispatchMouseDrag(in: ctrl,
                          fromNorm: CGPoint(x: c0.midX, y: c0.midY),
                          toNorm: CGPoint(x: c0.midX + 0.08, y: c0.midY + 0.06),
                          steps: 4)
        let movedAll4 = zip(framesBeforeDropDrag, ctrl.state.freeformItems.map(\.frame)).allSatisfy { before, after in
            abs((after.minX - before.minX) - (ctrl.state.freeformItems[0].frame.minX - framesBeforeDropDrag[0].minX)) < 0.002
            && (after.minX - before.minX) > 0.04
        }
        check(wholeGroupSelectedAfterDrop && movedAll4,
              "V3_6 [Direct Drop-Replace]: Replacing grouped cell outside group edit keeps full 4-item group selected so dragging moves all 4 together")

        // ------------------------------------------------------------------
        // V3_7 [Secondary 07]: 3:4 画布上 48/24px 网格切到 1:1 (2400×2400) -> 实际像素间距立即保持 48.00 / 24.00 px！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.selectFreeformItems(ids: Set(ctrl.state.freeformItems.map(\.id)))
        let gidRatio = ctrl.applyLocalTemplateToSelection(
            kind: .grid(cols: 2, rows: 2), spacingH: 48, spacingV: 24,
            explicitBounds: CGRect(x: 0.08, y: 0.08, width: 0.72, height: 0.62)
        )!
        ctrl.setCanvasPreset(.r1x1)
        let px1x1 = CollageRenderer.canvasPixelSize(for: ctrl.state)
        let rm = ctrl.state.freeformItems.filter { $0.groupID == gidRatio }
        let ratioGapH = (rm[1].frame.minX - rm[0].frame.maxX) * px1x1.width
        let ratioGapV = (rm[2].frame.minY - rm[0].frame.maxY) * px1x1.height
        if let cg = CollageRenderer.renderFinalCGImage(state: ctrl.state, highResScale: 1.0) {
            _ = CollageRenderer.write(cgImage: cg, to: out.appendingPathComponent("v3-7-ratio-1x1-reflow.jpg"), format: .jpeg)
        }
        check(px1x1 == CGSize(width: 2400, height: 2400)
              && abs(ratioGapH - 48.0) < 0.5 && abs(ratioGapV - 24.0) < 0.5,
              "V3_7 [Canvas Ratio Reflow]: Switching 3:4->1:1 immediately reflows 2x2 grid to exact 48/24px (got \(String(format: "%.2f/%.2f", ratioGapH, ratioGapV))px)")
    }

    // MARK: - 独立验收 v4 报告 3 大类（5 项）专项回归

    private static func runV4AuditRegressions(
        ctrl: CollageWindowController,
        ninePhotos: [URL],
        bgURL: URL?,
        out: URL
    ) {
        CollageOutputStore.shared.clearAll()

        // ------------------------------------------------------------------
        // V4_1a [v4 Priority]: 9 张进自由拼，删掉第 1 张（仍留在照片盒）-> 切模板点九宫格 -> 切长图 / 回自由拼：绝不把已移出的 1 带回！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: ninePhotos, initialCanvasURLs: ninePhotos, from: nil)
        ctrl.switchMode(to: .freeform)
        if let bg = bgURL {
            var s = ctrl.state; s.background = .image(bg); ctrl.commitState(s, actionName: "v4-1a-bg")
        }
        let photo1Item = ctrl.state.freeformItems.first { $0.url == ninePhotos[0] }!
        ctrl.selectFreeformItems(ids: [photo1Item.id])
        ctrl.canvasView.deleteSelectedItems()
        let countAfterDel = ctrl.state.freeformItems.count
        ctrl.switchMode(to: .template)
        ctrl.selectTemplateByID("grid-3x3")
        let tplNonNil1a = ctrl.state.templateItems.compactMap { $0 }
        let tplHasPhoto1 = tplNonNil1a.contains { $0.url == ninePhotos[0] }
        ctrl.switchMode(to: .strip)
        let stripCount1a = ctrl.state.stripItems.count
        let stripHasPhoto1 = ctrl.state.stripItems.contains { $0.url == ninePhotos[0] }
        ctrl.switchMode(to: .freeform)
        let freeCount1a = ctrl.state.freeformItems.count
        let freeHasPhoto1 = ctrl.state.freeformItems.contains { $0.url == ninePhotos[0] }
        if let cg = CollageRenderer.renderFinalCGImage(state: ctrl.state, highResScale: 1.0) {
            _ = CollageRenderer.write(cgImage: cg, to: out.appendingPathComponent("v4-1a-deleted1-stays-out.jpg"), format: .jpeg)
        }
        check(countAfterDel == 8
              && tplNonNil1a.count == 8 && !tplHasPhoto1
              && stripCount1a == 8 && !stripHasPhoto1
              && freeCount1a == 8 && !freeHasPhoto1,
              "V4_1a [v4 Priority 9-1]: Deleted photo 1 never returns after Template 3x3 -> Strip -> Freeform (tpl=\(tplNonNil1a.count), strip=\(stripCount1a), free=\(freeCount1a))")

        // ------------------------------------------------------------------
        // V4_1b [v4 Priority]: 照片盒 9 张、只选 4 张进画布 -> 切模板点九宫格 -> 切长图 / 回自由拼：只保留 4 张，绝不静默带入 5–9！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: ninePhotos, initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.switchMode(to: .template)
        ctrl.selectTemplateByID("grid-3x3")
        let tplNonNil1b = ctrl.state.templateItems.compactMap { $0 }
        ctrl.switchMode(to: .strip)
        let stripCount1b = ctrl.state.stripItems.count
        ctrl.switchMode(to: .freeform)
        let freeCount1b = ctrl.state.freeformItems.count
        let onlyFirst4 = Set(ctrl.state.freeformItems.map(\.url)) == Set(ninePhotos.prefix(4))
        check(tplNonNil1b.count == 4 && stripCount1b == 4 && freeCount1b == 4 && onlyFirst4,
              "V4_1b [v4 Priority 4-of-9]: Template 3x3 keeps empty slots instead of pulling unselected 5–9 from Photo Box (tpl=\(tplNonNil1b.count), strip=\(stripCount1b), free=\(freeCount1b))")

        // ------------------------------------------------------------------
        // V4_2 [v4 Crop Memory]: 模板九宫格第 9 张放大至 172% 并平移构图 -> 点 2×2 -> 再切回九宫格：第 9 张构图 100% 恢复！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: ninePhotos, initialCanvasURLs: ninePhotos, from: nil)
        ctrl.selectTemplateByID("grid-3x3")
        let beforeCrop = ctrl.state
        var afterCrop = beforeCrop
        if var ninth = afterCrop.templateItems[8] {
            ninth.contentScale = 1.72
            ninth.contentOffset = CGPoint(x: 0.36, y: -0.24)
            afterCrop.templateItems[8] = ninth
        }
        ctrl.canvasDidCommitState(from: beforeCrop, to: afterCrop, actionName: "v4-crop-cell9")
        ctrl.selectTemplateByID("grid-2x2")
        ctrl.selectTemplateByID("grid-3x3")
        let restored9 = ctrl.state.templateItems[8]
        check(restored9?.url == ninePhotos[8]
              && abs((restored9?.contentScale ?? 0) - 1.72) < 0.001
              && abs((restored9?.contentOffset.x ?? 0) - 0.36) < 0.001
              && abs((restored9?.contentOffset.y ?? 0) + 0.24) < 0.001,
              "V4_2 [v4 Crop Memory]: Template 3x3 -> 2x2 -> 3x3 restores cell 9 crop scale=\(String(format: "%.2f", restored9?.contentScale ?? 0)) offset=\(restored9?.contentOffset ?? .zero)")

        // ------------------------------------------------------------------
        // V4_3a & V4_3b [v4 Inside-Group Full Select]: 双击进 2×2 组(48/24px) -> ⌘A 全选 4 张 -> 方向键右移 & 缩放至 ~72%：layoutMeta 与 48/24px 固定间距 100% 保留！
        // ------------------------------------------------------------------
        ctrl.present(photoURLs: Array(ninePhotos.prefix(4)), initialCanvasURLs: Array(ninePhotos.prefix(4)), from: nil)
        ctrl.switchMode(to: .freeform)
        ctrl.selectFreeformItems(ids: Set(ctrl.state.freeformItems.map(\.id)))
        let gidIn = ctrl.applyLocalTemplateToSelection(
            kind: .grid(cols: 2, rows: 2), spacingH: 48, spacingV: 24,
            explicitBounds: CGRect(x: 0.10, y: 0.10, width: 0.68, height: 0.54)
        )!
        ctrl.enterGroupEdit(gidIn)
        // 用窗口级 ⌘A 全选组内全部 4 张
        if let win = ctrl.window,
           let evA = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command],
                                      timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: win.windowNumber, context: nil,
                                      characters: "a", charactersIgnoringModifiers: "a",
                                      isARepeat: false, keyCode: 0) {
            _ = win.performKeyEquivalent(with: evA)
        }
        let boundsBeforeNudge = ctrl.state.freeformGroups.first { $0.id == gidIn }?.layoutMeta?.bounds
        let x0BeforeNudge = ctrl.state.freeformItems.first { $0.groupID == gidIn }!.frame.minX
        // 按右方向键微调
        if let win = ctrl.window,
           let evRight = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: win.windowNumber, context: nil,
                                          characters: String(UnicodeScalar(NSRightArrowFunctionKey)!),
                                          charactersIgnoringModifiers: String(UnicodeScalar(NSRightArrowFunctionKey)!),
                                          isARepeat: false, keyCode: 124) {
            ctrl.canvasView.keyDown(with: evRight)
        }
        let metaAfterNudge = ctrl.state.freeformGroups.first { $0.id == gidIn }?.layoutMeta
        let x0AfterNudge = ctrl.state.freeformItems.first { $0.groupID == gidIn }!.frame.minX
        let savedAfterNudge = ctrl.saveSelectionToOutputBox(preferredName: "组内全选微调", synchronous: true)
        check(ctrl.editingGroupID == gidIn
              && ctrl.selectedIDs.count == 4
              && x0AfterNudge > x0BeforeNudge + 0.0003
              && metaAfterNudge?.spacingH == 48 && metaAfterNudge?.spacingV == 24
              && (metaAfterNudge?.bounds.minX ?? 0) > (boundsBeforeNudge?.minX ?? 0) + 0.0003
              && savedAfterNudge?.reusableGroup?.layoutMeta?.spacingH == 48,
              "V4_3a [v4 Inside-Group Select-All Nudge]: Arrow nudge with all 4 selected inside group keeps 48/24px layoutMeta & Output Box metadata intact")

        // 继续在组内全选状态下，真实鼠标拖角缩小至约 72%
        let bScale0 = metaAfterNudge!.bounds
        dispatchMouseDrag(in: ctrl,
                          fromNorm: CGPoint(x: bScale0.maxX, y: bScale0.maxY),
                          toNorm: CGPoint(x: bScale0.minX + bScale0.width * 0.72, y: bScale0.minY + bScale0.height * 0.72),
                          steps: 5)
        let metaAfterScale = ctrl.state.freeformGroups.first { $0.id == gidIn }?.layoutMeta
        let expPx4 = CollageRenderer.canvasPixelSize(for: ctrl.state)
        let m4 = ctrl.state.freeformItems.filter { $0.groupID == gidIn }
        let g4H = (m4[1].frame.minX - m4[0].frame.maxX) * expPx4.width
        let g4V = (m4[2].frame.minY - m4[0].frame.maxY) * expPx4.height
        check(metaAfterScale?.spacingH == 48 && metaAfterScale?.spacingV == 24
              && (metaAfterScale?.bounds.width ?? 1) < bScale0.width * 0.80
              && abs(g4H - 48.0) < 0.6 && abs(g4V - 24.0) < 0.6,
              "V4_3b [v4 Inside-Group Select-All Resize]: Scaling all 4 inside group edit to ~72% preserves exact 48/24px gaps (got \(String(format: "%.2f/%.2f", g4H, g4V))px)")
    }
}
