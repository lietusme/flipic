import AppKit

extension CollageSelfTest {
    /// 使用专用剪贴板、输出目录和可恢复的偏好项，不覆盖用户剪贴板。
    static func verifyEditingFeedback(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL,
                                      completion: @escaping () -> Void) {
        guard let window = ctrl.window, let view = window.contentView, urls.count >= 3 else {
            check(false, "Editing: missing test window or photos"); completion(); return
        }
        let defaults = UserDefaults.standard
        let keys = [CollagePalette.recentKey, CollagePalette.pinsKey, CollageDestinations.lastKey]
        let saved = keys.map { ($0, defaults.object(forKey: $0)) }
        keys.forEach { defaults.removeObject(forKey: $0) }

        ctrl.present(photoURLs: [urls[0]])
        ctrl.switchMode(to: .freeform)
        verifyClipboard(ctrl, urls, out)
        ctrl.present(photoURLs: Array(urls.prefix(2)))
        ctrl.switchMode(to: .freeform)
        check(selectBackgroundTab(L10n.t("collage.bgTab.solid", "纯色"), in: view), "Editing: solid palette reachable")
        for index in 0...7 { CollagePalette.remember(String(format: "#%06X", index)) }
        ctrl.chooseSolid("#abc")
        CollagePalette.remember("aabbcc", pin: true)
        ctrl.chooseSolid("#EDDCC1")
        ctrl.chooseSolid("#EEE5D6")
        let recent = CollagePalette.colors(CollagePalette.recentKey)
        check(recent.count == CollageColorLibrary.recentLimit && Array(recent.prefix(3)) == ["#EEE5D6", "#EDDCC1", "#AABBCC"]
              && CollagePalette.colors(CollagePalette.pinsKey) == ["#AABBCC"]
              && CollagePalette.normalized("GGGGGG") == nil, "Editing: normalize, deduplicate, limit recent and pin color")
        snapshotWindow(window, to: out.appendingPathComponent("edit-palette.png"))
        CollagePalette.remember("#abc", pin: true)
        check(CollagePalette.colors(CollagePalette.pinsKey).isEmpty, "Editing: unpin a color")

        let original = ctrl.state
        let photo = original.freeformItems[0]
        let before = try? Data(contentsOf: photo.url)
        ctrl.selectFreeformItems(ids: [photo.id])
        let count = ctrl.undoCount
        ctrl.setItemEffects(ids: [photo.id], opacity: 0.7, commit: false)
        ctrl.setItemEffects(ids: [photo.id], opacity: 0.45)
        check(ctrl.undoCount == count + 1, "Editing: continuous opacity uses one undo")
        ctrl.performUndo()
        check(ctrl.state == original, "Editing: opacity undo restores all modes")
        ctrl.performRedo()
        ctrl.setItemEffects(ids: [photo.id], monochrome: true)
        check(ctrl.state.freeformItems[0].opacity == 0.45 && ctrl.state.freeformItems[0].monochrome == true
              && ctrl.state.freeformItems[1] == original.freeformItems[1], "Editing: effects affect selected photo only")
        verifyEffectPixels(photo, out)
        let caption = CollageTextLayer(text: "留影纪念\nDECEMBER   2026", fontSize: 110,
                                      colorHex: "#182C45", paragraphSpacing: 28, firstLineIndent: 48)
        ctrl.applyTextLayer(CollageTextLayer(text: "Title"))
        let textID = ctrl.state.freeformItems.last!.id
        ctrl.applyTextLayer(caption, replacing: textID)
        ctrl.setItemEffects(ids: [textID], opacity: 0.85)
        check(ctrl.state.freeformItems.last?.textLayer == caption && ctrl.state.photoSlots.count == 2
              && CollageRenderer.missingSourceURLs(in: ctrl.state).isEmpty, "Editing: editable text with no fake photo or missing source")
        ctrl.switchMode(to: .strip)
        check(ctrl.state.stripItems.count == 2 && ctrl.state.stripItems[0].monochrome == true
              && ctrl.state.stripItems[0].opacity == 0.45, "Editing: effects persist on mode change, no caption in strip")
        ctrl.switchMode(to: .freeform)
        ctrl.selectFreeformItems(ids: [textID])
        let rendered = CollageRenderer.renderFinalCGImage(state: ctrl.state)
        check(rendered.map { CollageRenderer.write(cgImage: $0, to: out.appendingPathComponent("edit-export.jpg"), format: .jpeg) } == true
              && before != nil && before == (try? Data(contentsOf: photo.url)), "Editing: caption and photo export leaves original intact")
        var textOnly = CollageDocumentState()
        textOnly.mode = .freeform
        textOnly.background = .solid("#FFFFFF")
        textOnly.freeformItems = ctrl.state.freeformItems.filter { $0.textLayer != nil }
        if let layer = textOnly.freeformItems.first, let rendered = CollageRenderer.renderFinalCGImage(state: textOnly) {
            let stats = sampleRegionStdDev(in: rendered, normRect: layer.frame)
            check(stats.stdDev > 10, "Editing: actual text ink in export (stdDev=\(Int(stats.stdDev)))")
        } else { check(false, "Editing: text-only export failed") }

        let project = out.appendingPathComponent("Project", isDirectory: true)
        let folder = project.appendingPathComponent("Selected RAW", isDirectory: true)
        let sub = folder.appendingPathComponent("Prints", isDirectory: true)
        let sibling = project.appendingPathComponent("Prints", isDirectory: true)
        let retouched = project.appendingPathComponent("Retouched", isDirectory: true)
        for dir in [sub, sibling, retouched, project.appendingPathComponent(".Hidden"),
                    project.appendingPathComponent("Ignore.app"), sub.appendingPathComponent("Nested")] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try? Data().write(to: folder.appendingPathComponent("ignore.txt"))
        try? Data().write(to: project.appendingPathComponent("ignore.cr3"))
        CollageDestinations.remember(out.appendingPathComponent("edit-export.jpg"))
        let panel = NSSavePanel()
        let jump = ctrl.makeDestinationPicker(panel, source: folder, last: CollageDestinations.last)
        let repeated = ctrl.makeDestinationPicker(panel, source: folder, last: sibling)
        guard let editor = ctrl.inlineText else { check(false, "Editing: missing inline inspector"); completion(); return }
        check(editor.value() == caption, "Editing: reopening editor preserves type settings")
        editor.input.string = "   "
        check(editor.value() == nil, "Editing: whitespace is not a caption")
        editor.input.string = caption.text
        // 驱动真实画布第一次绘制并等待异步灰度预览，不能用原色占位图通过验收。
        let deadline = Date().addingTimeInterval(6)
        func checkPreview() {
            window.displayIfNeeded()
            if let preview = CollageRenderer.cachedPreview(for: ctrl.state.freeformItems[0]) {
                let pixel = NSBitmapImageRep(cgImage: preview).colorAt(x: preview.width / 4, y: preview.height / 4)?.usingColorSpace(.sRGB)
                check(pixel.map { abs($0.redComponent - $0.greenComponent) < 0.02 && abs($0.redComponent - $0.blueComponent) < 0.02 } == true,
                      "Editing: actual preview is monochrome after async loading")
            } else if Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: checkPreview)
                return
            } else { check(false, "Editing: monochrome preview timed out") }
            snapshotWindow(window, to: out.appendingPathComponent("edit-caption.png"))
            ctrl.canvasEditText(textID)
            let count = ctrl.undoCount
            editor.input.string = "春日 · 2026"
            editor.input.didChangeText()
            editor.size.integerValue = 112
            editor.align.selectedSegment = 2
            editor.color.color = CollageColorHex.color("#AF372D")
            editor.update()
            check(ctrl.state.freeformItems.last?.textLayer?.text == "春日 · 2026" &&
                  ctrl.state.freeformItems.last?.textLayer?.fontSize == 112 &&
                  ctrl.state.freeformItems.last?.textLayer?.alignment == 2 &&
                  ctrl.state.freeformItems.last?.textLayer?.colorHex == "#AF372D" &&
                  ctrl.undoCount == count + 1 && ctrl.canvasView.state == ctrl.state,
                  "Editing: live typing, size, color and alignment update in one undo \(String(describing: ctrl.state.freeformItems.last?.textLayer)) undo=\(ctrl.undoCount)/\(count)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.40) {
                snapshotWindow(window, to: out.appendingPathComponent("edit-live.png"))
                check(window.attachedSheet == nil && editor.window === window,
                      "Editing: actual inline text inspector presented without a sheet")
                editor.discard()
                check(ctrl.state.freeformItems.last?.textLayer == caption && ctrl.undoCount == count,
                      "Editing: cancel restores text and layout")
                let shortcuts = jump.itemArray.compactMap { ($0.representedObject as? URL)?.path }
                check(shortcuts == [folder, out, sibling, retouched, sub].map(\.path),
                      "Editing: ordered source, last, sibling and child folders excluding hidden, package, nested and files")
                check(repeated.itemArray.compactMap { ($0.representedObject as? URL)?.path } == [folder, sibling, retouched, sub].map(\.path),
                      "Editing: previous export folder is listed only once even when it is a sibling")
                for destination in [sibling, sub, folder, out, retouched] {
                    guard let i = jump.itemArray.firstIndex(where: { ($0.representedObject as? URL)?.path == destination.path }) else {
                        check(false, "Editing: missing folder \(destination.lastPathComponent)")
                        continue
                    }
                    jump.menu?.performActionForItem(at: i)
                    check(panel.directoryURL?.resolvingSymlinksInPath().path == destination.resolvingSymlinksInPath().path
                        && jump.itemArray[i].toolTip == destination.path && CollageDestinations.last?.path == out.path,
                          "Editing: jump to \(destination.lastPathComponent) with full path, last export unchanged")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                    check(window.attachedSheet == nil, "Editing: inline editor leaves window usable")
                    ctrl.selectFreeformItems(ids: [photo.id, textID])
                    if let group = ctrl.saveSelectionToOutputBox(synchronous: true)?.reusableGroup,
                       let data = try? JSONEncoder().encode(group),
                       let decoded = try? JSONDecoder().decode(CollageReusableGroupPayload.self, from: data),
                       let gid = ctrl.unpackReusableGroup(decoded) {
                        let items = ctrl.state.freeformItems.filter { $0.groupID == gid }
                        check(items.count == 2 && items.contains { $0.textLayer == caption && $0.opacity == 0.85 }
                            && items.contains { $0.monochrome == true && $0.opacity == 0.45 } && ctrl.state.photoSlots.count == 3,
                              "Editing: output box roundtrip keeps editable text and photo effects")
                        let slot = items.first { $0.textLayer == nil }?.sourceSlotID
                        ctrl.switchMode(to: .strip)
                        check(ctrl.state.stripItems.contains { $0.sourceSlotID == slot && $0.monochrome == true && $0.opacity == 0.45 },
                              "Editing: reused photo effects in newly created strip slot")
                    } else { check(false, "Editing: reusable mixed group failed") }
                    for (key, value) in saved { defaults.set(value, forKey: key) }
                    verifyOpening(ctrl, urls, completion: completion)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: checkPreview)
    }

    private static func verifyClipboard(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let folder = out.appendingPathComponent("Pasted")
        let start = ctrl.state
        board.writeObjects([urls[1] as NSURL, urls[2] as NSURL])
        let files = ctrl.pasteImages(from: board, directory: folder)
        check(files && ctrl.state.freeformItems.count == 3, "Editing: paste two Finder file URLs")
        ctrl.performUndo()
        check(ctrl.state == start, "Editing: one undo removes both pasted photos")
        for modifier in [NSEvent.ModifierFlags.command, .control] {
            guard let window = ctrl.window, let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifier,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: modifier == .command ? "v" : "\u{16}", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)
            else { check(false, "Editing: paste key fixture"); continue }
            let handled = ctrl.handleWindowKeyEquivalent(event, pasteboard: board)
            check(handled && ctrl.state.freeformItems.count == 3, "Editing: paste shortcut \(modifier == .control ? "Ctrl" : "Cmd")+V")
            if ctrl.state != start { ctrl.performUndo() }
        }
        guard let image = CollageRenderer.loadCGImage(url: urls[0], maxPixel: 256, useCache: false) else {
            check(false, "Editing: clipboard fixture unavailable"); return
        }
        let rep = NSBitmapImageRep(cgImage: image)
        let types: [(NSPasteboard.PasteboardType, NSBitmapImageRep.FileType)] = [(.png,.png), (.tiff,.tiff), (.init("public.jpeg"),.jpeg)]
        for (type, fmt) in types {
            board.clearContents()
            board.setData(rep.representation(using: fmt, properties: [:]), forType: type)
            let count = ctrl.state.freeformItems.count
            let accepted = ctrl.pasteImages(from: board, directory: folder)
            let url = ctrl.state.freeformItems.last!.url
            let again = try? CollagePaste.images(from: board, directory: folder)
            check(accepted && ctrl.state.freeformItems.count == count + 1 && again == [url]
                  && FileManager.default.fileExists(atPath: url.path), "Editing: persistent deduplicated \(type.rawValue)")
        }
        // 用 4×4 测试色块验证浏览器给出的 WebP 字节，而非将 PNG 改名。
        let base64 = "UklGRkAAAABXRUJQVlA4IDQAAADQAQCdASoEAAQAAgA0JagCdLoAAwY4gAD+8hb9P5mJOMg//J481Ce11GndgPoxd1xjswAA"
        let webp = Data(base64Encoded: base64)!
        let beforeWeb = ctrl.state
        board.clearContents()
        board.setString("<img src='https://example.invalid/remote.jpg'>", forType: .html)
        board.setData(webp, forType: .init("image/webp"))
        let accepted = ctrl.pasteImages(from: board, directory: folder)
        let local = ctrl.state.freeformItems.last!.url
        let decoded = CollageRenderer.loadCGImage(url: local, maxPixel: 10, useCache: false)
        check(accepted && local.pathExtension == "webp" && (try? Data(contentsOf: local)) == webp
              && decoded?.width == 4 && decoded?.height == 4, "Editing: mixed web clipboard imports genuine WebP bytes")
        ctrl.performUndo()
        check(ctrl.state == beforeWeb, "Editing: undo web paste restores canvas")
        board.clearContents()
        board.setString("<img src=\"data:image/webp;base64,\(base64)\">", forType: .html)
        check((try? CollagePaste.images(from: board, directory: folder)) == [local],
              "Editing: self-contained HTML image reuses matching file")
        let pasted = ctrl.state
        board.clearContents()
        board.setData(Data("invalid".utf8), forType: .png)
        board.setString("<img src='https://example.invalid/image.jpg'>", forType: .html)
        check(!ctrl.pasteImages(from: board, directory: folder) && ctrl.state == pasted,
              "Editing: invalid data and remote-only HTML leave state unchanged")
        board.clearContents()
        board.setString("https://example.invalid/image.png", forType: .string)
        check(!ctrl.pasteImages(from: board, directory: folder) && ctrl.state == pasted, "Editing: plain URL rejected without mutation")
        check(CollageRenderer.renderFinalCGImage(state: pasted) != nil, "Editing: pasted bitmaps export")
    }

    private static func verifyEffectPixels(_ photo: CollageItem, _ out: URL) {
        var doc = CollageDocumentState()
        doc.mode = .freeform
        doc.background = .solid("#FFFFFF")
        var item = photo
        item.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        item.monochrome = true
        func color(_ opacity: CGFloat) -> NSColor? {
            item.opacity = opacity
            doc.freeformItems = [item]
            guard let image = CollageRenderer.renderFinalCGImage(state: doc) else { return nil }
            return NSBitmapImageRep(cgImage: image).colorAt(x: image.width / 4, y: image.height / 4)?.usingColorSpace(.sRGB)
        }
        if let gray = color(1), let half = color(0.5), let white = color(0) {
            check(abs(gray.redComponent - gray.greenComponent) < 0.02 && abs(gray.redComponent - gray.blueComponent) < 0.02
                  && abs(half.redComponent - (1 + gray.redComponent) / 2) < 0.025 && white.redComponent > 0.98,
                  "Editing: grayscale and 0/50/100 percent blending match exported pixels")
        } else { check(false, "Editing: opacity pixel sampling failed") }
    }

    private static func verifyOpening(_ ctrl: CollageWindowController, _ urls: [URL], completion: @escaping () -> Void) {
        CollageWindowController.open(photoURLs: urls)
        check(ctrl.isOpening && ctrl.window?.isVisible == true, "Opening: visible before metadata finishes")
        CollageWindowController.open(photoURLs: [urls[2]])
        let deadline = Date().addingTimeInterval(8)
        func finish() {
            if ctrl.isOpening && Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: finish)
                return
            }
            check(!ctrl.isOpening && ctrl.photoBoxURLs == [urls[2]] && ctrl.state.photoSlots.map(\.url) == [urls[2]],
                  "Opening: most recent selection wins")
            CollageWindowController.open(photoURLs: urls)
            ctrl.window?.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                check(!ctrl.isOpening && ctrl.window?.isVisible == false && ctrl.photoBoxURLs == [urls[2]],
                      "Opening: closing cancels pending load")
                completion()
            }
        }
        finish()
    }
}
