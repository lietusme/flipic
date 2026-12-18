import AppKit

extension CollageSelfTest {
    /// 右栏数值框、位置与大小、实时间距和按选区切换的分区。
    static func verifyInspector(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) {
        guard let window = ctrl.window, let root = window.contentView, urls.count >= 4 else {
            check(false, "Inspector: fixtures"); return
        }
        let lang = (Locale.preferredLanguages.first ?? "xx").replacingOccurrences(of: "-", with: "_")
        func views(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(views) }
        func find(_ id: String) -> NSView? { views(root).first { $0.identifier?.rawValue == id } }
        func field(_ title: String) -> CollageNumericField? { find("collage.numeric." + title) as? CollageNumericField }
        func spin(_ t: TimeInterval = 0.15) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }
        func shot(_ name: String) {
            window.layoutIfNeeded(); spin(0.2)
            snapshotWindow(window, to: out.appendingPathComponent("inspector-\(name)-\(lang).png"))
        }
        func event(_ type: NSEvent.EventType, _ p: CGPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: p, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 21, clickCount: clicks, pressure: 1)!
        }
        func center(_ f: NSView) -> CGPoint { f.convert(CGPoint(x: f.bounds.midX, y: f.bounds.midY), to: nil) }
        func click(_ f: CollageNumericField) {
            let p = center(f)
            f.mouseDown(with: event(.leftMouseDown, p)); f.mouseUp(with: event(.leftMouseUp, p))
        }
        func editor(_ f: CollageNumericField) -> NSTextView? { f.currentEditor() as? NSTextView }
        func type(_ stale: CollageNumericField, _ text: String) {
            let f = (find(stale.identifier?.rawValue ?? "") as? CollageNumericField) ?? stale
            click(f)
            guard let e = editor(f) else {
            check(false, "Inspector: no editor for \(text) win=\(f.window != nil) enabled=\(f.isEnabled) same=\(find(f.identifier?.rawValue ?? "") === f) fr=\(String(describing: window.firstResponder))"); return
        }
            e.selectAll(nil)
            e.insertText(text, replacementRange: e.selectedRange())
            e.insertNewline(nil)
            window.makeFirstResponder(nil)
            spin(0.12)
        }
        func px(_ item: CollageItem) -> CGRect {
            let c = CollageRenderer.canvasPixelSize(for: ctrl.state)
            return CGRect(x: item.frame.minX * c.width, y: item.frame.minY * c.height,
                          width: item.frame.width * c.width, height: item.frame.height * c.height)
        }
        func near(_ a: CGFloat, _ b: CGFloat, _ tol: CGFloat = 0.01) -> Bool { abs(a - b) <= tol }
        let X = L10n.t("collage.insp.x", "X"), Y = L10n.t("collage.insp.y", "Y")
        let W = L10n.t("collage.insp.w", "宽"), H = L10n.t("collage.insp.h", "高")

        // 解析
        check(CollageNumericField.parse("24px") == 24 && CollageNumericField.parse("24 px") == 24
              && CollageNumericField.parse(" 23.6 ") == 23.6 && CollageNumericField.parse("-3°") == -3
              && CollageNumericField.parse("50%") == 50 && CollageNumericField.parse("１２") == 12
              && CollageNumericField.parse("abc") == nil && CollageNumericField.parse("") == nil,
              "Inspector: parses 24px / 24 px / decimals / unit-less / full-width, rejects text")

        ctrl.present(photoURLs: Array(urls.prefix(4)))
        ctrl.switchMode(to: .freeform)
        window.setContentSize(NSSize(width: max(1060, window.minSize.width), height: window.contentView?.frame.height ?? 700))
        ctrl.selectFreeformItems(ids: [])
        spin()

        // 没有选中：画布分区，没有位置字段
        check(find("collage.section.canvas.page") != nil && find("collage.section.canvas.relayout") != nil
              && find("collage.section.canvas.bg") != nil && field(X) == nil && find("collage.section.photo.position") == nil,
              "Inspector: nothing selected shows canvas sections only")
        shot("none")

        // 单张照片
        let first = ctrl.state.freeformItems[0]
        ctrl.selectFreeformItems(ids: [first.id])
        spin()
        check(find("collage.section.photo.position") != nil && find("collage.section.photo.crop") != nil
              && find("collage.section.photo.look") != nil && find("collage.section.canvas.page") == nil
              && find("collage.section.multi.align") == nil && [X, Y, W, H].allSatisfy { field($0) != nil },
              "Inspector: one photo shows position/size, crop, appearance and no canvas or align sections")
        shot("photo")

        // 单击即可输入
        guard let fx = field(X), let fy = field(Y), let fw = field(W), let fh = field(H) else { check(false, "Inspector: fields missing"); return }
        click(fx)
        check(editor(fx) != nil, "Inspector: a single click starts editing")
        window.makeFirstResponder(nil)

        // 在输出像素里精确改位置与大小
        let size0 = CollageRenderer.canvasPixelSize(for: ctrl.state)
        let undo0 = ctrl.undoCount
        type(fx, "100px")
        type(field(Y)!, "250.4")
        var r = px(ctrl.state.freeformItems[0])
        check(near(r.minX, 100) && near(r.minY, 250), "Inspector: X=100px, Y=250.4 (rounded) move the photo to exactly 100, 250 px (got \(r.minX), \(r.minY))")
        check(ctrl.undoCount == undo0 + 2, "Inspector: each committed edit is one undo step")
        // 单张照片默认锁定原图比例：改宽，高按比例联动
        let lockBtn = { find("collage.insp.lockRatio") as? NSButton }
        check(lockBtn()?.accessibilityValue() as? Bool == true, "Inspector: lock starts on because the frame follows the photo ratio")
        let ratio0 = r.width / r.height
        type(field(W)!, "600")
        r = px(ctrl.state.freeformItems[0])
        check(near(r.width, 600) && near(r.height, 600 / ratio0, 0.05) && near(r.minX, 100) && near(r.minY, 250),
              "Inspector: W=600 with ratio lock on scales height in step (\(r))")
        lockBtn()?.performClick(nil)
        spin()
        check(ctrl.state.freeformItems[0].aspectLock == .free && lockBtn()?.accessibilityValue() as? Bool == false,
              "Inspector: unlocking frees the item's aspect lock")
        let h1 = r.height
        type(field(W)!, "300")
        r = px(ctrl.state.freeformItems[0])
        check(near(r.width, 300) && near(r.height, h1, 0.05), "Inspector: unlocked, W changes width only (\(r))")
        lockBtn()?.performClick(nil)
        spin()
        let ratio = r.width / r.height
        type(field(W)!, "400")
        r = px(ctrl.state.freeformItems[0])
        check(near(r.width, 400) && near(r.height, 400 / ratio, 0.05), "Inspector: lock back on keeps the current ratio (\(r))")
        lockBtn()?.performClick(nil)
        spin()

        // 越界夹取并显示范围，Esc 放弃
        let beforeClamp = px(ctrl.state.freeformItems[0])
        click(field(X)!)
        if let e = editor(field(X)!) {
            e.selectAll(nil); e.insertText("99999", replacementRange: e.selectedRange()); e.insertNewline(nil)
            window.makeFirstResponder(nil)
            spin(0.1)
        }
        let clamped = px(ctrl.state.freeformItems[0])
        spin(0.1)
        check(near(clamped.maxX, size0.width, 0.05) && field(X)!.stringValue.contains("–"),
              "Inspector: out of range clamps to the paper edge and flashes the allowed range (maxX \(clamped.maxX))")
        spin(1.5)
        type(field(X)!, String(Int(beforeClamp.minX)))
        let undo1 = ctrl.undoCount
        let xBefore = px(ctrl.state.freeformItems[0]).minX
        click(field(X)!)
        if let e = editor(field(X)!) {
            e.selectAll(nil); e.insertText("55", replacementRange: e.selectedRange())
            e.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        }
        spin(0.1)
        check(near(px(ctrl.state.freeformItems[0]).minX, xBefore) && ctrl.undoCount == undo1,
              "Inspector: Esc cancels typed value, no change and no undo step")

        // 方向键与 Shift：实时生效，整段只产生一个撤销步骤
        let undo2 = ctrl.undoCount
        let x0 = px(ctrl.state.freeformItems[0]).minX
        guard field(X) != nil else { check(false, "Inspector: X missing after Esc; selected=\(ctrl.selectedFreeformItems().count) sections=\(views(root).filter { ($0.identifier?.rawValue ?? "").hasPrefix("collage.section") }.count)"); return }
        click(field(X)!)
        if let e = editor(field(X)!) {
            e.doCommand(by: #selector(NSResponder.moveUp(_:)))
            e.doCommand(by: #selector(NSResponder.moveUp(_:)))
            let live1 = px(ctrl.state.freeformItems[0]).minX
            e.doCommand(by: #selector(NSResponder.moveUpAndModifySelection(_:)))
            let live2 = px(ctrl.state.freeformItems[0]).minX
            e.doCommand(by: #selector(NSResponder.moveDown(_:)))
            let live3 = px(ctrl.state.freeformItems[0]).minX
            check(near(live1, x0 + 2) && near(live2, x0 + 12) && near(live3, x0 + 11) && ctrl.undoCount == undo2,
                  "Inspector: arrows +1, Shift+arrow +10 apply live before commit (\(live1 - x0), \(live2 - x0), \(live3 - x0))")
        } else { check(false, "Inspector: arrow test editor missing") }
        window.makeFirstResponder(nil)
        spin(0.12)
        check(ctrl.undoCount == undo2 + 1 && near(px(ctrl.state.freeformItems[0]).minX, x0 + 11),
              "Inspector: an arrow sequence is one undo step")
        ctrl.performUndo()
        check(near(px(ctrl.state.freeformItems[0]).minX, x0), "Inspector: undo restores the position before the arrow sequence")
        spin(0.12)

        // 拖动数值或标题调节
        let undo3 = ctrl.undoCount
        let xs = px(ctrl.state.freeformItems[0]).minX
        let fxNow = field(X)!
        let p0 = center(fxNow)
        fxNow.mouseDown(with: event(.leftMouseDown, p0))
        fxNow.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: p0.x + 40, y: p0.y)))
        let mid = px(ctrl.state.freeformItems[0]).minX
        fxNow.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: p0.x + 50, y: p0.y), flags: .shift))
        fxNow.mouseUp(with: event(.leftMouseUp, CGPoint(x: p0.x + 50, y: p0.y)))
        spin(0.12)
        check(near(mid, xs + 40) && near(px(ctrl.state.freeformItems[0]).minX, xs + 500) && ctrl.undoCount == undo3 + 1,
              "Inspector: dragging the number scrubs (+40 px, Shift 10x), whole drag is one undo step")
        ctrl.performUndo()
        spin(0.12)

        // 标题上拖动同样调节
        if let label = views(root).compactMap({ $0 as? CollageScrubLabel }).first(where: { $0.field === field(Y) }) {
            let lp = label.convert(CGPoint(x: label.bounds.midX, y: label.bounds.midY), to: nil)
            let y0 = px(ctrl.state.freeformItems[0]).minY
            label.mouseDown(with: event(.leftMouseDown, lp))
            label.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: lp.x + 25, y: lp.y)))
            label.mouseUp(with: event(.leftMouseUp, CGPoint(x: lp.x + 25, y: lp.y)))
            spin(0.12)
            check(near(px(ctrl.state.freeformItems[0]).minY, y0 + 25), "Inspector: dragging the title label scrubs too")
            ctrl.performUndo()
            spin(0.12)
        } else { check(false, "Inspector: title label missing") }

        // Tab 跳到下一个数值框并继续输入
        click(field(X)!)
        if let e = editor(field(X)!) {
            e.selectAll(nil); e.insertText("120", replacementRange: e.selectedRange())
            e.doCommand(by: #selector(NSResponder.insertTab(_:)))
        }
        spin(0.5)
        let editing = window.firstResponder as? NSText
        // 后台窗口（完整自测里常见）拿不到键盘焦点，此时只校验提交结果；焦点转移在 --inspector-only 的前台窗口里校验。
        check(near(px(ctrl.state.freeformItems[0]).minX, 120) && (!window.isKeyWindow || (editing?.delegate as? CollageNumericField)?.identifier == field(Y)?.identifier),
              "Inspector: Tab commits and moves to the next numeric field (x=\(px(ctrl.state.freeformItems[0]).minX) focus=\((editing?.delegate as? CollageNumericField)?.identifier?.rawValue ?? "nil") fr=\(String(describing: window.firstResponder).prefix(80)) key=\(window.isKeyWindow) fields=\(CollageNumericField.fields(in: root).count)")
        window.makeFirstResponder(nil)

        // 画布上拖动时位置字段实时更新
        var moved = ctrl.state
        moved.freeformItems[0].frame.origin.x += 0.1
        let expectX = px(moved.freeformItems[0]).minX
        ctrl.canvasDidPreviewState(moved)
        check(near(field(X)!.number, expectX, 0.5), "Inspector: X field follows a live canvas drag")
        ctrl.canvasDidPreviewState(ctrl.state)

        // 折叠状态会记住
        let key = "collage.inspector.open.photo.stroke"
        let was = UserDefaults.standard.object(forKey: key) as? Bool ?? false
        (find("collage.section.photo.stroke") as? NSButton)?.performClick(nil)
        let flipped = UserDefaults.standard.object(forKey: key) as? Bool
        ctrl.selectFreeformItems(ids: [ctrl.state.freeformItems[1].id]); spin(0.12)
        ctrl.selectFreeformItems(ids: [first.id]); spin(0.12)
        check(flipped == !was, "Inspector: collapsing a section is remembered")
        (find("collage.section.photo.stroke") as? NSButton)?.performClick(nil)

        // 多选与组合
        let ids = Set(ctrl.state.freeformItems.prefix(4).map(\.id))
        ctrl.selectFreeformItems(ids: ids)
        spin()
        check(find("collage.section.multi.align") != nil && find("collage.section.multi.local") != nil
              && find("collage.section.multi.position") != nil && find("collage.section.photo.position") == nil
              && find("collage.section.canvas.page") == nil,
              "Inspector: multi-selection shows align/distribute, local template and group position")
        let tips = Set(views(root).compactMap { ($0 as? NSButton)?.toolTip })
        check([L10n.t("collage.align.left", "左对齐"), L10n.t("collage.size.sameBoth", "同尺寸")].allSatisfy { tips.contains($0) },
              "Inspector: align and same-size icon buttons carry tooltips")
        // 没有网格时间距灰显
        check(field(L10n.t("collage.param.spacingH", "横向间距"))?.isEnabled == false,
              "Inspector: spacing is disabled with a reason until a grid exists")
        shot("multi")
        _ = ctrl.applyLocalTemplateToSelection(kind: .grid(cols: 2, rows: 2))
        spin()
        guard let spH = field(L10n.t("collage.param.spacingH", "横向间距")) else { check(false, "Inspector: spacing field missing"); return }
        check(spH.isEnabled, "Inspector: spacing enabled once a grid group is selected")
        let undo4 = ctrl.undoCount
        type(spH, "50")
        let g = ctrl.state.freeformGroups.last
        let grouped = ctrl.state.freeformItems.filter { $0.groupID == g?.id }.sorted { px($0).minX < px($1).minX }
        let gap = grouped.count == 4 ? (grouped.map { px($0) }.filter { $0.minY == px(grouped[0]).minY }.sorted { $0.minX < $1.minX }).dropFirst().first.map { $0.minX - px(grouped[0]).maxX } : nil
        check(g?.layoutMeta?.spacingH == 50 && gap.map({ near($0, 50, 0.5) }) == true && ctrl.undoCount == undo4 + 1,
              "Inspector: spacing applies to the grid immediately (gap \(gap ?? -1) px) as one undo step")

        // 组合的位置与大小
        if let fwG = field(W), let fxG = field(X) {
            let before = CollageInspectorGeometry.selectionBounds(in: ctrl.state, ids: ids)!
            type(fxG, String(Int(before.minX) + 20))
            let after = CollageInspectorGeometry.selectionBounds(in: ctrl.state, ids: ids)!
            check(near(after.minX, CGFloat(Int(before.minX) + 20), 0.5) && near(after.width, before.width, 0.5), "Inspector: group X moves the whole group by exact px (\(before) -> \(after))")
            let target = Int(before.width * 0.8)
            type(fwG, String(target))
            let resized = CollageInspectorGeometry.selectionBounds(in: ctrl.state, ids: ids)!
            check(near(resized.width, CGFloat(target), 1.5), "Inspector: group W resizes the group in output px (\(resized.width) vs \(target))")
        } else { check(false, "Inspector: group position fields missing") }
        shot("group")
        ctrl.selectFreeformItems(ids: [])
        spin(0.12)
        _ = (X, Y, H, fy, fh, fw)
    }
}
