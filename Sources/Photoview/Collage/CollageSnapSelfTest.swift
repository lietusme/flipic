import AppKit

extension CollageSelfTest {
    /// 画布吸附、方向键微调、对齐与分布。全部用合成鼠标/键盘事件，走真实画布代码。
    static func verifyCanvasSnap(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) {
        guard let window = ctrl.window, urls.count >= 3 else { check(false, "Snap: fixtures"); return }
        let canvas = ctrl.canvasView
        func record(_ ok: Bool, _ name: String) { check(ok, "Snap: " + name) }
        func close(_ a: CGFloat, _ b: CGFloat, _ eps: CGFloat = 0.00002) -> Bool { abs(a - b) < eps }
        func mouse(_ type: NSEvent.EventType, _ norm: CGPoint, _ mods: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: canvasNormToWindowPt(norm, canvas: canvas), modifierFlags: mods,
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 21, clickCount: 1, pressure: 1)!
        }
        func capture(_ name: String) {
            window.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.12))
            snapshotWindow(window, to: out.appendingPathComponent("snap-" + name + ".png"))
        }
        /// 按下、拖到终点、（可选截图）、松开。返回松开前一刻的参考线。
        @discardableResult
        func drag(from a: CGPoint, to b: CGPoint, mods: NSEvent.ModifierFlags = [], shot: String? = nil)
            -> (linesX: [CGFloat], linesY: [CGFloat], spacing: [CollageSpacingGuide]) {
            canvas.mouseDown(with: mouse(.leftMouseDown, a, mods))
            for s in 1...4 {
                let t = CGFloat(s) / 4
                canvas.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), mods))
            }
            let guides = canvas.activeGuides
            if let shot { canvas.needsDisplay = true; capture(shot) }
            canvas.mouseUp(with: mouse(.leftMouseUp, b, mods))
            return guides
        }
        func arrow(_ code: UInt16, shift: Bool = false) {
            let fn: Int = code == 123 ? NSLeftArrowFunctionKey : code == 124 ? NSRightArrowFunctionKey : code == 125 ? NSDownArrowFunctionKey : NSUpArrowFunctionKey
            let s = String(Character(UnicodeScalar(UInt32(fn))!))
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [], timestamp: 0,
                                        windowNumber: window.windowNumber, context: nil, characters: s,
                                        charactersIgnoringModifiers: s, isARepeat: false, keyCode: code) {
                canvas.keyDown(with: e)
            }
        }

        ctrl.present(photoURLs: Array(urls.prefix(3)))
        ctrl.switchMode(to: .freeform)
        let px = CollageRenderer.canvasPixelSize(for: ctrl.state)
        var page = ctrl.state
        guard page.freeformItems.count >= 3 else { record(false, "three items"); return }
        let frames = [CGRect(x: 0.08, y: 0.10, width: 0.22, height: 0.25),
                      CGRect(x: 0.38, y: 0.10, width: 0.22, height: 0.25),
                      CGRect(x: 0.70, y: 0.10, width: 0.20, height: 0.25)]
        for i in 0..<3 {
            page.freeformItems[i].frame = frames[i]
            page.freeformItems[i].aspectLock = .free
        }
        ctrl.commitState(page, actionName: "Fixture")
        canvas.fitCanvasToWindow()
        window.layoutIfNeeded()
        let ids = page.freeformItems.map(\.id)
        func item(_ i: Int) -> CGRect { ctrl.state.freeformItems[i].frame }
        func reset(_ s: CollageDocumentState) {
            ctrl.commitState(s, actionName: "Reset")
            canvas.fitCanvasToWindow()
            window.layoutIfNeeded()
        }
        func pressure(_ g: (linesX: [CGFloat], linesY: [CGFloat], spacing: [CollageSpacingGuide])) -> Bool {
            g.linesX.isEmpty && g.linesY.isEmpty && g.spacing.isEmpty
        }

        // 1. 移动：间距与别处已有间距相同（0.08），粉红标注覆盖两处间距。
        ctrl.selectFreeformItems(ids: [ids[2]])
        let g1 = drag(from: CGPoint(x: 0.75, y: 0.14), to: CGPoint(x: 0.738, y: 0.14), shot: "equal-gap")
        record(close(item(2).minX - item(1).maxX, item(1).minX - item(0).maxX), "move snaps to an existing gap (item2 \(item(2)) guides \(g1.spacing.count))")
        record(g1.spacing.filter(\.isEqualMatch).count >= 2, "equal gaps are all marked")
        let after1 = canvas.activeGuides
        record(pressure(after1), "guides vanish on mouse up")
        reset(page)

        // 2. 移动：吸附到页边距。
        var margined = page
        margined.templateMarginH = (0.12 * px.width).rounded()
        reset(margined)
        let m = margined.templateMarginH / px.width
        ctrl.selectFreeformItems(ids: [ids[0]])
        let g2 = drag(from: CGPoint(x: 0.12, y: 0.14), to: CGPoint(x: 0.12 + (m + 0.006 - 0.08), y: 0.14), shot: "margin")
        record(close(item(0).minX, m), "move snaps to the page margin (item0 \(item(0)) m \(m) lines \(g2.linesX))")
        record(g2.linesX.contains { close($0, m) }, "margin guide line is shown")
        reset(page)

        // 3. 缩放：边吸到邻居的边。
        ctrl.selectFreeformItems(ids: [ids[2]])
        drag(from: CGPoint(x: 0.70, y: 0.225), to: CGPoint(x: 0.607, y: 0.225))
        record(close(item(2).minX, 0.60) && close(item(2).maxX, 0.90), "resize edge snaps to neighbour edge")
        reset(page)

        // 4. 缩放：与邻居同宽，并显示「等宽」。
        ctrl.selectFreeformItems(ids: [ids[2]])
        let g4 = drag(from: CGPoint(x: 0.90, y: 0.225), to: CGPoint(x: 0.915, y: 0.225), shot: "equal-size")
        record(close(item(2).width, 0.22) && close(item(2).minX, 0.70), "resize snaps to the same width as neighbours")
        record(g4.spacing.contains { $0.label == L10n.t("collage.guide.sameWidth", "等宽") }, "same width label shown")
        reset(page)
        ctrl.selectFreeformItems(ids: [ids[2]])
        drag(from: CGPoint(x: 0.90, y: 0.225), to: CGPoint(x: 0.915, y: 0.225), mods: .command)
        record(close(item(2).width, 0.215), "command disables resize snapping")
        reset(page)
        ctrl.selectFreeformItems(ids: [ids[2]])
        drag(from: CGPoint(x: 0.80, y: 0.35), to: CGPoint(x: 0.80, y: 0.357))
        record(close(item(2).height, 0.25) && close(item(2).minY, 0.10), "resize snaps to the same height")
        reset(page)

        // 5. 方向键：1 个输出像素，Shift 为 10 个，与预览缩放无关。
        for zoom in [CGFloat(1), 2.5] {
            canvas.fitCanvasToWindow()
            canvas.setCanvasZoom(zoom)
            window.layoutIfNeeded()
            reset(page)
            canvas.setCanvasZoom(zoom)
            ctrl.selectFreeformItems(ids: [ids[0]])
            let undo0 = ctrl.undoCount
            arrow(124)
            record(close(item(0).minX - frames[0].minX, 1 / px.width, 0.0000001), "arrow moves 1 output px at zoom \(zoom)")
            arrow(125, shift: true)
            record(close(item(0).minY - frames[0].minY, 10 / px.height, 0.0000001), "shift arrow moves 10 output px at zoom \(zoom)")
            record(ctrl.undoCount == undo0 + 2, "each nudge is one undo step at zoom \(zoom)")
        }
        // 框内构图的方向键位移也与缩放无关。
        var offsets: [CGFloat] = []
        for zoom in [CGFloat(1), 2.5] {
            var s = page
            s.freeformItems[0].contentScale = 2
            s.freeformItems[0].imageAspect = 1.5
            reset(s)
            canvas.setCanvasZoom(zoom)
            ctrl.selectFreeformItems(ids: [ids[0]])
            canvas.isEditingContent = true
            arrow(124, shift: true)
            offsets.append(ctrl.state.freeformItems[0].contentOffset.x)
            canvas.isEditingContent = false
        }
        record(offsets[0] != 0 && close(offsets[0], offsets[1], 0.0000001), "content pan nudge identical at two zooms")
        canvas.fitCanvasToWindow()
        reset(page)

        // 6. 对齐与分布
        var lay = page
        let af = [CGRect(x: 0.10, y: 0.10, width: 0.20, height: 0.20),
                  CGRect(x: 0.45, y: 0.40, width: 0.30, height: 0.15),
                  CGRect(x: 0.80, y: 0.55, width: 0.10, height: 0.15)]
        for i in 0..<3 { lay.freeformItems[i].frame = af[i] }
        reset(lay)
        ctrl.selectFreeformItems(ids: Set(ids))
        func run(_ op: CollageArrangeOp, _ name: String, expect: (CollageDocumentState) -> Bool) {
            reset(lay)
            ctrl.selectFreeformItems(ids: Set(ids))
            let before = ctrl.state, u = ctrl.undoCount
            let handled = NSApp.sendAction(canvas.arrangeSelector(for: op), to: canvas, from: nil)
            record(handled && expect(ctrl.state), name)
            record(ctrl.undoCount == u + 1, name + " is one undo step")
            ctrl.performUndo()
            record(ctrl.state == before, name + " undo restores")
        }
        func f(_ s: CollageDocumentState, _ i: Int) -> CGRect { s.freeformItems[i].frame }
        run(.alignLeft, "align left") { s in (0..<3).allSatisfy { close(f(s, $0).minX, 0.10) } }
        run(.alignRight, "align right") { s in (0..<3).allSatisfy { close(f(s, $0).maxX, 0.90) } }
        run(.alignCenterH, "align center") { s in (0..<3).allSatisfy { close(f(s, $0).midX, 0.50) } }
        run(.alignTop, "align top") { s in (0..<3).allSatisfy { close(f(s, $0).minY, 0.10) } }
        run(.alignBottom, "align bottom") { s in (0..<3).allSatisfy { close(f(s, $0).maxY, 0.70) } }
        run(.alignMiddle, "align middle") { s in (0..<3).allSatisfy { close(f(s, $0).midY, 0.40) } }
        run(.distributeH, "distribute horizontally") { s in
            close(f(s, 0).minX, 0.10) && close(f(s, 1).minX, 0.40) && close(f(s, 2).minX, 0.80)
                && close(f(s, 1).minX - f(s, 0).maxX, f(s, 2).minX - f(s, 1).maxX) }
        run(.distributeV, "distribute vertically") { s in
            close(f(s, 0).minY, 0.10) && close(f(s, 1).minY, 0.35) && close(f(s, 2).minY, 0.55)
                && close(f(s, 1).minY - f(s, 0).maxY, f(s, 2).minY - f(s, 1).maxY) }
        run(.sameWidth, "same width") { s in (0..<3).allSatisfy { close(f(s, $0).width, 0.30) } && f(s, 2).height == af[2].height }
        run(.sameHeight, "same height") { s in (0..<3).allSatisfy { close(f(s, $0).height, 0.20) } }
        // 比例锁定的照片同比缩放。
        var locked = lay
        locked.freeformItems[0].aspectLock = .original
        reset(locked)
        ctrl.selectFreeformItems(ids: Set(ids))
        canvas.arrangeSameWidth(nil)
        record(close(f(ctrl.state, 0).width, 0.30) && close(f(ctrl.state, 0).height, 0.30) && close(f(ctrl.state, 2).height, 0.15),
               "same width keeps locked aspect and leaves free frames' height")
        // 两张时不能分布；单张什么都不做。
        reset(lay)
        ctrl.selectFreeformItems(ids: [ids[0], ids[1]])
        let twoBefore = ctrl.state
        record(!canvas.arrange(.distributeH) && ctrl.state == twoBefore, "distribute needs three")
        ctrl.selectFreeformItems(ids: [ids[0]])
        record(!canvas.arrange(.alignLeft) && ctrl.state == twoBefore, "single selection does nothing")
        // 组合整体算一个单元。
        reset(lay)
        ctrl.selectFreeformItems(ids: [ids[0], ids[1]])
        ctrl.groupSelectedItems()
        let grouped = ctrl.state
        ctrl.selectFreeformItems(ids: Set(ids))
        canvas.arrangeAlignRight(nil)
        let relBefore = f(grouped, 1).minX - f(grouped, 0).minX
        record(close(f(ctrl.state, 2).maxX, 0.90) && close(f(ctrl.state, 1).maxX, 0.90)
               && close(f(ctrl.state, 1).minX - f(ctrl.state, 0).minX, relBefore), "a group moves as one unit")
        // 右键菜单与快捷键入口。
        reset(lay)
        ctrl.selectFreeformItems(ids: Set(ids))
        let at = canvasNormToWindowPt(CGPoint(x: 0.45 + 0.1, y: 0.47), canvas: canvas)
        if let ev = NSEvent.mouseEvent(with: .rightMouseDown, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 22, clickCount: 1, pressure: 1),
           let menu = canvas.menu(for: ev),
           let sub = menu.item(withTitle: L10n.t("collage.arrange.menu", "对齐与分布"))?.submenu {
            record(sub.items.filter { !$0.isSeparatorItem }.count == CollageArrangeOp.allCases.count, "context menu lists all operations")
        } else { record(false, "context menu has the align submenu") }
        reset(lay)
        ctrl.selectFreeformItems(ids: Set(ids))
        let leftArrow = String(Character(UnicodeScalar(UInt32(NSLeftArrowFunctionKey))!))
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .option], timestamp: 0,
                                    windowNumber: window.windowNumber, context: nil, characters: leftArrow,
                                    charactersIgnoringModifiers: leftArrow, isARepeat: false, keyCode: 123) {
            record(ctrl.handleWindowKeyEquivalent(e) && (0..<3).allSatisfy { close(f(ctrl.state, $0).minX, 0.10) }, "option command left aligns")
        }
        reset(page)
    }
}
