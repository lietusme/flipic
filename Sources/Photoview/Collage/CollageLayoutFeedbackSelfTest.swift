import AppKit

extension CollageSelfTest {
    static func verifyLayoutFeedback(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) {
        guard urls.count >= 9 else {
            check(false, "Layout feedback requires nine distinct fixture images")
            return
        }
        func prepare(_ count: Int) {
            let photos = Array(urls.prefix(count))
            ctrl.present(photoURLs: photos, initialCanvasURLs: photos)
            ctrl.switchMode(to: .freeform)
            ctrl.selectFreeformItems(ids: Set(ctrl.state.freeformItems.map(\.id)))
        }
        func control(_ key: String, in view: NSView) -> NSView? {
            if view.identifier?.rawValue == "collage.local." + key { return view }
            for child in view.subviews {
                if let found = control(key, in: child) { return found }
            }
            return nil
        }
        func capture(_ name: String) {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.13))
            if let window = ctrl.window { snapshotWindow(window, to: out.appendingPathComponent("layout-" + name + ".png")) }
        }
        func close(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x - y) < 0.0001 }
        func union(_ items: [CollageItem]) -> CGRect {
            items.reduce(CGRect.null) { $0.union($1.frame) }
        }
        func ratio(_ item: CollageItem) -> CGFloat {
            let px = CollageRenderer.canvasPixelSize(for: ctrl.state)
            return item.frame.width * px.width / (item.frame.height * px.height)
        }
        func hasGrid(_ ratioWanted: CGFloat) -> Bool {
            let px = CollageRenderer.canvasPixelSize(for: ctrl.state)
            let items = ctrl.selectedFreeformItems()
            guard items.count == 9 else { return false }
            let gapX = (items[1].frame.minX - items[0].frame.maxX) * px.width
            let gapY = (items[3].frame.minY - items[0].frame.maxY) * px.height
            return close(gapX, 36) && close(gapY, 24)
                && items.allSatisfy { close(ratio($0), ratioWanted) }
        }
        prepare(9)
        let grid = CollageLocalTemplateKind.grid(cols: 3, rows: 3)
        let group = ctrl.applyLocalTemplateToSelection(kind: grid, spacingH: 36, spacingV: 24,
                                  explicitBounds: CGRect(x: 0.06, y: 0.15, width: 0.66, height: 0.62))
        let original = ctrl.state
        guard let content = ctrl.window?.contentView, let gid = group,
              let columns = control("cols", in: content) as? NSStepper,
              let rows = control("rows", in: content) as? NSStepper,
              let apply = control("apply", in: content) as? NSButton else {
            check(false, "Layout feedback: missing local controls")
            return
        }
        check(columns.integerValue == 3 && rows.integerValue == 3 && apply.isEnabled,
              "Layout: custom values follow the current 3x3 group")
        for (c, r) in [(1, 1), (1, 6), (2, 2)] {
            columns.integerValue = c
            rows.integerValue = r
            _ = rows.sendAction(rows.action, to: rows.target)
            if c == 1 && r == 1 { capture("capacity") }
            let kind = CollageLocalTemplateKind.grid(cols: c, rows: r)
            let result = CollageTemplates.applyLocalTemplate(kind: kind, to: Array(ctrl.selectedIDs),
                in: original, canvasSize: CollageRenderer.canvasPixelSize(for: original), spacingH: 36, spacingV: 24,
                existingGroupID: gid)
            check(!apply.isEnabled && result.newState == original && ctrl.state == original,
                  "Layout: \(c)x\(r) with nine selected is disabled and cannot partially apply")
        }
        check(CollageTemplates.recommendedLocalTemplates(for: 9).allSatisfy { $0.spec.count == 9 },
              "Layout: recommendations for nine photos contain no extra or missing slots")
        let dense = CollageTemplates.resolvedCellRects(
            for: CollageLocalTemplateKind.grid(cols: 36, rows: 1).spec,
            in: CGRect(x: 0, y: 0, width: 80, height: 40),
            marginH: 0, marginV: 0, spacingH: 18, spacingV: 18)
        check(dense.count == 36 && close(dense.last?.maxX ?? 0, 80),
              "Layout: dense row stays inside the original selection")
        let large = Array(repeating: original.freeformItems[0], count: 580)
        for landscape in [true, false] {
            let spread = CollageTemplates.autoLayoutFreeform(
                items: large, canvasAspect: landscape ? 1.5 : 0.75, landscapeBias: landscape)
            check(Set(spread.map { $0.frame.origin.x }).count > 5 && spread.count == 580 &&
                spread.allSatisfy { $0.frame.size.width > 0 && $0.frame.size.height > 0 &&
                                    CGRect(x: 0, y: 0, width: 1, height: 1).contains($0.frame) },
                "Layout: all 580 photos fit on the page with positive frames, landscape=\(landscape)")
        }
        columns.integerValue = 3
        rows.integerValue = 3
        _ = columns.sendAction(columns.action, to: columns.target)
        check(apply.isEnabled, "Layout: a valid custom grid re-enables Apply")
        ctrl.setSelectedFrameAspect(.r2x3)
        let portrait = ctrl.state
        check(hasGrid(2.0 / 3.0), "Layout: 2:3 cells preserve both gaps")
        ctrl.setSelectedFrameAspect(.r1x1)
        check(hasGrid(1) && ctrl.state.canvasPreset == original.canvasPreset && ctrl.state.background == original.background,
              "Layout: nine square cells preserve 3x3 arrangement, page, backdrop and 36/24 px spacing")
        capture("square")
        ctrl.performUndo()
        check(ctrl.state == portrait, "Layout: batch cell ratio undoes in one step")
        ctrl.performRedo()
        let squares = ctrl.state
        let startingFrame = union(ctrl.selectedFreeformItems())
        for stretch in [false, true] {
            let start = CGPoint(x: startingFrame.maxX, y: startingFrame.midY)
            let end = CGPoint(x: start.x - startingFrame.width * 0.25, y: start.y)
            dispatchMouseDrag(in: ctrl, fromNorm: start, toNorm: end, modifiers: stretch ? [.shift] : [])
            let visible = union(ctrl.selectedFreeformItems())
            let expected = stretch
                ? close(visible.height, startingFrame.height) && ctrl.selectedFreeformItems().allSatisfy { $0.aspectLock == .free }
                : hasGrid(1) && visible.height < startingFrame.height * 0.9
            check(expected && visible.width < startingFrame.width * 0.9,
                  "Layout: resizing a square group with the side handle, Shift=\(stretch)")
            ctrl.performUndo()
            check(ctrl.state == squares, "Layout: undo handle resize restores the cell lock and bounds, Shift=\(stretch)")
        }
        let corner = CGPoint(x: startingFrame.minX, y: startingFrame.minY)
        dispatchMouseDrag(in: ctrl, fromNorm: corner,
                          toNorm: CGPoint(x: corner.x + startingFrame.width * 0.1, y: corner.y + startingFrame.height * 0.1),
                          modifiers: [.option])
        let centered = union(ctrl.selectedFreeformItems())
        check(close(centered.midX, startingFrame.midX) && close(centered.midY, startingFrame.midY)
              && close(centered.width, startingFrame.width * 0.8) && hasGrid(1),
              "Layout: Option corner resize keeps visible group center, locked cells and fixed spacing")
        capture("option-group")
        ctrl.performUndo()
        check(ctrl.state == squares, "Layout: one undo restores Option group resize")
        ctrl.scaleSelection(to: 90, fromPage: false, commit: false)
        ctrl.scaleSelection(to: 80, fromPage: false, commit: true)
        let scaled = union(ctrl.selectedFreeformItems())
        check(close(scaled.midX, startingFrame.midX) && close(scaled.midY, startingFrame.midY)
              && close(scaled.width, startingFrame.width * 0.8) && hasGrid(1)
              && ctrl.state.freeformItems.map(\.id) == squares.freeformItems.map(\.id),
              "Layout: continuous scale uses original selection center, no compounding, exact gaps and layer order")
        ctrl.performUndo()
        check(ctrl.state == squares, "Layout: continuous size change has one undo entry")
        ctrl.performRedo()
        ctrl.scaleSelection(to: 100, fromPage: false, commit: true)
        check(close(union(ctrl.selectedFreeformItems()).width, startingFrame.width) && hasGrid(1),
              "Layout: 80 to 100 percent restores size, square cells and original gaps")
        ctrl.scaleSelection(to: 80, fromPage: true, commit: true)
        let radial = union(ctrl.selectedFreeformItems())
        check(close(radial.midX, 0.5 + (startingFrame.midX - 0.5) * 0.8)
              && close(radial.midY, 0.5 + (startingFrame.midY - 0.5) * 0.8) && hasGrid(1),
              "Layout: page-centered scale changes location around page center")
        ctrl.setSelectedFrameAspect(.r9x16)
        check(hasGrid(9.0 / 16.0), "Layout: 9:16 cells preserve both gaps")
        ctrl.setSelectedFrameAspect(.original)
        check(ctrl.selectedFreeformItems().allSatisfy { close(ratio($0), $0.imageAspect) },
              "Layout: a mixed-orientation group restores each source aspect")
        prepare(7)
        let ids = Set(ctrl.state.freeformItems.prefix(3).map(\.id))
        ctrl.selectFreeformItems(ids: ids)
        let before = ctrl.state
        for row in [true, false] {
            let kind = CollageLocalTemplateKind.grid(cols: row ? 3 : 1, rows: row ? 1 : 3)
            _ = ctrl.applyLocalTemplateToSelection(kind: kind)
            let placed = ctrl.selectedFreeformItems()
            let untouched = ctrl.state.freeformItems.filter { !ids.contains($0.id) }
            let aligned = placed.allSatisfy {
                row ? close($0.frame.midY, placed[0].frame.midY) : close($0.frame.midX, placed[0].frame.midX)
            }
            check(placed.count == 3 && aligned && untouched == Array(before.freeformItems.dropFirst(3))
                  && ctrl.state.background == before.background && ctrl.state.canvasPreset == before.canvasPreset,
                  "Layout: \(kind.title) changes only the selected three of seven")
            let area = union(Array(before.freeformItems.prefix(3))).insetBy(dx: -0.0001, dy: -0.0001)
            check(placed.allSatisfy { area.contains($0.frame) && close(ratio($0), $0.imageAspect) },
                  "Layout: \(kind.title) respects original selection bounds and source aspects")
            if row { capture("row") }
            ctrl.performUndo()
            check(ctrl.state == before, "Layout: \(kind.title) undo restores complete document")
        }
        prepare(3)
        let items = ctrl.state.freeformItems
        ctrl.selectFreeformItems(ids: [items[0].id])
        if let window = ctrl.window {
            window.layoutIfNeeded()
            let target = items[2].frame
            let p = canvasNormToWindowPt(CGPoint(x: target.midX, y: target.midY), canvas: ctrl.canvasView)
            func toggle(clickCount: Int = 1) {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: .control,
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 1, clickCount: clickCount, pressure: 1) {
                        window.sendEvent(e)
                    }
                }
            }
            toggle()
            check(Set(ctrl.selectedFreeformItems().map(\.id)) == [items[0].id, items[2].id], "Layout: Ctrl-click adds on canvas")
            toggle(clickCount: 2)
            check(ctrl.selectedFreeformItems().map(\.id) == [items[0].id], "Layout: Ctrl-click removes on canvas")
        } else { check(false, "Layout: canvas window missing") }
        ctrl.selectFreeformItems(ids: [items[0].id])
        ctrl.setSelectedFrameAspect(.free)
        let looseState = ctrl.state
        let first = looseState.freeformItems[0]
        let rect = first.frame
        dispatchMouseDrag(in: ctrl, fromNorm: CGPoint(x: rect.maxX, y: rect.midY),
                          toNorm: CGPoint(x: rect.maxX + 0.1 * rect.width, y: rect.midY), modifiers: [.option])
        let bigger = ctrl.state.freeformItems[0]
        check(close(bigger.frame.midX, rect.midX) && close(bigger.frame.midY, rect.midY)
              && close(bigger.frame.width, rect.width * 1.2) && close(bigger.frame.height, rect.height * 1.2)
              && bigger.contentOffset == first.contentOffset && bigger.contentScale == first.contentScale
              && ctrl.state.freeformItems.dropFirst() == looseState.freeformItems.dropFirst(),
              "Layout: Option side handle enlarges a free frame in place without changing crop or neighbors")
        capture("option-single")
        ctrl.performUndo()
        check(ctrl.state == looseState, "Layout: one undo restores Option single resize")
        ctrl.setSelectedFrameAspect(.r1x1)
        let locked = ctrl.state
        let box = locked.freeformItems[0].frame
        for flags: NSEvent.ModifierFlags in [.shift, .control, [.option, .shift]] {
            dispatchMouseDrag(in: ctrl, fromNorm: CGPoint(x: box.maxX, y: box.midY),
                              toNorm: CGPoint(x: box.maxX - 0.1 * box.width, y: box.midY), modifiers: flags)
            let changed = ctrl.state.freeformItems[0]
            check(close(changed.frame.height, box.height) && changed.aspectLock == .free
                  && close(changed.frame.width, box.width * (flags.contains(.option) ? 0.8 : 0.9))
                  && (flags.contains(.option) ? close(changed.frame.midX, box.midX) : close(changed.frame.minX, box.minX)),
                  "Layout: single frame free stretch, flags=\(flags.rawValue)")
            ctrl.performUndo()
            check(ctrl.state == locked, "Layout: undo restores lock after stretch, flags=\(flags.rawValue)")
        }
        prepare(3)
        ctrl.selectFreeformItems(ids: Set(ctrl.state.freeformItems.prefix(2).map(\.id)))
        ctrl.applyBatchStyleToSelection(actionName: "fixture") {
            $0.contentScale = 1.6
            $0.contentOffset = CGPoint(x: 0.15, y: -0.25)
        }
        let loose = ctrl.selectedFreeformItems()
        ctrl.setSelectedFrameAspect(.r1x1)
        let firstSquares = ctrl.selectedFreeformItems()
        check(zip(loose, firstSquares).allSatisfy { $0.frame.insetBy(dx: -0.0001, dy: -0.0001).contains($1.frame) },
              "Layout: squaring loose frames cannot expand over neighbouring photos")
        ctrl.setSelectedFrameAspect(.r9x16)
        ctrl.setSelectedFrameAspect(.r1x1)
        check(ctrl.selectedFreeformItems() == firstSquares, "Layout: trying ratios on loose frames never compounds shrinkage")
        let crop = ctrl.state
        ctrl.setSelectedFrameAspect(.original)
        check(ctrl.selectedFreeformItems().allSatisfy {
            close(ratio($0), $0.imageAspect) && $0.contentScale == 1.6 && $0.contentOffset == CGPoint(x: 0.15, y: -0.25)
        } && ctrl.state.freeformItems.last == crop.freeformItems.last && ctrl.state.background == crop.background,
              "Layout: 2/3 restore source ratio keeps hand-adjusted crop, backdrop and third photo")
        ctrl.performUndo()
        check(ctrl.state == crop, "Layout: restore source ratios undoes once")
        ctrl.resetSelectedCrops()
        check(ctrl.state.freeformItems.map(\.frame) == crop.freeformItems.map(\.frame)
              && ctrl.selectedFreeformItems().allSatisfy { $0.contentScale == 1 && $0.contentOffset == .zero }
              && ctrl.state.freeformItems.last == crop.freeformItems.last,
              "Layout: reset inner crops leaves frame geometry untouched")
        ctrl.performUndo()
        check(ctrl.state == crop, "Layout: reset crop undoes once")
        ctrl.resetSelectedCrops(fitMode: .fit)
        check(ctrl.selectedFreeformItems().allSatisfy { $0.fitMode == .fit && $0.contentScale == 1 },
              "Layout: Fit is independent of frame aspect and cannot retain a zoomed crop")
    }
}
