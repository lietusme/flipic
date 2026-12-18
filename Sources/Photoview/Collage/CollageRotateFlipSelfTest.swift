import AppKit

extension CollageSelfTest {
    private struct Pixels {
        let w: Int, h: Int
        let data: [UInt8]
        func rgb(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let cx = min(w - 1, max(0, x)), cy = min(h - 1, max(0, y))
            let i = (cy * w + cx) * 4
            return (Int(data[i]), Int(data[i + 1]), Int(data[i + 2]))
        }
    }

    private enum Mirror { case none, horizontal, vertical }

    private static func pixels(_ cg: CGImage) -> Pixels? {
        let w = cg.width, h = cg.height
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let ptr = ctx.data else { return nil }
        return Pixels(w: w, h: h, data: Array(UnsafeBufferPointer(start: ptr.assumingMemoryBound(to: UInt8.self), count: w * h * 4)))
    }

    /// a 与 b（按 mirror 镜像后）逐像素差超过阈值的像素个数。
    private static func differingPixels(_ a: Pixels, _ b: Pixels, mirror: Mirror, threshold: Int = 60) -> Int {
        guard a.w == b.w, a.h == b.h else { return Int.max }
        var n = 0
        for y in stride(from: 0, to: a.h, by: 2) {
            for x in stride(from: 0, to: a.w, by: 2) {
                let bx = mirror == .horizontal ? a.w - 1 - x : x
                let by = mirror == .vertical ? a.h - 1 - y : y
                let p = a.rgb(x, y), q = b.rgb(bx, by)
                if abs(p.0 - q.0) + abs(p.1 - q.1) + abs(p.2 - q.2) > threshold { n += 1 }
            }
        }
        return n
    }

    private static func colorName(_ c: (Int, Int, Int)) -> String {
        let table: [(String, (Int, Int, Int))] = [("red", (220, 40, 40)), ("green", (40, 180, 60)),
                                                   ("blue", (40, 70, 220)), ("yellow", (235, 210, 40))]
        return table.min { d($0.1, c) < d($1.1, c) }!.0
    }
    private static func d(_ a: (Int, Int, Int), _ b: (Int, Int, Int)) -> Int {
        abs(a.0 - b.0) + abs(a.1 - b.1) + abs(a.2 - b.2)
    }

    /// 四个象限中心的颜色名：左上、右上、左下、右下。
    private static func quadrants(_ p: Pixels, in r: CGRect) -> [String] {
        [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)].map { fx, fy in
            colorName(p.rgb(Int(r.minX + r.width * fx), Int(r.minY + r.height * fy)))
        }
    }

    private static func writeQuadrantPhoto(to url: URL) -> Bool {
        let w = 600, h = 400
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        func fill(_ rgb: (CGFloat, CGFloat, CGFloat), _ r: CGRect) {
            ctx.setFillColor(CGColor(red: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255, alpha: 1)); ctx.fill(r)
        }
        // CG 原点在左下：上半部分在 y = h/2 以上。
        fill((220, 40, 40), CGRect(x: 0, y: h / 2, width: w / 2, height: h / 2))        // 左上 红
        fill((40, 180, 60), CGRect(x: w / 2, y: h / 2, width: w / 2, height: h / 2))    // 右上 绿
        fill((40, 70, 220), CGRect(x: 0, y: 0, width: w / 2, height: h / 2))            // 左下 蓝
        fill((235, 210, 40), CGRect(x: w / 2, y: 0, width: w / 2, height: h / 2))       // 右下 黄
        guard let cg = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, cg, nil)
        return CGImageDestinationFinalize(dest)
    }

    static func verifyRotateFlip(_ ctrl: CollageWindowController, _ out: URL) {
        guard let window = ctrl.window else { check(false, "RotateFlip: window"); return }
        func record(_ ok: Bool, _ name: String) { check(ok, "RotateFlip: " + name) }
        func spin(_ t: TimeInterval = 0.12) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }
        func near(_ a: CGFloat, _ b: CGFloat, _ eps: CGFloat = 0.01) -> Bool { abs(a - b) < eps }

        let photo = out.appendingPathComponent("rotate-quadrants.png")
        guard writeQuadrantPhoto(to: photo) else { record(false, "fixture photo"); return }
        ctrl.present(photoURLs: [photo])
        ctrl.switchMode(to: .freeform)
        let canvas = ctrl.canvasView
        let px = CollageRenderer.canvasPixelSize(for: ctrl.state)

        // ---- 1. 角度归一化、吸附 ----
        let norm: [(CGFloat, CGFloat)] = [(270, -90), (360, 0), (180, 180), (-180, -180), (-270, 90), (450, 90), (540, 180), (720, 0), (-90, -90), (30, 30)]
        record(norm.allSatisfy { near(CollageRotation.normalized($0.0), $0.1, 0.001) }, "90/180/270/360 normalise to -180...180")
        record(CollageRotation.snap15(37) == 30 && CollageRotation.snap15(38) == 45 && CollageRotation.snap15(-100) == -105,
               "Shift snaps to 15 degree steps")
        record(CollageRotation.detent(88) == 90 && CollageRotation.detent(-179) == -180 && CollageRotation.detent(1.5) == 0
               && CollageRotation.detent(80) == 80, "slider detents at 0 / +-90 / +-180 only when close")
        record(Set([CollageCanvasView.rotateTitle(turns: -1), CollageCanvasView.rotateTitle(turns: 1),
                    CollageCanvasView.flipTitle(.horizontal), CollageCanvasView.flipTitle(.vertical)]).count == 4,
               "undo names are distinct")

        // ---- 2. 夹具：中间一张方形照片，居中，旋转测试用 ----
        let side: CGFloat = 0.5
        let h = side * px.width / px.height
        var base = CollageDocumentState()
        base.mode = .freeform
        base.background = .solid("#808080")
        var item = CollageItem(url: photo, frame: CGRect(x: 0.5 - side / 2, y: 0.5 - h / 2, width: side, height: h))
        item.aspectLock = .free
        item.imageAspect = 1.5
        base.freeformItems = [item]
        base.photoSlots = []
        ctrl.commitState(base, actionName: "fixture")
        canvas.fitCanvasToWindow()
        window.layoutIfNeeded()
        spin()

        func render(_ s: CollageDocumentState, scope: CollageRenderer.OutputScope = .canvas) -> Pixels? {
            CollageRenderer.renderFinalCGImage(state: s, scope: scope).flatMap(pixels)
        }
        func itemRectPx(_ s: CollageDocumentState) -> CGRect {
            let f = s.freeformItems[0].frame
            return CGRect(x: f.minX * px.width, y: f.minY * px.height, width: f.width * px.width, height: f.height * px.height)
        }
        guard let plain = render(base) else { record(false, "render base"); return }
        let r0 = itemRectPx(base)
        record(quadrants(plain, in: r0) == ["red", "green", "blue", "yellow"], "fixture quadrants as expected \(quadrants(plain, in: r0))")

        // ---- 3. 单张照片：旋转 90 度，导出像素 ----
        let id = base.freeformItems[0].id
        let r90 = base.rotatingFreeform(ids: [id], by: 90)
        if let p = render(r90) {
            // 顺时针 90 度：左下 -> 左上，左上 -> 右上
            record(quadrants(p, in: r0) == ["blue", "red", "yellow", "green"], "export: 90 degrees clockwise \(quadrants(p, in: r0))")
        } else { record(false, "render 90") }
        if let p = render(base.rotatingFreeform(ids: [id], by: 180)) {
            record(quadrants(p, in: r0) == ["yellow", "blue", "green", "red"], "export: 180 degrees")
        } else { record(false, "render 180") }
        record(base.settingRotation(id: id, to: 270).freeformItems[0].rotationDegrees == -90
               && base.settingRotation(id: id, to: 360).freeformItems[0].rotationDegrees == 0,
               "typed 270 becomes -90, 360 becomes 0")
        let v90 = base.rotatingFreeform(ids: [id], by: 90).visualFrame(of: base.rotatingFreeform(ids: [id], by: 90).freeformItems[0])
        record(near(v90.width * px.width, side * px.width, 0.5) && near(v90.height * px.height, side * px.width, 0.5),
               "square item keeps square axis-aligned bounds at 90")

        // ---- 4. 翻转：与镜像参考比对 ----
        let tilted = base.rotatingFreeform(ids: [id], by: 30)
        guard let tiltedPx = render(tilted) else { record(false, "render tilted"); return }
        for (axis, mirror, label) in [(CollageFlipAxis.horizontal, Mirror.horizontal, "horizontal"), (.vertical, .vertical, "vertical")] {
            // 未旋转
            if let flipped = render(base.flippingFreeform(ids: [id], axis: axis)) {
                let versusMirror = differingPixels(flipped, plain, mirror: mirror)
                let versusSelf = differingPixels(flipped, plain, mirror: .none)
                record(versusMirror < 400 && versusSelf > 4000, "export: \(label) flip equals mirrored reference (\(versusMirror) vs \(versusSelf))")
            } else { record(false, "render flip \(label)") }
            // 旋转 30 度后再翻转：整体看上去就是照镜子
            if let flipped = render(tilted.flippingFreeform(ids: [id], axis: axis)) {
                let versusMirror = differingPixels(flipped, tiltedPx, mirror: mirror)
                record(versusMirror < 800, "export: \(label) flip of a 30 degree item mirrors the whole look (\(versusMirror))")
            } else { record(false, "render tilted flip \(label)") }
            // 选区导出（拖出 PNG、复制、成品盒走同一条路径）
            let sel = [base.freeformItems[0]]
            let flippedSel = base.flippingFreeform(ids: [id], axis: axis)
            if let a = render(base, scope: .selection(sel, white: false)), let b = render(flippedSel, scope: .selection([flippedSel.freeformItems[0]], white: false)) {
                record(differingPixels(b, a, mirror: mirror) < 400, "selection PNG: \(label) flip mirrors")
            } else { record(false, "selection render \(label)") }
        }
        var twice = base
        twice = twice.flippingFreeform(ids: [id], axis: .horizontal).flippingFreeform(ids: [id], axis: .horizontal)
        record(twice.freeformItems[0].isFlippedH == false && twice.freeformItems[0].frame == base.freeformItems[0].frame,
               "flipping twice returns to the original")

        // ---- 5. 文字翻转，仍可编辑 ----
        var textBase = base
        var textItem = textBase.freeformItems[0]
        textItem.textLayer = CollageTextLayer(text: "Fy", lineWidth: 700)
        textItem.frame = CGRect(x: 0.2, y: 0.4, width: 0.6, height: 0.2)
        textBase.freeformItems = [textItem]
        let tid = textItem.id
        if let t0 = render(textBase), let tf = render(textBase.flippingFreeform(ids: [tid], axis: .horizontal)) {
            // 文字在相框内居中，相框也居中，整幅画布镜像即可对照。
            record(differingPixels(tf, t0, mirror: .horizontal) < 400 && differingPixels(tf, t0, mirror: .none) > 300,
                   "text flip renders mirrored")
        } else { record(false, "text render") }
        let flippedText = textBase.flippingFreeform(ids: [tid], axis: .horizontal).freeformItems[0]
        record(flippedText.textLayer?.text == "Fy" && flippedText.isFlippedH, "flipped text stays a text layer with its string")

        // ---- 6. 组合旋转：成员绕整体中心转，各自再转同样角度 ----
        var grp = base
        var a = grp.freeformItems[0]; a.frame = CGRect(x: 0.1, y: 0.2, width: 0.2, height: 0.1); a.groupID = UUID()
        var b = a; b.id = UUID(); b.frame = CGRect(x: 0.5, y: 0.2, width: 0.2, height: 0.1)
        let gid = a.groupID!
        b.groupID = gid
        grp.freeformItems = [a, b]
        grp.freeformGroups = [CollageGroup(id: gid, name: "g")]
        let union0 = grp.visualUnion(of: [a.id, b.id])!
        let turned = grp.rotatingFreeform(ids: [a.id, b.id], by: 90)
        let cx = union0.midX * px.width, cy = union0.midY * px.height
        let ca = CGPoint(x: a.frame.midX * px.width - cx, y: a.frame.midY * px.height - cy)
        let expectA = CGPoint(x: (cx - ca.y) / px.width, y: (cy + ca.x) / px.height)
        let gotA = turned.freeformItems[0].frame
        record(near(gotA.midX, expectA.x, 0.0005) && near(gotA.midY, expectA.y, 0.0005)
               && turned.freeformItems.allSatisfy { near($0.rotationDegrees, 90, 0.001) },
               "group rotation turns members around the group centre")
        let union1 = turned.visualUnion(of: [a.id, b.id])!
        record(near(union1.width * px.width, union0.height * px.height, 1) && near(union1.height * px.height, union0.width * px.width, 1)
               && near(union1.midX, union0.midX, 0.0005) && near(union1.midY, union0.midY, 0.0005),
               "group bounds swap width and height about the same centre")
        let mirroredGroup = grp.flippingFreeform(ids: [a.id, b.id], axis: .horizontal)
        record(near(mirroredGroup.freeformItems[0].frame.midX, 2 * union0.midX - a.frame.midX, 0.0005)
               && mirroredGroup.freeformItems.allSatisfy { $0.isFlippedH }, "group flip mirrors member positions and content")

        // ---- 7. 对齐：旋转后的外框参与 ----
        var align = grp
        align.freeformItems[0].rotationDegrees = 90
        align.freeformItems[0].groupID = nil
        align.freeformItems[1].groupID = nil
        align.freeformGroups = []
        let vis0 = align.visualFrame(of: align.freeformItems[0])
        if let aligned = align.arranged(.alignLeft, ids: [align.freeformItems[0].id, align.freeformItems[1].id]) {
            let left0 = aligned.visualFrame(of: aligned.freeformItems[0]).minX
            let left1 = aligned.visualFrame(of: aligned.freeformItems[1]).minX
            record(near(left0, left1, 0.0003) && vis0.width < align.freeformItems[0].frame.width, "align left uses rotated bounds")
        } else { record(false, "align left produced nothing") }

        // ---- 8. 老草稿与新字段的编码 ----
        if let data = try? JSONEncoder().encode(base),
           var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            func strip(_ any: Any) -> Any {
                if var dict = any as? [String: Any] {
                    for k in ["flipH", "flipV", "contentTurns"] { dict.removeValue(forKey: k) }
                    return dict.mapValues(strip)
                }
                if let arr = any as? [Any] { return arr.map(strip) }
                return any
            }
            obj = strip(obj) as? [String: Any] ?? obj
            let old = try? JSONSerialization.data(withJSONObject: obj)
            let decoded = old.flatMap { try? JSONDecoder().decode(CollageDocumentState.self, from: $0) }
            record(decoded?.freeformItems.first?.isFlippedH == false && decoded?.freeformItems.first?.turnsNormalized == 0,
                   "old draft without flip fields decodes as unflipped")
        } else { record(false, "encode base") }
        var flaggedState = base.flippingFreeform(ids: [id], axis: .vertical)
        flaggedState = flaggedState.rotatingFreeform(ids: [id], by: 270)
        if let data = try? JSONEncoder().encode(flaggedState), let back = try? JSONDecoder().decode(CollageDocumentState.self, from: data) {
            record(back == flaggedState && back.freeformItems[0].isFlippedV && near(back.freeformItems[0].rotationDegrees, -90, 0.001),
                   "flip flags and rotation survive a draft round trip")
        } else { record(false, "draft round trip") }

        // ---- 9. 画布：命中、按钮、快捷键、旋转手柄、撤销 ----
        func viewEvent(_ type: NSEvent.EventType, _ viewPt: CGPoint, _ mods: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: canvas.convert(viewPt, to: nil), modifierFlags: mods,
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 31, clickCount: 1, pressure: 1)!
        }
        func normEvent(_ type: NSEvent.EventType, _ n: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: canvasNormToWindowPt(n, canvas: canvas), modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 32, clickCount: 1, pressure: 1)!
        }
        func click(_ n: CGPoint) { canvas.mouseDown(with: normEvent(.leftMouseDown, n)); canvas.mouseUp(with: normEvent(.leftMouseUp, n)) }
        func key(_ chars: String, _ mods: NSEvent.ModifierFlags) -> Bool {
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: chars,
                                           charactersIgnoringModifiers: chars, isARepeat: false, keyCode: 0) else { return false }
            return ctrl.handleWindowKeyEquivalent(e)
        }
        func current() -> CollageItem { ctrl.state.freeformItems[0] }

        // 命中：细长条旋转 90 度后，只有旋转后的形状可点
        var bar = base
        bar.freeformItems[0].frame = CGRect(x: 0.2, y: 0.5 - 0.05 * px.width / px.height / 2 * 2, width: 0.6, height: 0.1 * px.width / px.height * 0.5)
        bar = bar.rotatingFreeform(ids: [id], by: 90)
        ctrl.commitState(bar, actionName: "bar")
        canvas.fitCanvasToWindow(); window.layoutIfNeeded(); spin()
        click(CGPoint(x: 0.05, y: 0.05))
        click(CGPoint(x: 0.5, y: 0.5 - 0.2))
        record(canvas.selectedIDs == [id], "hit test: tall area of a 90 degree bar selects it")
        click(CGPoint(x: 0.05, y: 0.05))
        click(CGPoint(x: 0.5 + 0.25, y: 0.5))
        record(canvas.selectedIDs.isEmpty, "hit test: empty corner of the old unrotated frame does not select")

        ctrl.commitState(base, actionName: "reset")
        canvas.fitCanvasToWindow(); window.layoutIfNeeded(); spin()
        click(CGPoint(x: 0.5, y: 0.5))
        record(canvas.selectedIDs == [id], "select the photo")
        let undoBase = ctrl.undoStack.count
        record(canvas.rotateSelection(quarterTurns: 1) && near(current().rotationDegrees, 90, 0.001), "button: rotate right 90")
        record(canvas.rotateSelection(quarterTurns: 1) && near(current().rotationDegrees, 180, 0.001), "button: right again = 180")
        _ = canvas.rotateSelection(quarterTurns: 1)
        record(near(current().rotationDegrees, -90, 0.001), "button: third right turn is -90")
        _ = canvas.rotateSelection(quarterTurns: 1)
        record(near(current().rotationDegrees, 0, 0.001), "button: four right turns return to 0")
        _ = canvas.rotateSelection(quarterTurns: -1)
        record(near(current().rotationDegrees, -90, 0.001), "button: rotate left 90")
        record(ctrl.undoStack.count == undoBase + 5, "each rotate is one undo step (\(ctrl.undoStack.count - undoBase))")
        ctrl.performUndo()
        record(near(current().rotationDegrees, 0, 0.001), "undo reverts exactly one rotation")
        ctrl.performRedo()
        record(near(current().rotationDegrees, -90, 0.001), "redo re-applies it")
        ctrl.performUndo()

        let flipBefore = ctrl.undoStack.count
        _ = canvas.flipSelection(.horizontal)
        record(current().isFlippedH && ctrl.undoStack.count == flipBefore + 1, "button: flip horizontal is one undo step")
        ctrl.performUndo()
        record(!current().isFlippedH, "undo reverts the flip")

        // 快捷键
        record(key("]", .command) && near(current().rotationDegrees, 90, 0.001), "shortcut Cmd-] rotates right")
        record(key("[", .command) && near(current().rotationDegrees, 0, 0.001), "shortcut Cmd-[ rotates left")
        record(key("h", [.command, .shift]) && current().isFlippedH, "shortcut Shift-Cmd-H flips horizontally")
        record(key("v", [.command, .shift]) && current().isFlippedV, "shortcut Shift-Cmd-V flips vertically")
        ctrl.commitState(base, actionName: "reset")
        canvas.fitCanvasToWindow(); window.layoutIfNeeded(); spin()
        click(CGPoint(x: 0.5, y: 0.5))

        // 滑块路径：拖动只预览，松手一步撤销
        let sliderBefore = ctrl.undoStack.count
        ctrl.setRotation(ofItem: id, degrees: 40, commit: false)
        ctrl.setRotation(ofItem: id, degrees: 55, commit: false)
        record(ctrl.undoStack.count == sliderBefore, "slider drag does not add undo steps")
        ctrl.setRotation(ofItem: id, degrees: 270, commit: true)
        record(near(current().rotationDegrees, -90, 0.001) && ctrl.undoStack.count == sliderBefore + 1,
               "slider/number commit: 270 -> -90 in one undo step")
        ctrl.performUndo()
        record(near(current().rotationDegrees, 0, 0.001), "undo returns to the value before the drag")

        // 旋转手柄：Shift 以 15 度为步长
        spin()
        guard let handle = canvas.currentRotationHandleCenter(),
              let unionView = canvas.selectedUnionViewRect else { record(false, "rotation handle visible"); return }
        record(handle.y > unionView.maxY, "rotation handle sits above the top-centre handle")
        let center = CGPoint(x: unionView.midX, y: unionView.midY)
        func point(atDegrees deg: CGFloat, radius: CGFloat = 160) -> CGPoint {
            CGPoint(x: center.x + radius * sin(deg * .pi / 180), y: center.y + radius * cos(deg * .pi / 180))
        }
        func dragHandle(toDegrees deg: CGFloat, shift: Bool) {
            let mods: NSEvent.ModifierFlags = shift ? [.shift] : []
            canvas.mouseDown(with: viewEvent(.leftMouseDown, handle, mods))
            for s in 1...5 {
                let t = deg * CGFloat(s) / 5
                canvas.mouseDragged(with: viewEvent(.leftMouseDragged, point(atDegrees: t), mods))
            }
            canvas.mouseUp(with: viewEvent(.leftMouseUp, point(atDegrees: deg), mods))
        }
        let handleBefore = ctrl.undoStack.count
        dragHandle(toDegrees: 37, shift: true)
        record(near(current().rotationDegrees, 30, 0.01), "handle drag with Shift snaps to 15 degrees (got \(current().rotationDegrees))")
        record(ctrl.undoStack.count == handleBefore + 1, "handle drag is one undo step")
        ctrl.performUndo()
        spin()
        if let h2 = canvas.currentRotationHandleCenter(), near(h2.x, handle.x, 0.5) {
            dragHandle(toDegrees: 37, shift: false)
            record(near(current().rotationDegrees, 37, 0.6), "handle drag without Shift is free (got \(current().rotationDegrees))")
        } else { record(false, "handle back in place after undo") }
        ctrl.performUndo()

        // ---- 10. 模板格：框内内容旋转 90 度与翻转 ----
        var tpl = CollageDocumentState()
        tpl.mode = .template
        tpl.useCustomGrid = true
        tpl.customCols = 1; tpl.customRows = 1
        tpl.templateMarginH = 0; tpl.templateMarginV = 0
        tpl.templateSpacingH = 0; tpl.templateSpacingV = 0
        var cell = CollageItem(url: photo, frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        cell.imageAspect = 1.5
        tpl.templateItems = [cell]
        guard let t0 = render(tpl) else { record(false, "template render"); return }
        let full = CGRect(x: 0, y: 0, width: t0.w, height: t0.h)
        record(quadrants(t0, in: full) == ["red", "green", "blue", "yellow"], "template baseline \(quadrants(t0, in: full))")
        if let t1 = render(tpl.rotatingContent(modeIndex: 0, turns: 1)) {
            record(quadrants(t1, in: full) == ["blue", "red", "yellow", "green"], "template cell: rotate content 90 clockwise")
        } else { record(false, "template rotate render") }
        if let t2 = render(tpl.flippingContent(modeIndex: 0, axis: .horizontal)), let t3 = render(tpl.flippingContent(modeIndex: 0, axis: .vertical)) {
            record(quadrants(t2, in: full) == ["green", "red", "yellow", "blue"]
                   && quadrants(t3, in: full) == ["blue", "yellow", "red", "green"], "template cell: flips mirror the content")
        } else { record(false, "template flip render") }
        var strip = tpl
        strip.mode = .strip
        strip.stripItems = [cell]
        if let s0 = render(strip), let s1 = render(strip.rotatingContent(modeIndex: 0, turns: -1)) {
            record(s1.w != s0.w || s1.h != s0.h || differingPixels(s1, s0, mirror: .none) > 1000, "strip item rotates its content")
        } else { record(false, "strip render") }

        // ---- 11. 截图 ----
        ctrl.commitState(base, actionName: "shots")
        click(CGPoint(x: 0.5, y: 0.5))
        _ = canvas.rotateSelection(quarterTurns: 1)
        canvas.fitCanvasToWindow(); window.layoutIfNeeded(); spin(0.3)
        snapshotWindow(window, to: out.appendingPathComponent("rotate-photo-90.png"))
        ctrl.commitState(textBase, actionName: "shots text")
        canvas.fitCanvasToWindow(); window.layoutIfNeeded(); spin()
        click(CGPoint(x: 0.5, y: 0.5))
        _ = canvas.flipSelection(.horizontal)
        _ = canvas.rotateSelection(quarterTurns: -1)
        window.layoutIfNeeded(); spin(0.3)
        snapshotWindow(window, to: out.appendingPathComponent("rotate-text-flipped.png"))
        ctrl.commitState(base, actionName: "shots inspector")
        click(CGPoint(x: 0.5, y: 0.5))
        ctrl.setRotation(ofItem: id, degrees: -135, commit: true)
        window.layoutIfNeeded(); spin(0.3)
        snapshotWindow(window, to: out.appendingPathComponent("rotate-inspector.png"))
    }
}
