import AppKit

extension CollageSelfTest {
    static func verifyPrecision(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL, completion: @escaping () -> Void) {
        guard let window = ctrl.window, let root = window.contentView, urls.count >= 3 else {
            check(false, "Precision: fixtures"); completion(); return
        }
        let canvas = ctrl.canvasView
        func views(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(views) }
        func find(_ id: String) -> NSView? { views(root).first { $0.identifier?.rawValue == id } }
        func capture(_ name: String) {
            window.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.12))
            snapshotWindow(window, to: out.appendingPathComponent("precision-" + name + ".png"))
        }
        func record(_ result: Bool, _ name: String) { check(result, "Precision: " + name) }
        func close(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a-b) < 0.00001 }
        func event(_ type: NSEvent.EventType, _ p: CGPoint, _ n: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 11, clickCount: n, pressure: 1)!
        }
        func menu(_ name: String, _ x: CGFloat, _ y: CGFloat) {
            let pt = canvasNormToWindowPt(CGPoint(x: x, y: y), canvas: canvas)
            guard let menu = canvas.menu(for: event(.rightMouseDown, pt)), let button = menu.item(withTitle: name),
                  let action = button.action, NSApp.sendAction(action, to: button.target, from: button) else {
                record(false, "missing context action " + name); return
            }
        }
        func input(_ name: String, _ number: String, cancel: Bool = false) {
            guard let f = find("collage.numeric." + name) as? CollageNumericField else {
                record(false, "missing numeric readout " + name); return
            }
            window.layoutIfNeeded()
            f.scrollToVisible(f.bounds)
            let pt = f.convert(CGPoint(x: f.bounds.midX, y: f.bounds.midY), to: nil)
            f.mouseDown(with: event(.leftMouseDown, pt, 2))
            guard let editor = f.currentEditor() as? NSTextView else {
                record(false, "field did not begin editing " + name); return
            }
            editor.selectAll(nil)
            editor.insertText(number, replacementRange: editor.selectedRange())
            if cancel { editor.doCommand(by: #selector(NSResponder.cancelOperation(_:))) } else { editor.insertNewline(nil) }
            window.makeFirstResponder(canvas)
        }
        func link(_ mode: CollageSpacingLink) {
            (find("collage.link." + mode.rawValue) as? NSButton)?.performClick(nil)
        }

        ctrl.present(photoURLs: Array(urls.prefix(3)))
        ctrl.switchMode(to: .template)
        ctrl.applyCustomGrid(cols: 2, rows: 2, alsoRatio: nil)
        let initial = ctrl.state
        input(L10n.t("collage.param.spacingH", "横向间距"), "27")
        record(ctrl.state.templateSpacingH == 27 && ctrl.state.templateSpacingV == initial.templateSpacingV, "input changes only one axis")
        link(.gaps)
        input(CollageSpacingLink.gaps.label, "33")
        record(ctrl.state.templateSpacingH == 33 && ctrl.state.templateSpacingV == 33 && ctrl.state.templateMarginV == initial.templateMarginV, "inner only")
        link(.margins)
        input(CollageSpacingLink.margins.label, "85")
        record(ctrl.state.templateSpacingV == 33 && ctrl.state.templateMarginH == 85 && ctrl.state.templateMarginV == 85, "outer only")
        link(.all)
        let beforeValue = ctrl.state
        input(L10n.t("collage.precise.sync", "联动调整边距"), "42")
        let linked = ctrl.state
        record([linked.templateMarginV, linked.templateMarginH, linked.templateSpacingV, linked.templateSpacingH] == [42,42,42,42],
               "one exact value for all gaps and margins")
        ctrl.performUndo()
        record(ctrl.state == beforeValue, "linked edit is one undo")
        ctrl.performRedo()
        input(L10n.t("collage.precise.sync", "联动调整边距"), "abc")
        record(ctrl.state == linked, "invalid input leaves layout unchanged")
        input(L10n.t("collage.precise.sync", "联动调整边距"), "13", cancel: true)
        record(ctrl.state == linked, "Esc keeps the previous number")
        capture("linked")
        link(.all)
        input(L10n.t("collage.param.radius", "圆角"), "999")
        record(ctrl.state.templateCornerRadius == 120 && ctrl.state.templateLink == nil, "unlink and clamp numeric input")
        capture("template")

        ctrl.switchMode(to: .freeform)
        var page = ctrl.state
        for i in page.freeformItems.indices {
            page.freeformItems[i].frame = CGRect(x: 0.06 + CGFloat(i)*0.31, y: 0.24, width: 0.25, height: 0.36)
            page.freeformItems[i].aspectLock = .free
        }
        ctrl.commitState(page, actionName: "Fixture")
        canvas.fitCanvasToWindow()
        window.layoutIfNeeded()
        let ids = page.freeformItems.map(\.id)
        menu(L10n.t("collage.layers.lock", "锁定"), 0.45, 0.34)
        record(ctrl.state.freeformItems[1].isLocked && ctrl.selectedIDs.isEmpty, "right click locks and deselects")
        dispatchMouseDrag(in: ctrl, fromNorm: CGPoint(x: 0.01, y: 0.1), toNorm: CGPoint(x: 0.96, y: 0.80))
        record(ctrl.selectedIDs == Set([ids[0], ids[2]]), "marquee ignores locked layer")
        capture("locked")
        canvas.selectAllFreeformItems()
        record(ctrl.selectedIDs == Set([ids[0], ids[2]]), "select all ignores locked layer")
        let middle = ctrl.state.freeformItems[1]
        canvas.deleteSelectedItems()
        record(ctrl.state.freeformItems == [middle], "delete leaves locked photo")
        ctrl.performUndo()
        ctrl.placePhotosOnCanvas([urls[2]], replaceIndex: 1, insertIndex: nil)
        record(ctrl.state.freeformItems[1] == middle, "drop cannot replace locked photo")
        ctrl.performUndo()
        menu(L10n.t("collage.layers.unlock", "解锁"), 0.45, 0.34)
        record(ctrl.state == page, "right click unlock restores untouched layer")
        ctrl.selectFreeformItems(ids: [ids[0],ids[2]])
        menu(L10n.t("collage.layers.front", "置于顶层"), 0.1, 0.3)
        record(ctrl.state.freeformItems.map(\.id) == [ids[1],ids[0],ids[2]], "bring multi selection forward without reversing")
        menu(L10n.t("collage.layers.back", "置于底层"), 0.1, 0.3)
        record(ctrl.state.freeformItems.map(\.id) == [ids[0],ids[2],ids[1]], "send multi selection to back")
        canvas.lockSelection()
        record(ctrl.state.freeformItems.filter(\.isLocked).count == 2, "lock multiple")
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .option], timestamp: 0,
                                    windowNumber: window.windowNumber, context: nil, characters: "l", charactersIgnoringModifiers: "l",
                                    isARepeat: false, keyCode: 37) {
            record(ctrl.handleWindowKeyEquivalent(e) && ctrl.state.freeformItems.allSatisfy { !$0.isLocked }, "unlock all shortcut")
        }
        ctrl.commitState(page, actionName: "Reset")
        ctrl.selectFreeformItems(ids: [ids[0]])
        dispatchMouseDrag(in: ctrl, fromNorm: CGPoint(x: 0.12, y: 0.31), toNorm: CGPoint(x: 0.056, y: 0.067))
        let origin = ctrl.state.freeformItems[0].frame
        record(close(origin.minX, 0) && close(origin.minY, 0), "left and top snap at the paper edge")
        dispatchMouseDrag(in: ctrl, fromNorm: CGPoint(x: origin.maxX, y: origin.maxY), toNorm: CGPoint(x: 0.996, y: 1.003))
        let frame = ctrl.state.freeformItems[0].frame
        record(close(frame.width, 1) && close(frame.height, 1), "corner handle snaps right and bottom")
        ctrl.commitState(page, actionName: "Reset")
        ctrl.selectFreeformItems(ids: [ids[2]])
        menu(L10n.t("collage.layers.fill", "铺满画布并置底"), 0.74, 0.31)
        let filled = ctrl.state.freeformItems[0]
        record(filled.id == ids[2] && filled.frame == CGRect(x: 0, y: 0, width: 1, height: 1)
               && filled.fitMode == .fill && ctrl.state.freeformItems.suffix(2) == page.freeformItems.prefix(2), "fill and back in one command")
        capture("fill")
        var dark = ctrl.state
        dark.background = .solid("#000000")
        var light = ctrl.state
        light.background = .solid("#FFFFFF")
        if let rendered = CollageRenderer.renderFinalCGImage(state: light),
           let darkImage = CollageRenderer.renderFinalCGImage(state: dark) {
            let rep = NSBitmapImageRep(cgImage: rendered)
            let darkRep = NSBitmapImageRep(cgImage: darkImage)
            let covered = [0, rendered.width-1].allSatisfy { x in
                [0, rendered.height-1].allSatisfy { y in
                    guard let c = rep.colorAt(x: x, y: y) else { return false }
                    return c.alphaComponent > 0.99 && c == darkRep.colorAt(x: x, y: y)
                }
            }
            record(covered && CollageRenderer.write(cgImage: rendered, to: out.appendingPathComponent("precision-fill-export.png"), format: .png),
                   "full-bleed photo covers all four outermost corner pixels in export")
        } else { record(false, "fill export failed") }
        ctrl.performUndo()
        record(ctrl.state == page, "undo restores frame and layer order")

        ctrl.switchMode(to: .strip)
        for direction in [CollageStripDirection.vertical, .horizontal] {
            var start = ctrl.state
            start.stripDirection = direction
            start.stripBasePixels = 1600
            start.stripSpacing = 12
            ctrl.commitState(start, actionName: "Strip")
            canvas.fitCanvasToWindow()
            let original = CollageRenderer.stripLayout(for: start)
            func point(_ rect: CGRect, _ size: CGSize) -> CGPoint {
                CGPoint(x: rect.midX / size.width, y: rect.midY / size.height)
            }
            let location = point(original.itemRects[1], original.canvasSize)
            let pos = canvasNormToWindowPt(location, canvas: canvas)
            canvas.mouseDown(with: event(.leftMouseDown, pos))
            canvas.mouseUp(with: event(.leftMouseUp, pos))
            input(L10n.t("collage.strip.itemSize", "单张大小"), "64")
            let resized = CollageRenderer.stripLayout(for: ctrl.state)
            let box = resized.itemRects[1]
            record(ctrl.state.stripItems[1].stripSize == 0.64 && resized.itemRects[0] == original.itemRects[0]
                   && resized.itemRects[2].size == original.itemRects[2].size &&
                   (direction == .vertical ? (box.width == 1024 && box.midX == 800) : (box.height == 1024 && box.midY == 800)),
                   "independent centered item size in " + String(describing: direction))
            input(L10n.t("collage.param.zoom", "框内缩放"), "165")
            let cropped = ctrl.state
            record(cropped.stripItems[1].contentScale == 1.65 && cropped.stripItems[0] == start.stripItems[0]
                   && CollageRenderer.stripLayout(for: cropped).itemRects == resized.itemRects, "crop zoom leaves neighbours still")
            let mid = point(box, resized.canvasSize)
            let p = canvasNormToWindowPt(mid, canvas: canvas)
            canvas.mouseDown(with: event(.leftMouseDown, p, 2))
            canvas.mouseUp(with: event(.leftMouseUp, p, 2))
            dispatchMouseDrag(in: ctrl, fromNorm: mid, toNorm: CGPoint(x: mid.x+0.03, y: mid.y-0.03))
            record(canvas.isEditingContent && ctrl.state.stripItems[1].contentOffset != .zero &&
                   ctrl.state.stripItems.map(\.url) == start.stripItems.map(\.url), "strip pan does not reorder")
            let name = direction == .vertical ? "vertical" : "horizontal"
            capture(name)
            let image = CollageRenderer.renderFinalCGImage(state: ctrl.state)
            record(image.map { CGFloat($0.width) == resized.canvasSize.width && CGFloat($0.height) == resized.canvasSize.height &&
                CollageRenderer.write(cgImage: $0, to: out.appendingPathComponent("precision-" + name + ".jpg"), format: .jpeg) } == true,
                "strip preview and export dimensions")
            canvas.isEditingContent = false
            ctrl.commitState(start, actionName: "Reset")
        }

        ctrl.switchMode(to: .freeform)
        ctrl.beginNewCaption()
        if let editor = ctrl.inlineText {
            let before = ctrl.undoCount
            window.layoutIfNeeded()
            let fields = [editor.size, editor.paragraph, editor.indent]
            let fit = fields.allSatisfy { field -> Bool in
                guard let row = field.superview as? NSStackView, let label = row.arrangedSubviews.first as? NSTextField,
                      let font = label.font else { return false }
                let w = (label.stringValue as NSString).size(withAttributes: [.font: font]).width
                return label.bounds.width >= w && row.frame.maxX <= editor.bounds.width + 1
            }
            record(fit, "caption number labels and units fit the inspector")
            editor.input.string = "囍   /   WEDDING"
            editor.input.didChangeText()
            let families = NSFontManager.shared.availableFontFamilies
            let family = families.first(where: { $0 == "Georgia" }) ?? families.first
            if let family {
                editor.fontPicker.selectItem(withTitle: family)
                editor.fontPicker.sendAction(editor.fontPicker.action, to: editor.fontPicker.target)
                if let layer = ctrl.state.freeformItems.last?.textLayer {
                    record(NSFont(name: layer.fontName, size: 18)?.familyName == family && layer.text == editor.input.string,
                           "select installed font on live canvas")
                } else { record(false, "caption not created") }
            }
            editor.finish()
            record(ctrl.state.freeformItems.count == page.freeformItems.count + 1 && ctrl.undoCount == before+2,
                   "typing is one undo and choosing a font is another")
            ctrl.performUndo()
            record(ctrl.state.freeformItems.count == page.freeformItems.count + 1 &&
                   ctrl.state.freeformItems.last?.textLayer?.text == editor.input.string, "undo reverts only the font choice")
            ctrl.performUndo()
            record(ctrl.state.freeformItems.count == page.freeformItems.count, "undo removes added text")
        } else { record(false, "new inline text editor missing") }

        let lib = CollageBackgroundLibrary.shared
        let directory = out.appendingPathComponent("local-fixtures", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = urls.prefix(2).map { directory.appendingPathComponent($0.lastPathComponent) }
        for (src,dst) in zip(urls,files) { try? FileManager.default.copyItem(at: src, to: dst) }
        lib.removeAllCustom()
        lib.addFolder(directory)
        lib.addImages([files[0]])
        _ = selectBackgroundTab(L10n.t("collage.bgTab.local", "底图库"), in: root)
        func card() -> NSView? { views(root).first { $0.accessibilityLabel() == files[0].lastPathComponent } }
        _ = card()?.accessibilityPerformPress()
        let active = ctrl.state
        // 等待真实卡片完成异步绘制，检查中间区域而非选中标记。
        func hasImage(_ card: NSView) -> Bool {
            guard let rep = card.bitmapImageRepForCachingDisplay(in: card.bounds) else { return false }
            card.cacheDisplay(in: card.bounds, to: rep)
            guard let image = rep.cgImage else { return false }
            return sampleRegionStdDev(in: image, normRect: CGRect(x: 0.15, y: 0.24, width: 0.7, height: 0.65)).stdDev > 7
        }
        func waitForCards(_ retries: Int) {
            window.layoutIfNeeded()
            let thumbnails = views(root).filter { v in files.contains { $0.lastPathComponent == v.accessibilityLabel() } }
            let ready = thumbnails.count == 2 && thumbnails.allSatisfy(hasImage)
            if !ready && retries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { waitForCards(retries-1) }
                return
            }
            record(ready, "both library cards draw image pixels")
            capture("library")
            (find("collage.library.remove") as? NSButton)?.performClick(nil)
            lib.rescan()
            record(!lib.imageURLs.contains(files[0]) && lib.imageURLs.contains(files[1]) && active.background == .image(files[0])
                    && ctrl.state == active && FileManager.default.fileExists(atPath: files[0].path), "remove library item, preserve canvas and original")
            lib.addImages([files[0]])
            record(lib.imageURLs.count == 2, "explicitly add hidden folder photo again")
            lib.removeFolder(directory)
            record(lib.imageURLs == [files[0]] && lib.folderURLs.isEmpty, "detach directory keeps independently added photo")
            lib.removeAllCustom()
            record(lib.imageURLs.isEmpty && ctrl.state == active && files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) },
                   "clear library preserves originals and applied artwork")
            completion()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { waitForCards(25) }
    }
}
