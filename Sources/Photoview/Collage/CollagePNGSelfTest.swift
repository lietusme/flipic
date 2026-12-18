import AppKit
import ImageIO
import UniformTypeIdentifiers

extension CollageSelfTest {
    /// 2×3 只放五张，检查导出文件和剪贴板中的真实像素，而非预览背景色。
    @MainActor static func verifyPNG(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) async {
        let board = ctrl.imagePasteboard
        guard QuietTest.on, board.name != NSPasteboard.general.name, let window = ctrl.window, urls.count >= 6 else {
            check(false, "PNG: isolated pasteboard or fixtures missing"); return
        }
        let last = UserDefaults.standard.object(forKey: CollageDestinations.lastKey)
        defer { UserDefaults.standard.set(last, forKey: CollageDestinations.lastKey); board.clearContents() }
        let canvas = ctrl.canvasView
        UserDefaults.standard.removeObject(forKey: CollageCopyScale.key)
        check(CollageCopyScale.current == 1, "PNG: a fresh install copies at 1x by default")
        func record(_ pass: Bool, _ name: String) { check(pass, "PNG: " + name) }
        func wait(_ ready: () -> Bool) async -> Bool {
            let limit = Date().addingTimeInterval(8)
            while !ready(), Date() < limit { try? await Task.sleep(nanoseconds: 30_000_000) }
            return ready()
        }
        func bitmap(_ data: Data?, _ type: UTType) -> NSBitmapImageRep? {
            guard let data, let src = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetType(src) as String? == type.identifier,
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            return NSBitmapImageRep(cgImage: cg)
        }
        func pixel(_ image: NSBitmapImageRep?, _ x: Int, _ y: Int) -> NSColor? {
            guard let image, x >= 0, y >= 0, x < image.pixelsWide, y < image.pixelsHigh else { return nil }
            return image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
        }
        func isGroup(_ image: NSBitmapImageRep?) -> Bool {
            image?.pixelsWide == 1104 && image?.pixelsHigh == 2478 &&
            pixel(image, 860, 2100)?.alphaComponent == 0 && pixel(image, 552, 300)?.alphaComponent == 0 &&
            pixel(image, 200, 822)?.alphaComponent == 0 && pixel(image, 240, 2100)?.alphaComponent == 1 &&
            pixel(image, 850, 100)?.alphaComponent == 1
        }
        func key(_ mod: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mod,
                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                             context: nil, characters: mod == .control ? "\u{3}" : "c", charactersIgnoringModifiers: "c",
                             isARepeat: false, keyCode: 8)!
        }
        func menu(_ x: CGFloat, _ y: CGFloat) -> NSMenu? {
            let pt = canvasNormToWindowPt(CGPoint(x: x, y: y), canvas: canvas)
            let event = NSEvent.mouseEvent(with: .rightMouseDown, location: pt, modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, eventNumber: 22, clickCount: 1, pressure: 1)!
            return canvas.menu(for: event)
        }
        func activate(_ item: NSMenuItem?) -> Bool {
            guard let item, let action = item.action else { return false }
            return NSApp.sendAction(action, to: item.target, from: item)
        }
        func copied(_ type: NSPasteboard.PasteboardType = .png) async -> Data? {
            guard await wait({ board.types?.contains(type) == true }) else { return nil }
            return board.data(forType: type)
        }

        ctrl.present(photoURLs: Array(urls.prefix(5)))
        ctrl.switchMode(to: .freeform)
        var state = ctrl.state
        state.background = .solid("#FFFFFF")
        state.canvasPreset = .r2x3
        for i in state.freeformItems.indices {
            state.freeformItems[i].frame = CGRect(x: CGFloat(528 + (i % 2) * 564) / 2160,
                                                  y: CGFloat(381 + (i / 2) * 834) / 3240,
                                                  width: 540.0/2160, height: 810.0/3240)
        }
        ctrl.commitState(state, actionName: "PNG fixture")
        canvas.fitCanvasToWindow()
        window.makeFirstResponder(canvas)
        window.layoutIfNeeded()
        dispatchMouseDrag(in: ctrl, fromNorm: CGPoint(x: 0.12, y: 0.06), toNorm: CGPoint(x: 0.84, y: 0.94))
        record(ctrl.selectedIDs.count == 5, "marquee selects five photos")
        ctrl.groupSelectedItems()
        let group = ctrl.selectedFreeformItems()
        guard group.count == 5, let gid = group.first?.groupID else {
            record(false, "missing group"); return
        }
        let saved = ctrl.state, undoCount = ctrl.undoCount
        board.clearContents()
        window.sendEvent(key(.control))
        let clipboard = await copied()
        record(isGroup(bitmap(clipboard, .png)), "Ctrl+C PNG is 1104x2478 with transparent gaps and lower right")
        record(isGroup(bitmap(board.data(forType: .tiff), .tiff)), "native TIFF preserves the very same holes")
        try? clipboard?.write(to: out.appendingPathComponent("clipboard.png"))
        snapshotWindow(window, to: out.appendingPathComponent("png-editor.png"))
        board.clearContents()
        let handled = window.performKeyEquivalent(with: key(.command))
        let cmdData = await copied()
        record(handled && isGroup(bitmap(cmdData, .png)), "Cmd+C copies group only")
        func copyButton(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.action == #selector(CollageWindowController.copyCollageImage) { return button }
            for child in view.subviews {
                if let match = copyButton(child) { return match }
            }
            return nil
        }
        if let button = window.contentView.flatMap(copyButton) {
            board.clearContents()
            button.performClick(nil)
            let clicked = await copied()
            record(isGroup(bitmap(clicked, .png)), "toolbar copy uses selected group")
            board.clearContents()
            let ok = activate(button.menu?.item(withTitle: L10n.t("collage.png.canvas", "复制整张画布为透明 PNG")))
            let all = bitmap(await copied(), .png)
            record(ok && all?.pixelsWide == 2160 && all?.pixelsHigh == 3240 && pixel(all, 0, 0)?.alphaComponent == 0,
                   "toolbar menu can copy the entire transparent canvas even with a group selected")
        } else { record(false, "missing copy button") }
        let right = menu(0.62, 0.74)
        let export = right?.item(withTitle: L10n.t("collage.png.export", "导出选区为透明 PNG…"))
        record(export?.action != nil && ctrl.selectedIDs.count == 5, "right click empty cell keeps group export available")
        let jpg = right?.item(withTitle: L10n.t("collage.png.copyJPG", "复制选区为白底 JPG"))
        board.clearContents()
        record(activate(jpg), "invoke JPG menu")
        let jpgData = await copied(.init("public.jpeg"))
        let white = bitmap(jpgData, .jpeg)
        let corner = pixel(white, 840, 2080)
        record(white?.pixelsWide == 1104 && white?.pixelsHigh == 2478 && corner?.alphaComponent == 1 &&
               (corner?.redComponent ?? 0) > 0.98 && (corner?.greenComponent ?? 0) > 0.98 && (corner?.blueComponent ?? 0) > 0.98,
               "JPG selection has a white matte, no outer page")
        try? jpgData?.write(to: out.appendingPathComponent("selection.jpg"))
        ctrl.selectFreeformItems(ids: [])
        let png = menu(0.32, 0.2)?.item(withTitle: L10n.t("collage.png.copy", "复制选区为透明 PNG"))
        board.clearContents()
        record(activate(png), "invoke PNG menu on unselected group")
        let rightData = await copied()
        record(isGroup(bitmap(rightData, .png)), "right click selects all group members and copies transparency")

        let single = CollageExportPanel(selection: group, source: out, last: nil, controller: ctrl)
        record(single.usesSelection && single.formatPopup.isEnabled && single.panel.allowedContentTypes == [.png] &&
               single.panel.nameFieldStringValue.hasSuffix(".png") && single.transparent.state == .on &&
               single.transparent.isEnabled, "selection panel starts as transparent PNG with adjustable scope")
        func write(_ options: CollageExportPanel, _ file: String) async -> Data? {
            let dst = out.appendingPathComponent(file)
            UserDefaults.standard.removeObject(forKey: CollageDestinations.lastKey)
            ctrl.writeExport(to: dst, snapshot: saved, options: options)
            guard await wait({ CollageDestinations.last != nil }) else { return nil }
            return try? Data(contentsOf: dst)
        }
        let exported = await write(single, "selection.png")
        record(isGroup(bitmap(exported, .png)), "saved selection has no page, white cells or gaps")
        let whole = CollageExportPanel(selection: nil, source: out, last: nil, controller: ctrl)
        whole.addToBox.state = .off
        func setFormat(_ f: CollageRenderer.ExportFormat) {
            whole.formatPopup.selectItem(at: f.rawValue)
            _ = whole.formatPopup.sendAction(whole.formatPopup.action, to: whole.formatPopup.target)
        }
        record(whole.format == .jpeg && whole.transparent.isHidden && whole.panel.allowedContentTypes == [.jpeg],
               "JPEG still includes canvas background")
        setFormat(.png)
        record(whole.format == .png && !whole.transparent.isHidden && whole.transparent.state == .on &&
               whole.panel.allowedContentTypes == [.png] && whole.panel.nameFieldStringValue.hasSuffix(".png"),
               "page PNG defaults to transparent and updates file type")
        let full = bitmap(await write(whole, "canvas.png"), .png)
        record(full?.pixelsWide == 2160 && full?.pixelsHigh == 3240 && pixel(full, 0, 0)?.alphaComponent == 0 &&
               pixel(full, 1368, 2481)?.alphaComponent == 0 && pixel(full, 768, 2481)?.alphaComponent == 1,
               "whole PNG keeps 2160x3240 and placement, transparent margin and empty cell")
        whole.transparent.state = .off
        let filled = bitmap(await write(whole, "canvas-with-background.png"), .png)
        record(pixel(filled, 0, 0)?.alphaComponent == 1 && pixel(filled, 1368, 2481)?.redComponent == 1,
               "unchecked transparency preserves white paper")
        setFormat(.heic)
        record(whole.transparent.isHidden && whole.panel.allowedContentTypes == [.heic] &&
               whole.panel.nameFieldStringValue.hasSuffix(".heic"), "HEIC hides PNG control and updates suffix")
        record(ctrl.state == saved && ctrl.undoCount == undoCount && ctrl.selectedIDs == Set(group.map(\.id)),
               "all copy and export actions leave the page and history unchanged")

        if CommandLine.arguments.contains("--png-panels") {
            for selected in [true, false] {
                if selected { record(activate(export), "open native selection save sheet from context menu") }
                else { ctrl.exportCollage() }
                guard let settings = ctrl.activeExportPanel else { record(false, "no native save panel"); break }
                let panel = settings.panel
                let title = selected ? "group" : "page"
                try? await Task.sleep(nanoseconds: 450_000_000)
                record(!ctrl.handleWindowKeyEquivalent(key(.command)), "clipboard shortcut ignored during \(title) sheet")
                if !selected {
                    record(settings.usesSelection && settings.format == .png && settings.rangePicker.segmentCount == 2,
                           "toolbar export follows current group before switching to whole canvas")
                    settings.rangePicker.selectedSegment = 1
                    _ = settings.rangePicker.sendAction(settings.rangePicker.action, to: settings.rangePicker.target)
                    settings.addToBox.state = .off
                }
                panel.directoryURL = out
                try? await Task.sleep(nanoseconds: 350_000_000)
                let valid = panel.directoryURL?.resolvingSymlinksInPath().path == out.resolvingSymlinksInPath().path
                    && panel.nameFieldStringValue.hasSuffix(".png") && panel.allowedContentTypes == [.png]
                    && !settings.transparent.isHidden && settings.transparent.state == .on
                    && settings.formatPopup.isEnabled && settings.usesSelection == selected
                if let accessory = panel.accessoryView {
                    snapshotView(accessory, to: out.appendingPathComponent("preview-\(title).png"))
                }
                let expectedSize = selected ? CGSize(width: 1104, height: 2478) : CGSize(width: 2160, height: 3240)
                record(settings.output.size == expectedSize && settings.preview.image?.height == 360 &&
                       settings.preview.image?.width == (selected ? 160 : 240),
                       "preview, current scope and dimensions agree for \(title)")
                record(valid, "native \(title) sheet PNG controls and file type")
                // NSSavePanel 由系统进程管理，不允许直接调用 ok: 代替用户确认。
                let prior = CollageDestinations.last
                panel.cancel(nil)
                let closed = await wait { ctrl.activeExportPanel == nil && window.attachedSheet == nil }
                record(closed && CollageDestinations.last == prior, "cancel \(title) sheet leaves destination unchanged")
                if !closed { break }
                let image = bitmap(await write(settings, "sheet-\(title).png"), .png)
                record(selected ? isGroup(image) :
                    image?.pixelsWide == 2160 && image?.pixelsHigh == 3240 && pixel(image, 0, 0)?.alphaComponent == 0,
                    "write with native \(title) sheet settings")
            }
        }
        ctrl.selectFreeformItems(ids: [group[0].id], editingGroup: gid)
        board.clearContents()
        ctrl.copyCollageImage()
        let member = bitmap(await copied(), .png)
        record(member?.pixelsWide == 540 && member?.pixelsHigh == 810, "copy inside a group uses selected member")
        ctrl.selectFreeformItems(ids: [])
        board.clearContents()
        ctrl.copyCollageImage()
        let page = bitmap(await copied(), .png)
        record(page?.pixelsWide == 2160 && page?.pixelsHigh == 3240 && pixel(page, 0, 0)?.alphaComponent == 1,
               "no selection retains full-page copy with background")
        ctrl.beginNewCaption()
        record(window.firstResponder is NSTextView && !ctrl.handleWindowKeyEquivalent(key(.command))
               && !ctrl.handleWindowKeyEquivalent(key(.control)), "caption editor keeps native copy shortcuts")
        ctrl.inlineText?.discard()
        window.makeFirstResponder(canvas)
        verifyPNGGeometry(saved, group, urls[5], out)
        await verifyOutputFlow(ctrl, group, saved, out)
        await verifyAcceptance(ctrl, group, saved, out, bgPhoto: urls[5])
    }
}

private extension CollageSelfTest {
    static func verifyPNGGeometry(_ saved: CollageDocumentState, _ group: [CollageItem], _ other: URL, _ out: URL) {
        func image(_ state: CollageDocumentState, _ scope: CollageRenderer.OutputScope, _ scale: CGFloat = 1) -> NSBitmapImageRep? {
            CollageRenderer.renderFinalCGImage(state: state, highResScale: scale, scope: scope).map(NSBitmapImageRep.init(cgImage:))
        }
        func alpha(_ img: NSBitmapImageRep?, _ x: Int, _ y: Int) -> CGFloat {
            guard let img, x < img.pixelsWide, y < img.pixelsHigh else { return -1 }
            return img.colorAt(x: x, y: y)?.alphaComponent ?? -1
        }
        var withOther = saved
        let backgroundItem = CollageItem(url: other, frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        withOther.freeformItems.insert(backgroundItem, at: 0)
        withOther.background = .image(other)
        let large = image(withOther, .selection(group), 1.5)
        check(large?.pixelsWide == 1656 && large?.pixelsHigh == 3717 && alpha(large, 1280, 3200) == 0 &&
              alpha(large, 810, 1400) == 0, "PNG: 1.5x excludes underlying photo and image backdrop")
        check(alpha(image(withOther, .transparentCanvas, 0.25), 0, 0) == 1,
              "PNG: transparent page keeps deliberate full-bleed photo layer")
        let missing = out.appendingPathComponent("absent-\(UUID().uuidString).jpg")
        withOther.background = .image(missing)
        withOther.freeformItems[0].url = missing
        check(image(withOther, .selection(group), 0.25) != nil && image(withOther, .transparentCanvas, 0.25) == nil &&
              image(withOther, .selection([withOther.freeformItems[0]])) == nil,
              "PNG: only missing selected sources block a group export")
        withOther.freeformItems.removeFirst()
        check(image(withOther, .canvas, 0.25) == nil && image(withOther, .transparentCanvas, 0.25) != nil,
              "PNG: a missing backdrop is required only when included")

        var item = group[0]
        item.frame = CGRect(x: -0.4, y: -0.5, width: item.frame.width, height: item.frame.height)
        item.rotationDegrees = 30
        let rotated = image(saved, .selection([item]))
        check(rotated?.pixelsWide == 873 && rotated?.pixelsHigh == 971 && alpha(rotated, 0, 0) == 0 &&
              alpha(rotated, 430, 430) == 1, "PNG: rotated off-page image uses rotated bounds")
        item.rotationDegrees = 0
        item.cornerRadius = 72
        item.opacity = 0.5
        let translucent = image(saved, .selection([item]))
        check(alpha(translucent, 0, 0) == 0 && abs(alpha(translucent, 150, 150) - 0.5) < 0.01,
              "PNG: round corner and partial alpha survive")
        item.shadowEnabled = true
        let shadow = image(saved, .selection([item]))
        check((shadow?.pixelsWide ?? 0) > 540 && alpha(shadow, 350, 895) > 0 && alpha(shadow, 0, 0) == 0,
              "PNG: shadow kept beyond the frame")
        var placed = CollageItem(url: out.appendingPathComponent("selection.png"),
                                 frame: CGRect(x: 0, y: 0, width: 1104.0/2160, height: 2478.0/3240))
        placed.shadowEnabled = true
        let reimported = image(saved, .selection([placed]))
        check(alpha(reimported, 940, 2180) == 0 && alpha(reimported, 320, 2180) == 1,
              "PNG: reusing a transparent group with shadow never fills the empty cell")
        item.shadowEnabled = false
        item.textLayer = CollageTextLayer(text: "PNG", lineWidth: 280)
        item.url = missing
        let text = image(saved, .selection([item]))
        let ink = stride(from: 0, to: 810, by: 5).contains { y in
            stride(from: 0, to: 540, by: 5).contains { x in alpha(text, x, y) > 0 }
        }
        check(ink && alpha(text, 0, 0) == 0, "PNG: text draws without a photo or white background")
        var grid = saved
        grid.mode = .template
        grid.templateMarginH = 72
        grid.templateMarginV = 72
        check(alpha(image(grid, .transparentCanvas, 0.25), 0, 0) == 0, "PNG: transparent template margins")
        grid.mode = .strip
        grid.stripMarginH = 72
        grid.stripMarginV = 72
        check(alpha(image(grid, .transparentCanvas, 0.25), 0, 0) == 0, "PNG: transparent strip margins")
    }
}
