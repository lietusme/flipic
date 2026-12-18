import AppKit
import ImageIO
import UniformTypeIdentifiers

extension CollageSelfTest {
    @MainActor static func verifyOutputFlow(_ ctrl: CollageWindowController, _ group: [CollageItem],
                                            _ saved: CollageDocumentState, _ out: URL) async {
        let board = ctrl.imagePasteboard
        guard QuietTest.on, board.name != NSPasteboard.general.name, let window = ctrl.window,
              let view = window.contentView, group.count == 5 else { check(false, "Flow: missing fixture"); return }
        func record(_ pass: Bool, _ note: String) { check(pass, "Flow: " + note) }
        func ready(_ block: () -> Bool) async -> Bool {
            let limit = Date().addingTimeInterval(8)
            while !block(), Date() < limit { try? await Task.sleep(nanoseconds: 30_000_000) }
            return block()
        }
        func button(_ view: NSView, _ action: Selector) -> NSButton? {
            if let b = view as? NSButton, b.action == action { return b }
            for v in view.subviews { if let b = button(v, action) { return b } }
            return nil
        }
        func send(_ control: NSControl) { _ = control.sendAction(control.action, to: control.target) }
        func inspect(_ data: Data?) -> NSBitmapImageRep? {
            guard let data, let src = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetType(src) as String? == UTType.png.identifier,
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            return NSBitmapImageRep(cgImage: cg)
        }
        let ids = Set(group.map(\.id))
        ctrl.selectFreeformItems(ids: ids)
        let initialFrame = window.frame
        window.setFrame(NSRect(origin: initialFrame.origin, size: window.minSize), display: false)
        window.layoutIfNeeded()
        if let copy = button(view, #selector(CollageWindowController.copyCollageImage)),
           let save = button(view, #selector(CollageWindowController.saveToOutputBox)),
           let send = button(view, #selector(CollageWindowController.exportCollage)),
           let bar = copy.superview {
            snapshotView(bar, to: out.appendingPathComponent("compact.png"))
            let expected = L10n.t("collage.flow.exportSel", "导出选区…")
            let visible = bar.subviews.filter { !$0.isHidden && $0.frame.height > 2 }
            let byX = visible.sorted { $0.frame.minX < $1.frame.minX }
            let fits = zip(byX, byX.dropFirst()).allSatisfy { a, b in a.frame.maxX <= b.frame.minX + 2 }
            record(fits && send.title.contains(expected) && copy.toolTip == L10n.t("collage.png.copy", "复制选区为透明 PNG")
                   && save.toolTip == L10n.t("collage.btn.saveSelBox", "存入成品盒（可复用组合）"),
                   "narrow toolbar controls do not overlap and label the selection")
        } else { record(false, "missing toolbar actions") }
        window.setFrame(initialFrame, display: false)
        window.layoutIfNeeded()
        let picker = CollageExportPanel(selection: group, source: out, last: nil, controller: ctrl)
        picker.scalePopup.selectItem(at: 1)
        send(picker.scalePopup)
        record(picker.output.size == CGSize(width: 1656, height: 3717), "1.5x preview matches selection pixels")
        // 导出面板选 1.5× 会记成复制清晰度（两者共用一个记忆值），这是产品行为；
        // 后面的复制、拖出检查按出厂默认 1× 比对，所以这里还原，不让它漏给后面的步骤。
        record(CollageCopyScale.current == 1.5, "export panel 1.5x is remembered as the copy scale")
        CollageCopyScale.current = 1
        func input(_ field: NSTextField, _ text: String) {
            field.stringValue = text
            picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        }
        picker.scalePopup.selectItem(at: 2)
        send(picker.scalePopup)
        record(picker.validSize && picker.widthField.stringValue == "1656" && picker.heightField.stringValue == "3717",
               "switching from preset to custom keeps plain digits")
        input(picker.widthField, "552")
        record(picker.validSize && picker.heightField.integerValue == 1239 && picker.scalePopup.indexOfSelectedItem == 2,
               "entering width sets custom height with aspect locked")
        input(picker.heightField, "826")
        record(picker.validSize && picker.widthField.integerValue == 368, "height drives width too")
        for value in ["0", "-1", "12.5", "oops", "24001", "12000"] {
            input(picker.widthField, value)
            do {
                try picker.panel(NSObject(), validate: out)
                record(false, "invalid size accepted " + value)
            } catch { record(!picker.validSize, "reject invalid or oversized output " + value) }
        }
        input(picker.widthField, "552")
        picker.panel.nameFieldStringValue = "chosen.name.png"
        picker.rangePicker.selectedSegment = 1
        send(picker.rangePicker)
        record(picker.output.size == CGSize(width: 552, height: 828) && picker.panel.nameFieldStringValue == "chosen.name.png",
               "scope switch keeps custom width and user filename")
        picker.transparent.performClick(nil)
        picker.rangePicker.selectedSegment = 0
        send(picker.rangePicker)
        record(picker.transparent.state == .on && picker.output.size == CGSize(width: 552, height: 1239),
               "page and selection remember transparency independently")
        let file = out.appendingPathComponent("selection-custom.png")
        let store = CollageOutputStore.shared
        var count = store.entries.count
        picker.addToBox.state = .on
        ctrl.writeExport(to: file, snapshot: saved, options: picker)
        let boxReady = await ready { store.entries.count > count }
        let small = inspect(try? Data(contentsOf: file))
        record(boxReady && small?.pixelsWide == 552 && small?.pixelsHigh == 1239 &&
               small?.colorAt(x: 430, y: 1050)?.alphaComponent == 0 &&
               small?.colorAt(x: 120, y: 1050)?.alphaComponent == 1 &&
               store.entries.first?.reusableGroup?.items.count == 5, "custom export plus editable copy in output box")
        if let save = button(view, #selector(CollageWindowController.saveToOutputBox)) {
            count = store.entries.count
            save.performClick(nil)
            let stored = await ready { store.entries.count > count }
            record(stored && store.entries.first?.reusableGroup?.items.count == 5 &&
                   store.entries.first?.pixelSize == CGSize(width: 1104, height: 2478), "top save uses selected editable group")
            count = store.entries.count
            if let entry = save.menu?.items.first, let action = entry.action {
                _ = NSApp.sendAction(action, to: entry.target, from: entry)
                let savedPage = await ready { store.entries.count > count }
                record(savedPage && store.entries.first?.reusableGroup == nil &&
                       store.entries.first?.pixelSize == CGSize(width: 2160, height: 3240), "top save menu can store whole page")
            } else { record(false, "missing save page menu") }
        } else { record(false, "missing toolbar save") }

        if let drag = button(view, #selector(CollageWindowController.canvasDidRequestExportSelection)) as? CollagePNGDragButton,
           let export = drag.makeDrag?() {
            let dragBoard = NSPasteboard.withUniqueName()
            defer { dragBoard.releaseGlobally() }
            dragBoard.clearContents()
            let advertised = dragBoard.writeObjects([export.pasteboardItem()])
            let targetBoard = NSPasteboard(name: dragBoard.name)
            let bitmap = targetBoard.data(forType: .png)
            let urls = targetBoard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
            let url = urls?.first
            record(advertised && url == export.file && url?.pathExtension == "png" && !group.contains(where: { $0.url == url }),
                   "drag board offers one generated PNG file without leaking photo URLs")
            let item = inspect(bitmap)
            let data = url.flatMap { try? Data(contentsOf: $0) }
            record(item?.pixelsWide == 1104 && item?.pixelsHigh == 2478 &&
                   item?.colorAt(x: 840, y: 2110)?.alphaComponent == 0 && bitmap == data,
                   "native drag board delivers the same transparent PNG for file and bitmap consumers")
            record(data != nil && data == (try? Data(contentsOf: out.appendingPathComponent("selection.png"))),
                   "file consumer gets the same bytes as direct selection export")
            try? data?.write(to: out.appendingPathComponent("dragged.png"))
            export.cancel()
            let removed = await ready { !FileManager.default.fileExists(atPath: export.file.path) }
            record(removed, "cancelled drag cleans its own temporary PNG")
        } else { record(false, "missing PNG drag handle") }

        await verifyEditablePaste(ctrl, group, saved, out)
        await verifyOutputBackgrounds(ctrl, saved, out)
    }
}

private extension CollageSelfTest {
    @MainActor static func verifyEditablePaste(_ ctrl: CollageWindowController, _ group: [CollageItem],
                                               _ saved: CollageDocumentState, _ out: URL) async {
        let board = ctrl.imagePasteboard
        let imports = out.appendingPathComponent("test-imports", isDirectory: true)
        let ids = Set(group.map(\.id))
        func record(_ pass: Bool, _ note: String) { check(pass, "Flow: " + note) }
        func waitForCopy() async {
            let deadline = Date().addingTimeInterval(10)
            while ctrl.copyInProgress, Date() < deadline { try? await Task.sleep(nanoseconds: 20_000_000) }
        }
        var designed = saved
        designed.freeformItems[0].contentScale = 1.6
        designed.freeformItems[0].contentOffset = CGPoint(x: 0.42, y: 0)
        designed.freeformItems[1].opacity = 0.4
        designed.freeformItems[2].monochrome = true
        let bounds = group.reduce(CGRect.null) { $0.union($1.frame) }
        designed.freeformGroups[0].layoutMeta = CollageGroupLayoutMeta(kind: .grid(cols: 2, rows: 3),
                                                                     spacingH: 24, spacingV: 24, bounds: bounds)
        ctrl.commitState(designed, actionName: "paste fixture")
        ctrl.selectFreeformItems(ids: ids)
        ctrl.window?.makeFirstResponder(ctrl.canvasView)
        let history = ctrl.undoCount
        board.clearContents()
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0,
                                   windowNumber: ctrl.window!.windowNumber, context: nil, characters: "\u{16}",
                                   charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)!
        ctrl.copyQueue.isSuspended = true
        ctrl.copyCollageImage()
        let queued = ctrl.handleWindowKeyEquivalent(key)
        try? await Task.sleep(nanoseconds: 350_000_000)
        record(ctrl.copyProgressVisible && ctrl.copyInProgress, "slow copies show an in-progress message")
        ctrl.copyQueue.isSuspended = false
        await waitForCopy()
        record(!ctrl.copyProgressVisible && !ctrl.copyInProgress, "copy progress clears after completion")
        let pasted = ctrl.selectedFreeformItems()
        record(queued && pasted.count == 5 && ctrl.state.freeformGroups.count == 2 &&
               ctrl.state.freeformItems.count == 10 && ctrl.undoCount == history + 1,
               "immediate Ctrl+V waits for copy and creates one editable group in one undo step")
        record(board.types?.contains(.png) == true && board.types?.contains(.tiff) == true &&
               board.types?.contains(.fileURL) != true && board.types?.contains(.string) != true,
               "external clipboard contains image representations without local paths")
        if pasted.count == 5, let gid = pasted[0].groupID {
            record(gid != group.first?.groupID && pasted.allSatisfy { $0.groupID == gid } &&
                   ids.isDisjoint(with: pasted.map(\.id)) && Set(group.map(\.sourceSlotID)).isDisjoint(with: pasted.map(\.sourceSlotID)) &&
                   ctrl.state.photoSlots.count == saved.photoSlots.count + 5, "new group, layers and photo slots are independent")
            record(pasted.map(\.url) == group.map(\.url) && pasted[0].contentScale == 1.6 &&
                   pasted[0].contentOffset.x == 0.42 && pasted[1].opacity == 0.4 && pasted[2].monochrome == true &&
                   pasted[4].frame.size == group[4].frame.size && pasted[4].frame.origin != group[4].frame.origin &&
                   ctrl.state.freeformGroups.last?.layoutMeta?.spacingH == 24,
                   "order, crop, opacity, monochrome, physical size and grid spacing are preserved")
            ctrl.canvasDidDropFiles([group[1].url], outputEntryID: nil, at: 9, insertIndex: nil, canvasNormalizedPoint: nil)
            record(ctrl.state.freeformItems[4].url == group[4].url && ctrl.state.freeformItems[9].url == group[1].url,
                   "replacing the fifth pasted photo leaves its source intact")
            ctrl.performUndo()
        }
        ctrl.performUndo()
        record(ctrl.state == designed, "undo removes the entire paste without changing source")
        ctrl.selectFreeformItems(ids: [])
        ctrl.paste(nil)
        record(ctrl.state.freeformItems.count == 10 && ctrl.selectedIDs.count == 5, "paste after deselection retains its copy snapshot")
        ctrl.performUndo()
        ctrl.selectFreeformItems(ids: [group[1].id], editingGroup: group[1].groupID)
        ctrl.copyCollageImage()
        await waitForCopy()
        ctrl.pasteImages(from: board, directory: imports)
        record(ctrl.state.freeformItems.count == 6 && ctrl.state.freeformItems.last?.groupID == nil &&
               ctrl.state.freeformItems.last?.url == group[1].url, "copying one member does not clone other group members")
        ctrl.performUndo()
        ctrl.selectFreeformItems(ids: ids)
        ctrl.canvasDidRequestCopySelection(asJPEG: false)
        await waitForCopy()
        ctrl.pasteImages(from: board, directory: imports)
        record(ctrl.state.freeformItems.count == 6 && ctrl.state.freeformItems.last?.url.pathExtension == "png",
               "explicit Copy as PNG pastes a single flattened transparent image")
        ctrl.performUndo()
        ctrl.selectFreeformItems(ids: ids)
        ctrl.copyCollageImage()
        board.clearContents()
        board.setString("new owner", forType: .string)
        await waitForCopy()
        record(board.string(forType: .string) == "new owner" && !ctrl.copyProgressVisible,
               "a later clipboard owner wins while rendering")
        ctrl.selectFreeformItems(ids: ids)
        ctrl.copyCollageImage()
        ctrl.selectFreeformItems(ids: [group[0].id], editingGroup: group[0].groupID)
        ctrl.copyCollageImage()
        await waitForCopy()
        ctrl.pasteImages(from: board, directory: imports)
        record(ctrl.state.freeformItems.count == 6 && ctrl.state.freeformItems.last?.url == group[0].url,
               "two quick copies keep the last selection")
        ctrl.performUndo()

        var text = saved
        text.freeformItems[3].textLayer = CollageTextLayer(text: "喜 Joy", lineWidth: 320)
        text.freeformItems[3].url = URL(string: "flipic-text://local/\(UUID().uuidString)")!
        ctrl.commitState(text, actionName: "mixed fixture")
        ctrl.selectFreeformItems(ids: ids)
        ctrl.copyCollageImage()
        await waitForCopy()
        ctrl.pasteImages(from: board, directory: imports)
        record(ctrl.selectedFreeformItems().map(\.textLayer) == text.freeformItems.map(\.textLayer) &&
               ctrl.state.photoSlots.count == text.photoSlots.count + 4,
               "mixed text and photos stay editable without a bogus text photo slot")
        ctrl.performUndo()
        let file = out.appendingPathComponent(UUID().uuidString + ".jpg")
        do {
            try FileManager.default.copyItem(at: group[0].url, to: file)
            var disappearing = saved
            disappearing.freeformItems[0].url = file
            ctrl.commitState(disappearing, actionName: "short-lived photo")
            ctrl.selectFreeformItems(ids: ids)
            ctrl.copyCollageImage()
            await waitForCopy()
            ctrl.performUndo()
            try FileManager.default.removeItem(at: file)
            ctrl.pasteImages(from: board, directory: imports)
            record(ctrl.state.freeformItems.count == 6 && ctrl.state.freeformItems.last?.url.pathExtension == "png",
                   "missing original falls back to the copied bitmap")
        } catch { record(false, "temporary source fixture failed") }
        ctrl.commitState(saved, actionName: "restore fixture")
        ctrl.selectFreeformItems(ids: [])
    }

    @MainActor static func verifyOutputBackgrounds(_ ctrl: CollageWindowController, _ saved: CollageDocumentState,
                                                   _ out: URL) async {
        func record(_ pass: Bool, _ note: String) { check(pass, "Flow: " + note) }
        func pagePNG() -> CollageExportPanel {
            let p = CollageExportPanel(selection: nil, source: out, last: nil, controller: ctrl)
            p.formatPopup.selectItem(at: 1)
            _ = p.formatPopup.sendAction(p.formatPopup.action, to: p.formatPopup.target)
            return p
        }
        let original = ctrl.state
        ctrl.chooseSolid("#FFFFFF")
        let white = pagePNG()
        record(white.transparent.state == .off && ctrl.state.choseSolidColor == true,
               "choosing white explicitly keeps it even when the page was already white")
        let encoded = try? JSONEncoder().encode(ctrl.state)
        let decoded = encoded.flatMap { try? JSONDecoder().decode(CollageDocumentState.self, from: $0) }
        record(decoded?.prefersClearPNG == false, "draft round trip keeps the explicit color choice")
        ctrl.performUndo()
        record(ctrl.state == original && pagePNG().transparent.state == .on, "undo returns to default clear page PNG")
        let styles: [CollageBackground] = [.paper(.brocadeXi), .gradient("#8C2617", "#DBB255", 30),
                                           .image(saved.freeformItems[0].url), .solid("#A83322")]
        for (i, style) in styles.enumerated() {
            var designed = saved
            designed.background = style
            ctrl.commitState(designed, actionName: "background \(i)")
            let p = pagePNG()
            let limit = Date().addingTimeInterval(6)
            while p.preview.image == nil, Date() < limit { try? await Task.sleep(nanoseconds: 30_000_000) }
            let scaled = CGSize(width: 400, height: 600)
            let cg = CollageRenderer.renderFinalCGImage(state: designed, scope: p.scope, targetSize: scaled)
            let corner = cg.map(NSBitmapImageRep.init(cgImage:))?.colorAt(x: 0, y: 0)
            record(p.transparent.state == .off && p.preview.image != nil && corner?.alphaComponent == 1 &&
                   cg?.width == 400 && cg?.height == 600, "intentional background \(i) remains in PNG and preview")
            if i == 0, let cg { _ = CollageRenderer.write(cgImage: cg, to: out.appendingPathComponent("festive.png"), format: .png) }
            p.transparent.performClick(nil)
            let clear = CollageRenderer.renderFinalCGImage(state: designed, scope: p.scope, targetSize: scaled)
            record(clear.map(NSBitmapImageRep.init(cgImage:))?.colorAt(x: 0, y: 0)?.alphaComponent == 0,
                   "explicit transparent switch removes background \(i)")
        }
        var absent = saved
        absent.background = .image(out.appendingPathComponent("missing.jpg"))
        ctrl.commitState(absent, actionName: "missing background")
        let missing = pagePNG()
        do {
            try missing.panel(NSObject(), validate: out)
            record(false, "accepted a missing backdrop")
        } catch { record(true, "missing backdrop blocks opaque output inside the save panel") }
        missing.transparent.performClick(nil)
        do {
            try missing.panel(NSObject(), validate: out)
            record(true, "switching off missing backdrop allows transparent export")
        } catch { record(false, "missing backdrop blocked transparent output") }
        for mode in [CollageMode.template, .strip] {
            var test = saved
            test.mode = mode
            let raw = CollageRenderer.canvasPixelSize(for: test)
            let target = CGSize(width: 320, height: (raw.height * 320 / raw.width).rounded())
            let image = CollageRenderer.renderFinalCGImage(state: test, scope: .transparentCanvas, targetSize: target)
            record(image?.width == 320 && image?.height == Int(target.height), "custom dimensions work in \(mode) mode")
        }
        ctrl.commitState(saved, actionName: "restore fixture")
    }
}
