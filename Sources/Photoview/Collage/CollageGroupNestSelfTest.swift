import AppKit

extension CollageSelfTest {
    /// 嵌套组合、逐层进出、⇧ 轴锁定、组合每格比例。鼠标和键盘都走真实画布事件。
    static func verifyGroupNesting(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) {
        guard let window = ctrl.window, urls.count >= 6 else { check(false, "GroupNest: fixtures"); return }
        let canvas = ctrl.canvasView
        func record(_ ok: Bool, _ name: String) { check(ok, "GroupNest: " + name) }
        func close(_ a: CGFloat, _ b: CGFloat, _ eps: CGFloat = 0.00002) -> Bool { abs(a - b) < eps }
        func spin(_ t: TimeInterval = 0.12) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }
        func mouse(_ type: NSEvent.EventType, _ norm: CGPoint, _ mods: NSEvent.ModifierFlags = [], clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: canvasNormToWindowPt(norm, canvas: canvas), modifierFlags: mods,
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 31, clickCount: clicks, pressure: 1)!
        }
        func click(_ p: CGPoint, mods: NSEvent.ModifierFlags = [], clicks: Int = 1) {
            for n in 1...clicks {
                canvas.mouseDown(with: mouse(.leftMouseDown, p, mods, clicks: n))
                canvas.mouseUp(with: mouse(.leftMouseUp, p, mods, clicks: n))
            }
        }
        func drag(_ points: [CGPoint], mods: NSEvent.ModifierFlags = []) {
            guard let first = points.first, let last = points.last else { return }
            canvas.mouseDown(with: mouse(.leftMouseDown, first, mods))
            for p in points.dropFirst() { canvas.mouseDragged(with: mouse(.leftMouseDragged, p, mods)) }
            canvas.mouseUp(with: mouse(.leftMouseUp, last, mods))
        }
        func esc() {
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                        windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                        charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
                canvas.keyDown(with: e)
            }
        }
        func shot(_ name: String) {
            canvas.needsDisplay = true
            window.layoutIfNeeded(); spin(0.15)
            snapshotWindow(window, to: out.appendingPathComponent("groupnest-" + name + ".png"))
        }

        // 六张照片：左上两张 / 右上两张 / 下面两张散图，互不重叠。
        ctrl.present(photoURLs: Array(urls.prefix(6)))
        ctrl.switchMode(to: .freeform)
        var page = ctrl.state
        guard page.freeformItems.count >= 6 else { record(false, "six items"); return }
        let frames: [CGRect] = [
            CGRect(x: 0.06, y: 0.06, width: 0.18, height: 0.20), CGRect(x: 0.28, y: 0.06, width: 0.18, height: 0.20),
            CGRect(x: 0.54, y: 0.06, width: 0.18, height: 0.20), CGRect(x: 0.76, y: 0.06, width: 0.18, height: 0.20),
            CGRect(x: 0.20, y: 0.50, width: 0.20, height: 0.22), CGRect(x: 0.60, y: 0.50, width: 0.20, height: 0.22),
        ]
        for i in 0..<6 {
            page.freeformItems[i].frame = frames[i]
            page.freeformItems[i].aspectLock = .free
            page.freeformItems[i].groupID = nil
            page.freeformItems[i].rotationDegrees = 0
        }
        page.freeformGroups = []
        ctrl.commitState(page, actionName: "Fixture")
        canvas.fitCanvasToWindow()
        window.layoutIfNeeded()
        let ids = ctrl.state.freeformItems.map(\.id)
        func st() -> CollageDocumentState { ctrl.state }
        func idx(_ i: Int) -> Int { st().freeformItems.firstIndex { $0.id == ids[i] }! }
        func item(_ i: Int) -> CollageItem { st().freeformItems[idx(i)] }
        func center(_ i: Int) -> CGPoint { CGPoint(x: frames[i].midX, y: frames[i].midY) }
        func group(_ i: Int, _ j: Int) -> UUID? {
            ctrl.selectFreeformItems(ids: [ids[i], ids[j]])
            ctrl.groupSelectedItems()
            return item(i).groupID
        }

        // ---- 1. 嵌套与取消嵌套 ----
        guard let g1 = group(0, 1), let g2 = group(2, 3) else { record(false, "two groups"); return }
        record(g1 != g2 && st().freeformGroups.count == 2 && st().freeformGroups.allSatisfy { $0.parentID == nil }, "two flat groups")
        ctrl.selectFreeformItems(ids: Set(ids[0...3]))
        ctrl.groupSelectedItems()
        let groups3 = st().freeformGroups
        let g3 = groups3.first { $0.parentID == nil }?.id
        record(groups3.count == 3 && g3 != nil && g3 != g1 && g3 != g2, "group of groups creates a third group (\(groups3.count))")
        record(groups3.first { $0.id == g1 }?.parentID == g3 && groups3.first { $0.id == g2 }?.parentID == g3,
               "children keep their identity and point to the new parent")
        record((0...3).allSatisfy { item($0).groupID == (($0 < 2) ? g1 : g2) }, "photos keep their innermost group")
        record(g3.flatMap { st().itemIDs(inGroup: $0) } == Set(ids[0...3]), "outer group owns all four photos")
        record(st().groupMatching(selection: Set(ids[0...3]))?.id == g3, "selection of four resolves to the outer group")
        ctrl.selectFreeformItems(ids: Set(ids[0...3]))
        ctrl.ungroupSelectedItems()
        let flat = st().freeformGroups
        record(flat.count == 2 && flat.allSatisfy { $0.parentID == nil } && Set(flat.map(\.id)) == [g1, g2],
               "ungroup removes exactly one level and restores both groups")
        record((0...3).allSatisfy { item($0).groupID == (($0 < 2) ? g1 : g2) }, "photos still in their own groups after ungroup")
        ctrl.performUndo()
        record(st().freeformGroups.count == 3, "undo brings the outer group back")
        ctrl.performRedo()
        record(st().freeformGroups.count == 2, "redo removes it again")
        ctrl.performUndo()

        // ---- 2. 三层 ----
        ctrl.selectFreeformItems(ids: Set(ids[0...4]))
        ctrl.groupSelectedItems()
        let g4 = st().freeformGroups.first { $0.parentID == nil }?.id
        let chain0 = st().groupChain(of: item(0))
        record(st().freeformGroups.count == 4 && chain0.count == 3 && chain0.last == g1 && chain0.first == g4,
               "three levels: item0 chain = \(chain0.count)")
        record(item(4).groupID == g4 && g4 != g3, "loose photo joins the outer group directly")
        shot("three-level-selected")
        ctrl.ungroupSelectedItems()
        record(st().freeformGroups.count == 3 && item(4).groupID == nil
               && st().freeformGroups.first { $0.id == g3 } != nil
               && st().freeformGroups.first { $0.id == g1 }?.parentID == g3,
               "ungrouping level 3 keeps level 2 and 1 intact")
        ctrl.selectFreeformItems(ids: Set(ids[0...3]))
        ctrl.ungroupSelectedItems()
        record(st().freeformGroups.count == 2 && st().freeformGroups.allSatisfy { $0.parentID == nil },
               "second ungroup restores the two originals")

        // ---- 3. 旧草稿读取 ----
        var oldGroup = CollageGroup(id: UUID(), name: "旧组合")
        oldGroup.parentID = UUID()
        if let data = try? JSONEncoder().encode(oldGroup),
           var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            json.removeValue(forKey: "parentID")
            if let legacy = try? JSONSerialization.data(withJSONObject: json),
               let decoded = try? JSONDecoder().decode(CollageGroup.self, from: legacy) {
                record(decoded.parentID == nil && decoded.name == "旧组合", "old group record without parentID decodes as a top-level group")
            } else { record(false, "old group decode") }
        } else { record(false, "old group encode") }
        let payload = CollageReusableGroupPayload(groupName: "p", items: [item(0)], aspectRatio: 1, layoutMeta: nil)
        if let data = try? JSONEncoder().encode(payload),
           var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            json.removeValue(forKey: "nestedGroups")
            if let legacy = try? JSONSerialization.data(withJSONObject: json),
               let decoded = try? JSONDecoder().decode(CollageReusableGroupPayload.self, from: legacy) {
                record(decoded.nestedGroups == nil && decoded.items.count == 1, "old output-box payload decodes as a single-level group")
            } else { record(false, "old payload decode") }
        } else { record(false, "old payload encode") }
        // 整份文档：把新状态编码，抹掉所有 parentID，当作旧草稿读回。
        ctrl.selectFreeformItems(ids: Set(ids[0...3]))
        ctrl.groupSelectedItems()
        if let data = try? JSONEncoder().encode(st()) {
            let roundTrip = try? JSONDecoder().decode(CollageDocumentState.self, from: data)
            record(roundTrip?.freeformGroups.filter { $0.parentID != nil }.count == 2, "new draft round-trips the hierarchy")
            func strip(_ any: Any) -> Any {
                if let d = any as? [String: Any] {
                    return d.filter { $0.key != "parentID" }.mapValues(strip)
                }
                if let a = any as? [Any] { return a.map(strip) }
                return any
            }
            if let obj = try? JSONSerialization.jsonObject(with: data),
               let legacy = try? JSONSerialization.data(withJSONObject: strip(obj)),
               let old = try? JSONDecoder().decode(CollageDocumentState.self, from: legacy) {
                record(old.freeformGroups.count == 3 && old.freeformGroups.allSatisfy { $0.parentID == nil },
                       "draft without parentID loads every group as one level")
                ctrl.commitState(old, actionName: "Legacy")
                ctrl.selectFreeformItems(ids: Set(ids[0...1]))
                record(ctrl.state.groupMatching(selection: Set(ids[0...1]))?.id == g1, "legacy groups still select as units")
                ctrl.performUndo()
            } else { record(false, "legacy document decode") }
        } else { record(false, "document encode") }

        // ---- 4. 双击逐层进入，Esc 逐层退出 ----
        ctrl.selectFreeformItems(ids: [])
        canvas.fitCanvasToWindow(); window.layoutIfNeeded()
        let outer = st().groupChain(of: item(0)).first
        click(center(0))
        record(canvas.selectedIDs == Set(ids[0...3]) && canvas.editingGroupID == nil, "single click on a nested group selects the whole outer group")
        click(center(0), clicks: 2)
        record(canvas.editingGroupID == outer && canvas.selectedIDs == Set([ids[0], ids[1]]),
               "double-click enters the outer group and selects the child group clicked")
        shot("entered-outer")
        click(center(2))
        record(canvas.editingGroupID == outer && canvas.selectedIDs == Set([ids[2], ids[3]]),
               "single click inside selects the next level (a child group as a unit)")
        click(center(2), clicks: 2)
        record(canvas.editingGroupID == g2 && canvas.selectedIDs == Set([ids[2]]),
               "double-click again goes one level deeper and selects the photo")
        shot("entered-inner")
        esc()
        record(canvas.editingGroupID == outer && canvas.selectedIDs == Set([ids[2], ids[3]]), "Esc goes up one level to the outer group")
        esc()
        record(canvas.editingGroupID == nil && canvas.selectedIDs == Set(ids[0...3]), "Esc again returns to the canvas with the outer group selected")
        record(ctrl.editingGroupID == canvas.editingGroupID, "window controller follows the canvas editing level")
        // 在内层时点到另一个子组合：退到共同的外层。
        click(center(0), clicks: 2); click(center(0), clicks: 2)
        record(canvas.editingGroupID == g1, "descend twice into the first child group")
        click(center(3))
        record(canvas.editingGroupID == outer && canvas.selectedIDs == Set([ids[2], ids[3]]),
               "clicking a sibling group from inside steps out only as far as needed")
        esc(); esc()

        // ---- 5. 整体移动、对齐、复制范围都把顶层组合当一个整体 ----
        ctrl.selectFreeformItems(ids: Set(ids[0...3]))
        let before = (0...3).map { item($0).frame }
        drag([center(0), CGPoint(x: center(0).x + 0.02, y: center(0).y + 0.14), CGPoint(x: center(0).x + 0.05, y: center(0).y + 0.30)])
        let after = (0...3).map { item($0).frame }
        let dxs = zip(before, after).map { $1.minX - $0.minX }
        let dys = zip(before, after).map { $1.minY - $0.minY }
        record(dxs.allSatisfy { close($0, dxs[0], 0.0005) } && dys.allSatisfy { close($0, dys[0], 0.0005) } && dys[0] > 0.2,
               "dragging the outer group moves all four photos together (dy \(dys[0]))")
        ctrl.performUndo()
        ctrl.selectFreeformItems(ids: Set(ids[0...4]))
        let units = CollageTemplates.selectionUnits(in: st(), selectedIDs: Set(ids[0...4]), editingGroupID: nil)
        record(units.count == 2, "align/distribute treat the outer group as one unit (\(units.count))")
        let arranged = st().arrangeUnits(for: Set(ids[0...4]))
        record(arranged.count == 2 && arranged.contains { $0.wholeGroup && $0.ids.count == 4 }, "arrange units: nested group is one whole unit")
        if let aligned = st().arranged(.alignBottom, ids: Set(ids[0...4])) {
            let bottoms = (0...3).map { i in aligned.freeformItems.first { $0.id == ids[i] }!.frame.maxY }
            record(bottoms.allSatisfy { close($0, frames[4].maxY, 0.0005) }, "align bottom moves the whole outer group as a block")
        } else { record(false, "align bottom produced a result") }
        if let sel = CollageSelection(st().freeformItems.filter { Set(ids[0...3]).contains($0.id) }, in: st()) {
            let reusable = sel.reusableGroup()
            record((reusable.nestedGroups?.count ?? 0) == 3, "output-box payload carries the whole hierarchy")
            var probe = st()
            let n = probe.freeformItems.count
            _ = sel.paste(into: &probe, index: 0)
            let pasted = Array(probe.freeformItems.suffix(probe.freeformItems.count - n))
            let pastedTop = Set(pasted.compactMap { probe.groupChain(of: $0).first })
            record(pasted.count == 4 && pastedTop.count == 1 && probe.groupChain(of: pasted[0]).count == 2 && probe.freeformGroups.count == 6,
                   "copy/paste keeps nested groups as an independent copy")
        } else { record(false, "selection for copy") }

        // ---- 6. ⇧ 拖动锁轴 ----
        ctrl.selectFreeformItems(ids: [])
        click(center(4))
        record(canvas.selectedIDs == [ids[4]], "single select the loose photo")
        let f4 = item(4).frame
        // 横向位移更大：y 不动。
        drag([center(4), CGPoint(x: center(4).x + 0.05, y: center(4).y + 0.01), CGPoint(x: center(4).x + 0.12, y: center(4).y + 0.04)], mods: .shift)
        record(close(item(4).frame.minY, f4.minY) && item(4).frame.minX > f4.minX + 0.09, "shift drag locks to horizontal when x dominates (dx \(item(4).frame.minX - f4.minX))")
        ctrl.performUndo()
        record(close(item(4).frame.minX, f4.minX), "undo restores the position")
        // 纵向位移更大：x 不动。
        drag([center(4), CGPoint(x: center(4).x + 0.01, y: center(4).y + 0.06), CGPoint(x: center(4).x + 0.03, y: center(4).y + 0.14)], mods: .shift)
        record(close(item(4).frame.minX, f4.minX) && item(4).frame.minY > f4.minY + 0.10, "shift drag locks to vertical when y dominates (dy \(item(4).frame.minY - f4.minY))")
        ctrl.performUndo()
        // 同一次拖动里实时切换轴：先横后纵，最终看最后一刻谁大。
        drag([center(4), CGPoint(x: center(4).x + 0.10, y: center(4).y + 0.01), CGPoint(x: center(4).x + 0.02, y: center(4).y + 0.16)], mods: .shift)
        record(close(item(4).frame.minX, f4.minX) && item(4).frame.minY > f4.minY + 0.10, "axis is re-evaluated live during the same drag")
        ctrl.performUndo()
        // 不按 ⇧：自由移动。
        // 中心是「调框内构图」的抓手，从边角附近抓取才是移动相框。
        let grab = CGPoint(x: center(4).x - 0.08, y: center(4).y - 0.08)
        drag([grab, CGPoint(x: grab.x + 0.05, y: grab.y + 0.03), CGPoint(x: grab.x + 0.10, y: grab.y + 0.06)])
        record(item(4).frame.minX > f4.minX + 0.08 && item(4).frame.minY > f4.minY + 0.04, "without shift both axes move (\(item(4).frame.minX - f4.minX), \(item(4).frame.minY - f4.minY))")
        ctrl.performUndo()
        // 自由轴仍然吸附：把右侧散图横向拖到贴近页边，锁定的 y 不变。
        let f5 = item(5).frame
        ctrl.selectFreeformItems(ids: [ids[5]])
        let toEdge = (1 - f5.maxX) - 0.004
        drag([center(5), CGPoint(x: center(5).x + toEdge / 2, y: center(5).y + 0.012), CGPoint(x: center(5).x + toEdge, y: center(5).y + 0.02)], mods: .shift)
        record(close(item(5).frame.minY, f5.minY) && close(item(5).frame.maxX, 1, 0.0005), "snapping still works on the free axis (maxX \(item(5).frame.maxX))")
        ctrl.performUndo()
        // 移动整个嵌套组合同样锁轴。
        ctrl.selectFreeformItems(ids: Set(ids[0...3]))
        let gb = (0...3).map { item($0).frame }
        drag([center(0), CGPoint(x: center(0).x + 0.01, y: center(0).y + 0.08), CGPoint(x: center(0).x + 0.02, y: center(0).y + 0.20)], mods: .shift)
        record((0...3).allSatisfy { close(item($0).frame.minX, gb[$0].minX) && item($0).frame.minY > gb[$0].minY + 0.1 },
               "shift locks the whole nested group to one axis")
        ctrl.performUndo()

        // ---- 7. ⇧ 点选仍然是多选 ----
        ctrl.selectFreeformItems(ids: [])
        click(center(4))
        click(center(5), mods: .shift)
        record(canvas.selectedIDs == Set([ids[4], ids[5]]), "shift-click adds a second photo to the selection")
        click(center(0), mods: .shift)
        record(canvas.selectedIDs == Set([ids[4], ids[5]] + ids[0...3]), "shift-click on a group adds the whole outer group")
        click(center(5), mods: .shift)
        record(canvas.selectedIDs == Set([ids[4]] + ids[0...3]), "shift-click on a selected photo removes it")
        // 在已选中的图上按住 ⇧ 拖动：移动并保持选中，不会被当成取消选择。
        let keep = item(4).frame
        drag([center(4), CGPoint(x: center(4).x + 0.06, y: center(4).y + 0.01), CGPoint(x: center(4).x + 0.10, y: center(4).y + 0.02)], mods: .shift)
        record(canvas.selectedIDs == Set([ids[4]] + ids[0...3]) && item(4).frame.minX > keep.minX + 0.08 && close(item(4).frame.minY, keep.minY),
               "shift-drag on a selected photo moves the selection with axis lock instead of deselecting")
        ctrl.performUndo()
        ctrl.selectFreeformItems(ids: [])

        // ---- 8. 组合「每格比例」选项与单张相框比例一致 ----
        let g1Members: Set<UUID> = [ids[0], ids[1]]
        ctrl.selectFreeformItems(ids: g1Members)
        window.layoutIfNeeded(); spin(0.15)
        func buttons(_ v: NSView) -> [NSButton] {
            ((v as? NSButton).map { [$0] } ?? []) + v.subviews.flatMap(buttons)
        }
        guard let root = window.contentView else { record(false, "content view"); return }
        let labels = CollageFrameAspect.allCases.map(\.label)
        let all = buttons(root)
        func cellButtons(_ title: String) -> [NSButton] {
            all.filter { $0.title == title && !$0.isHidden && $0.window != nil && root.convert($0.bounds, from: $0).minX > root.bounds.width * 0.6 }
        }
        record(labels.allSatisfy { !cellButtons($0).isEmpty }, "group inspector offers every frame ratio: \(labels.joined(separator: " "))")
        let order = labels.compactMap { l in cellButtons(l).first.map { root.convert($0.bounds, from: $0) } }
        if order.count == labels.count {
            // 与单张相框比例同一网格顺序：三列，逐行向下。
            let rows = stride(from: 0, to: 9, by: 3).map { r in order[r..<(r + 3)].map(\.minX) }
            let sameColumns = rows.allSatisfy { zip($0, rows[0]).allSatisfy { abs($0 - $1) < 1 } }
            let descending = (0..<8).allSatisfy { i in order[i + 1].minY <= order[i].minY + 1 || order[i + 1].minX > order[i].minX }
            record(sameColumns && descending, "ratio buttons use the same 3 x 3 layout and order")
        }
        func press(_ aspect: CollageFrameAspect) {
            window.layoutIfNeeded(); spin(0.1)
            let fresh = buttons(root)
            for b in fresh.filter({ $0.title == aspect.label && !$0.isHidden && $0.window != nil
                && root.convert($0.bounds, from: $0).minX > root.bounds.width * 0.6 }) {
                b.performClick(nil)
                spin(0.1)
                if g1Members.allSatisfy({ id in st().freeformItems.first { $0.id == id }?.aspectLock == aspect }) { return }
            }
        }
        func lock(_ i: Int) -> CollageFrameAspect { item(i).aspectLock }
        press(.r16x9)
        record(lock(0) == .r16x9 && lock(1) == .r16x9, "16:9 applies to every cell of the group")
        let px = CollageRenderer.canvasPixelSize(for: st())
        func pixelRatio(_ i: Int) -> CGFloat { item(i).frame.width * px.width / (item(i).frame.height * px.height) }
        record(close(pixelRatio(0), 16.0 / 9.0, 0.02) && close(pixelRatio(1), 16.0 / 9.0, 0.02), "16:9 cells really are 16:9 (\(pixelRatio(0)))")
        press(.r4x5)
        record(lock(0) == .r4x5 && close(pixelRatio(1), 0.8, 0.02), "4:5 applies (it was missing before)")
        press(.r3x2)
        record(lock(0) == .r3x2 && close(pixelRatio(0), 1.5, 0.02), "3:2 applies")
        press(.original)
        record(lock(0) == .original && lock(1) == .original
               && close(pixelRatio(0), item(0).imageAspect, 0.02) && close(pixelRatio(1), item(1).imageAspect, 0.02),
               "原图 restores each cell's own original ratio")
        press(.r1x1)
        press(.free)
        record(lock(0) == .free && lock(1) == .free, "自由 releases the per-cell ratio")
        shot("group-ratio-options")
        // 嵌套组合整体选中时同样可用，并作用到每个子组合的每一格。
        ctrl.selectFreeformItems(ids: Set(ids[0...3]))
        window.layoutIfNeeded(); spin(0.15)
        let nestedAll = buttons(root)
        if let b = nestedAll.first(where: { $0.title == "3:4" && root.convert($0.bounds, from: $0).minX > root.bounds.width * 0.6 }) {
            b.performClick(nil); spin(0.1)
        }
        record((0...3).allSatisfy { lock($0) == .r3x4 }, "ratio applies across both child groups of a nested group")

        ctrl.selectFreeformItems(ids: [])
    }
}
