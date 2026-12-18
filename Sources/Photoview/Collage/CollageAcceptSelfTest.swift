import AppKit
import ImageIO
import UniformTypeIdentifiers

/// 验收专用：只在 --collage-accept 时运行。独立于功能自测，直接读文件像素、截真实保存面板和工具栏。
extension CollageSelfTest {
    @MainActor static func verifyAcceptance(_ ctrl: CollageWindowController, _ group: [CollageItem],
                                            _ saved: CollageDocumentState, _ out: URL, bgPhoto: URL) async {
        guard CommandLine.arguments.contains("--collage-accept"), let window = ctrl.window,
              let root = window.contentView else { return }
        let acc = out.appendingPathComponent("accept", isDirectory: true)
        try? FileManager.default.createDirectory(at: acc, withIntermediateDirectories: true)
        var notes: [String] = []
        func record(_ pass: Bool, _ text: String) {
            check(pass, "Accept: " + text)
            notes.append((pass ? "PASS " : "FAIL ") + text)
        }
        func info(_ text: String) { notes.append("INFO " + text) }
        func ready(_ seconds: Double = 8, _ cond: () -> Bool) async -> Bool {
            let limit = Date().addingTimeInterval(seconds)
            while !cond(), Date() < limit { try? await Task.sleep(nanoseconds: 30_000_000) }
            return cond()
        }
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        func button(_ action: Selector) -> NSButton? {
            all(root).compactMap { $0 as? NSButton }.first { $0.action == action }
        }
        func bitmap(_ url: URL) -> NSBitmapImageRep? {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            return NSBitmapImageRep(cgImage: cg)
        }
        func bitmap(_ data: Data?) -> NSBitmapImageRep? {
            guard let data, let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            return NSBitmapImageRep(cgImage: cg)
        }
        func px(_ rep: NSBitmapImageRep?, _ x: Int, _ y: Int) -> NSColor? {
            guard let rep, x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh else { return nil }
            return rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)
        }
        func rgba(_ c: NSColor?) -> String {
            guard let c else { return "nil" }
            return String(format: "%.0f,%.0f,%.0f,a%.0f", c.redComponent * 255, c.greenComponent * 255,
                          c.blueComponent * 255, c.alphaComponent * 255)
        }
        let generalChange = NSPasteboard.general.changeCount
        let generalTypes = (NSPasteboard.general.types ?? []).map(\.rawValue)
        let generalString = NSPasteboard.general.string(forType: .string)
        let ids = Set(group.map(\.id))
        let startState = ctrl.state
        let page = CollageRenderer.canvasPixelSize(for: saved)
        info("canvas \(Int(page.width))x\(Int(page.height)), group \(group.count), general pasteboard changeCount \(generalChange)")

        // ---------- 2. 真实工具栏：三种宽度 x 有无选区 ----------
        let initialFrame = window.frame
        let widths: [CGFloat] = [window.minSize.width, initialFrame.width, 1800]
        for width in widths {
            for selected in [false, true] {
                window.setFrame(NSRect(origin: initialFrame.origin, size: NSSize(width: width, height: initialFrame.height)), display: false)
                ctrl.selectFreeformItems(ids: selected ? ids : [])
                window.layoutIfNeeded()
                guard let copy = button(#selector(CollageWindowController.copyCollageImage)),
                      let bar = copy.superview,
                      let export = button(#selector(CollageWindowController.exportCollage)),
                      let box = button(#selector(CollageWindowController.saveToOutputBox)) else {
                    record(false, "toolbar controls found at width \(Int(width))"); continue
                }
                bar.layoutSubtreeIfNeeded()
                let tag = "\(Int(width))-\(selected ? "sel" : "none")"
                snapshotView(bar, to: acc.appendingPathComponent("toolbar-\(tag).png"))
                let controls = bar.subviews.filter { !$0.isHidden && $0.frame.width > 2 }
                var clipped: [String] = []
                for v in controls {
                    let natural = v.intrinsicContentSize.width
                    if natural > 0, natural > v.frame.width + 1.5 {
                        clipped.append("\(type(of: v)) \((v as? NSButton)?.title ?? "") natural \(Int(natural)) > frame \(Int(v.frame.width))")
                    }
                    let barFrame = bar.bounds
                    if v.frame.minX < barFrame.minX - 1 || v.frame.maxX > barFrame.maxX + 1 { clipped.append("outside bar: \(type(of: v)) \(v.frame)") }
                }
                let ordered = controls.filter { $0 is NSControl }.sorted { $0.frame.minX < $1.frame.minX }
                for (a, b) in zip(ordered, ordered.dropFirst()) where a.frame.maxX > b.frame.minX + 1 {
                    clipped.append("overlap \(type(of: a))/\(type(of: b))")
                }
                record(clipped.isEmpty, "toolbar \(tag): no clipped or overlapping control \(clipped.joined(separator: "; "))")
                info("toolbar \(tag): copy title=\(copy.title) tip=\(copy.toolTip ?? "-") ax=\(copy.accessibilityLabel() ?? "-") | box title=\(box.title) tip=\(box.toolTip ?? "-") ax=\(box.accessibilityLabel() ?? "-") | export title=\(export.attributedTitle.string.trimmingCharacters(in: .whitespaces)) ax=\(export.accessibilityLabel() ?? "-") tip=\(export.toolTip ?? "-")")
                let exportTitle = export.attributedTitle.string
                let wantExport = selected ? L10n.t("collage.flow.exportSel", "导出选区…") : L10n.t("collage.flow.exportPage", "导出整页…")
                let wantCopy = selected ? L10n.t("collage.png.copy", "复制选区为透明 PNG") : L10n.t("collage.png.withBackground", "复制整张画布（含背景）")
                record(exportTitle.contains(wantExport) && copy.toolTip == wantCopy && copy.accessibilityLabel() == wantCopy,
                       "toolbar \(tag): export label, copy tooltip and accessibility name name the target")
            }
        }
        window.setFrame(initialFrame, display: false)
        ctrl.selectFreeformItems(ids: [])

        // ---------- 1. 真实保存面板：选区 <-> 整张画布，PNG <-> JPG <-> HEIC ----------
        func checkFit(_ s: CollageExportPanel, _ label: String) {
            guard let accessory = s.panel.accessoryView, let content = s.panel.contentView else { record(false, "\(label): accessory exists"); return }
            accessory.layoutSubtreeIfNeeded()
            var problems: [String] = []
            for v in all(accessory) where v !== accessory && !v.isHidden && v.frame.width > 1 {
                let r = accessory.convert(v.bounds, from: v)
                if r.minX < -0.5 || r.maxX > accessory.bounds.width + 0.5 || r.minY < -0.5 || r.maxY > accessory.bounds.height + 0.5 {
                    problems.append("\(type(of: v)) outside \(r)")
                }
                if v is NSButton || v is NSTextField || v is NSSegmentedControl, !(v is NSImageView) {
                    let natural = v.intrinsicContentSize.width
                    if natural > 0, natural > v.frame.width + 1.5 { problems.append("\(type(of: v)) \(natural) > \(v.frame.width)") }
                }
            }
            if accessory.frame.width > content.frame.width + 0.5 { problems.append("accessory wider than panel") }
            record(problems.isEmpty, "\(label): accessory fits, no clipped text \(problems.joined(separator: "; "))")
        }
        func state(_ s: CollageExportPanel) -> String {
            "scope=\(s.usesSelection ? "selection" : "page") format=\(s.format) size=\(Int(s.output.size.width))x\(Int(s.output.size.height)) dims='\(s.dimensions.stringValue)' transparentHidden=\(s.transparent.isHidden) transparent=\(s.transparent.state == .on) name=\(s.panel.nameFieldStringValue) previewAspect=\(s.preview.image.map { String(format: "%.3f", Double($0.width) / Double($0.height)) } ?? "nil")"
        }
        func drive(_ s: CollageExportPanel, tag: String, range: Int?, format: Int?) async {
            let nameBefore = s.panel.nameFieldStringValue
            if let range { s.rangePicker.selectedSegment = range; _ = s.rangePicker.sendAction(s.rangePicker.action, to: s.rangePicker.target) }
            if let format { s.formatPopup.selectItem(at: format); _ = s.formatPopup.sendAction(s.formatPopup.action, to: s.formatPopup.target) }
            info("name trace \(tag): before '\(nameBefore)' immediately-after '\(s.panel.nameFieldStringValue)'")
            let png = s.format == .png
            let hasPreview = await ready(4) { s.preview.image != nil }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if let accessory = s.panel.accessoryView { snapshotView(accessory, to: acc.appendingPathComponent("panel-\(tag).png")) }
            try? await Task.sleep(nanoseconds: 900_000_000)
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l", String(s.panel.windowNumber), acc.appendingPathComponent("sheet-\(tag).png").path]
            try? capture.run(); capture.waitUntilExit()
            checkFit(s, "panel \(tag)")
            let size = s.output.size
            let aspectOK = s.preview.image.map { abs(Double($0.width) / Double($0.height) - Double(size.width / size.height)) < 0.02 } ?? false
            record(hasPreview && aspectOK && s.dimensions.stringValue.hasPrefix("\(Int(size.width)) × \(Int(size.height))"),
                   "panel \(tag): preview and size label match output size")
            record(s.transparent.isHidden == !png && (s.panel.nameFieldStringValue.hasSuffix("." + s.format.fileExtension) || (s.format == .jpeg && s.panel.nameFieldStringValue.hasSuffix(".jpeg"))),
                   "panel \(tag): transparent toggle \(png ? "shown" : "hidden") and suffix follows format")
            info("panel \(tag): " + state(s) + " panel.url=\(s.panel.url?.lastPathComponent ?? "nil")")
        }
        func openPanel(selected: Bool) async -> CollageExportPanel? {
            ctrl.selectFreeformItems(ids: selected ? ids : [])
            ctrl.exportCollage()
            guard await ready(4, { ctrl.activeExportPanel != nil && window.attachedSheet != nil }) else { return nil }
            return ctrl.activeExportPanel
        }
        func close(_ s: CollageExportPanel, _ tag: String) async {
            let prior = CollageDestinations.last
            s.panel.cancel(nil)
            let closed = await ready(4) { ctrl.activeExportPanel == nil && window.attachedSheet == nil }
            record(closed && CollageDestinations.last == prior && ctrl.state == startState, "cancel \(tag): sheet closed, destination and document unchanged")
        }
        if let s = await openPanel(selected: true) {
            record(s.usesSelection && s.rangePicker.segmentCount == 2 && s.format == .png && s.transparent.state == .on,
                   "top export with selection opens on 选区 / PNG / transparent")
            await drive(s, tag: "sel-png", range: nil, format: nil)
            await drive(s, tag: "sel-jpg", range: nil, format: 0)
            await drive(s, tag: "sel-heic", range: nil, format: 2)
            await drive(s, tag: "page-heic", range: 1, format: nil)
            await drive(s, tag: "page-jpg", range: nil, format: 0)
            await drive(s, tag: "page-png", range: nil, format: 1)
            await drive(s, tag: "sel-png-again", range: 0, format: nil)
            record(s.output.size == CGSize(width: 1104, height: 2478) && s.transparent.state == .on, "switching back to 选区 restores 1104x2478 and transparent")
            await close(s, "selection sheet")
        } else { record(false, "selection save sheet opened") }
        if let s = await openPanel(selected: false) {
            record(!s.usesSelection && s.rangePicker.segmentCount == 1 && s.format == .jpeg, "top export without selection: page only, JPG default")
            await drive(s, tag: "none-jpg", range: nil, format: nil)
            await drive(s, tag: "none-png", range: nil, format: 1)
            await close(s, "page sheet")
        } else { record(false, "page save sheet opened") }

        // ---------- 3. 背景矩阵 ----------
        let target = acc.appendingPathComponent("matrix", isDirectory: true)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        func export(_ s: CollageExportPanel, _ name: String) async -> NSBitmapImageRep? {
            let file = target.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: file)
            s.addToBox.state = .off
            ctrl.writeExport(to: file, snapshot: ctrl.state, options: s)
            _ = await ready(10) { FileManager.default.fileExists(atPath: file.path) }
            try? await Task.sleep(nanoseconds: 300_000_000)
            return bitmap(file)
        }
        func inner(_ rep: NSBitmapImageRep?, _ item: CollageItem, _ size: CGSize, offset: Int = 6) -> NSColor? {
            px(rep, Int(item.frame.minX * size.width) + offset, Int(item.frame.minY * size.height) + offset)
        }
        func closeTo(_ a: NSColor?, _ b: NSColor?, _ tol: CGFloat = 0.06) -> Bool {
            guard let a, let b else { return false }
            return abs(a.redComponent - b.redComponent) < tol && abs(a.greenComponent - b.greenComponent) < tol
                && abs(a.blueComponent - b.blueComponent) < tol && abs(a.alphaComponent - b.alphaComponent) < tol
        }
        let cases: [(String, (inout CollageDocumentState) -> Void, Bool)] = [
            ("a-white", { _ in }, true),
            ("b-festive", { $0.background = .paper(.brocadeXi) }, false),
            ("c-library", { $0.background = .image(bgPhoto) }, false),
            ("d-layer", {
                $0.freeformItems.insert(CollageItem(url: bgPhoto, frame: CGRect(x: 0, y: 0, width: 1, height: 1)), at: 0)
            }, true)
        ]
        let layerCount = saved.freeformItems.count
        var libraryCell: NSColor?
        for (name, mutate, expectClear) in cases {
            var design = saved
            mutate(&design)
            ctrl.commitState(design, actionName: "accept " + name)
            ctrl.selectFreeformItems(ids: [])
            let before = ctrl.state
            let size = CollageRenderer.canvasPixelSize(for: ctrl.state)
            let s = CollageExportPanel(selection: nil, source: out, last: nil, controller: ctrl)
            s.formatPopup.selectItem(at: 1)
            _ = s.formatPopup.sendAction(s.formatPopup.action, to: s.formatPopup.target)
            _ = await ready(5) { s.preview.image != nil }
            let defaultClear = s.transparent.state == .on
            record(defaultClear == expectClear, "matrix \(name): whole-canvas PNG default transparent=\(defaultClear) (expected \(expectClear))")
            let file = await export(s, "\(name)-page.png")
            let rep = file
            let corner = px(rep, 0, 0)
            let gapRB = px(rep, 1368, 2481)
            let white = inner(rep, group[0], size)
            info("matrix \(name): file \(rep?.pixelsWide ?? 0)x\(rep?.pixelsHigh ?? 0) corner \(rgba(corner)) emptyCell \(rgba(gapRB)) photoInnerWhite \(rgba(white)) layers \(ctrl.state.freeformItems.count)")
            record(rep?.pixelsWide == Int(size.width) && rep?.pixelsHigh == Int(size.height), "matrix \(name): file size equals canvas")
            record(white?.alphaComponent == 1 && (white?.redComponent ?? 0) > 0.97 && (white?.greenComponent ?? 0) > 0.97 && (white?.blueComponent ?? 0) > 0.97,
                   "matrix \(name): white inside photo untouched and opaque")
            if expectClear && name == "a-white" {
                record(corner?.alphaComponent == 0 && gapRB?.alphaComponent == 0, "matrix a: margin and empty cell alpha 0")
            }
            if name == "b-festive" || name == "c-library" {
                record(corner?.alphaComponent == 1, "matrix \(name): intentional background kept (corner opaque)")
            }
            if name == "c-library" || name == "d-layer" {
                record(gapRB?.alphaComponent == 1 && (gapRB?.redComponent ?? 0) > 0.1, "matrix \(name): empty cell shows the photo (opaque) in default export")
                if name == "c-library" { libraryCell = gapRB }
                else { record(closeTo(libraryCell, gapRB, 0.03), "matrix d: layer pixels equal the library background pixels at the empty cell") }
            }
            if name == "d-layer" {
                record(corner?.alphaComponent == 1,
                       "matrix d: full-bleed photo layer kept by default transparent export, not treated as background")
                record(ctrl.state.freeformItems.count == layerCount + 1 && ctrl.state == before, "matrix d: layer still in document after export")
            }
            // 预览与文件逐点一致（预览是缩略渲染，容差放宽）
            if let preview = s.preview.image, let rep {
                let pr = NSBitmapImageRep(cgImage: preview)
                try? pr.representation(using: .png, properties: [:])?.write(to: target.appendingPathComponent("\(name)-preview.png"))
                var worst: CGFloat = 0
                func avg(_ r: NSBitmapImageRep, _ fx: CGFloat, _ fy: CGFloat) -> NSColor? {
                    let cx = Int(fx * CGFloat(r.pixelsWide)), cy = Int(fy * CGFloat(r.pixelsHigh))
                    let k = max(1, r.pixelsWide / 60)
                    var sum: [CGFloat] = [0, 0, 0, 0], n: CGFloat = 0
                    for dx in stride(from: -k, through: k, by: max(1, k / 3)) { for dy in stride(from: -k, through: k, by: max(1, k / 3)) {
                        if let c = px(r, cx + dx, cy + dy) { sum[0] += c.redComponent; sum[1] += c.greenComponent; sum[2] += c.blueComponent; sum[3] += c.alphaComponent; n += 1 }
                    } }
                    return n > 0 ? NSColor(deviceRed: sum[0] / n, green: sum[1] / n, blue: sum[2] / n, alpha: sum[3] / n) : nil
                }
                for (fx, fy) in [(0.02, 0.02), (0.5, 0.5), (0.8, 0.8), (0.97, 0.97), (0.5, 0.02), (0.02, 0.9), (0.52, 0.31)] as [(CGFloat, CGFloat)] {
                    let a = avg(rep, fx, fy)
                    let b = avg(pr, fx, fy)
                    if let a, let b {
                        worst = max(worst, abs(a.alphaComponent - b.alphaComponent))
                        if a.alphaComponent > 0.99 && b.alphaComponent > 0.99 {
                            worst = max(worst, abs(a.redComponent - b.redComponent), abs(a.greenComponent - b.greenComponent), abs(a.blueComponent - b.blueComponent))
                        }
                    } else { worst = 1 }
                }
                record(worst < (name == "b-festive" ? 0.2 : 0.12), "matrix \(name): preview matches exported file at sample points (max diff \(String(format: "%.3f", worst)))")
            } else { record(false, "matrix \(name): preview available") }
            // 选区导出默认透明
            ctrl.selectFreeformItems(ids: ids)
            let sel = CollageExportPanel(selection: ctrl.selectedFreeformItems(), source: out, last: nil, controller: ctrl)
            let selRep = await export(sel, "\(name)-selection.png")
            record(sel.transparent.state == .on && selRep?.pixelsWide == 1104 && selRep?.pixelsHigh == 2478 &&
                   px(selRep, 552, 300)?.alphaComponent == 0 && px(selRep, 200, 822)?.alphaComponent == 0 && px(selRep, 860, 2100)?.alphaComponent == 0,
                   "matrix \(name): selection export transparent by default (gap alpha 0, 1104x2478)")
            ctrl.selectFreeformItems(ids: [])
        }
        ctrl.commitState(saved, actionName: "accept restore")

        // ---------- 4. 复制 ----------
        let board = ctrl.imagePasteboard
        record(board.name != NSPasteboard.general.name, "copy tests use an isolated pasteboard")
        func commandC() -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                             windowNumber: window.windowNumber, context: nil, characters: "c",
                             charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8)!
        }
        func toast() -> String {
            all(root).compactMap { $0 as? NSTextField }.first { !$0.isHidden && $0.textColor == .white && $0.stringValue.hasPrefix("  ") }?.stringValue.trimmingCharacters(in: .whitespaces) ?? ""
        }
        window.makeFirstResponder(ctrl.canvasView)
        ctrl.selectFreeformItems(ids: ids)
        board.clearContents()
        _ = ctrl.handleWindowKeyEquivalent(commandC())
        _ = await ready(10) { !ctrl.copyInProgress && board.data(forType: .png) != nil }
        let hud = toast()
        let clip = bitmap(board.data(forType: .png))
        info("copy: HUD '\(hud)' clipboard \(clip?.pixelsWide ?? 0)x\(clip?.pixelsHigh ?? 0) gap \(rgba(px(clip, 552, 300))) emptyCell \(rgba(px(clip, 860, 2100))) inner \(rgba(px(clip, 12, 12)))")
        record(clip?.pixelsWide == 1104 && clip?.pixelsHigh == 2478 && px(clip, 552, 300)?.alphaComponent == 0 &&
               px(clip, 860, 2100)?.alphaComponent == 0 && px(clip, 12, 12)?.alphaComponent == 1 && px(clip, 200, 822)?.alphaComponent == 0,
               "Cmd+C on grouped 5 photos: clipboard PNG gaps alpha 0, photos opaque")
        record(hud.contains("5") && hud.contains("1104") && hud.contains("2478"), "copy HUD states count and size: \(hud)")
        // 连续两次复制：先整组，立刻单张
        board.clearContents()
        ctrl.selectFreeformItems(ids: ids)
        _ = ctrl.handleWindowKeyEquivalent(commandC())
        ctrl.selectFreeformItems(ids: [group[0].id], editingGroup: group[0].groupID)
        _ = ctrl.handleWindowKeyEquivalent(commandC())
        _ = await ready(10) { !ctrl.copyInProgress && board.data(forType: .png) != nil }
        try? await Task.sleep(nanoseconds: 800_000_000)
        let latest = bitmap(board.data(forType: .png))
        record(latest?.pixelsWide == 540 && latest?.pixelsHigh == 810, "rapid double copy: clipboard holds the latest (single photo \(latest?.pixelsWide ?? 0)x\(latest?.pixelsHigh ?? 0))")
        // 先单张、立刻整组
        board.clearContents()
        _ = ctrl.handleWindowKeyEquivalent(commandC())
        ctrl.selectFreeformItems(ids: ids)
        _ = ctrl.handleWindowKeyEquivalent(commandC())
        _ = await ready(10) { !ctrl.copyInProgress && board.data(forType: .png) != nil }
        try? await Task.sleep(nanoseconds: 800_000_000)
        let latest2 = bitmap(board.data(forType: .png))
        record(latest2?.pixelsWide == 1104 && latest2?.pixelsHigh == 2478, "rapid double copy reversed: clipboard holds the latest (group \(latest2?.pixelsWide ?? 0)x\(latest2?.pixelsHigh ?? 0))")
        ctrl.selectFreeformItems(ids: [])
        board.clearContents()
        _ = ctrl.handleWindowKeyEquivalent(commandC())
        _ = await ready(10) { !ctrl.copyInProgress && board.data(forType: .png) != nil }
        let pageHUD = toast()
        let pageClip = bitmap(board.data(forType: .png))
        info("copy page: HUD '\(pageHUD)' clipboard \(pageClip?.pixelsWide ?? 0)x\(pageClip?.pixelsHigh ?? 0) corner \(rgba(px(pageClip, 0, 0)))")
        record(pageClip?.pixelsWide == Int(page.width) && pageHUD.contains("\(Int(page.width))"), "copy with no selection: whole canvas, HUD states size")

        // ---------- 5. 拖出 PNG ----------
        ctrl.selectFreeformItems(ids: ids)
        if let drag = button(#selector(CollageWindowController.canvasDidRequestExportSelection)) as? CollagePNGDragButton,
           let export = drag.makeDrag?() {
            _ = await ready(10) { FileManager.default.fileExists(atPath: export.file.path) }
            try? await Task.sleep(nanoseconds: 200_000_000)
            let data = try? Data(contentsOf: export.file)
            let rep = bitmap(data)
            let header = data.map { Array($0.prefix(8)) } ?? []
            let direct = CollageRenderer.renderFinalCGImage(state: ctrl.state, scope: .selection(ctrl.selectedFreeformItems())).map(NSBitmapImageRep.init(cgImage:))
            info("drag: \(rep?.pixelsWide ?? 0)x\(rep?.pixelsHigh ?? 0) header \(header) gap \(rgba(px(rep, 552, 300)))")
            record(header == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] && rep?.pixelsWide == direct?.pixelsWide &&
                   rep?.pixelsHigh == direct?.pixelsHigh && px(rep, 552, 300)?.alphaComponent == 0 && closeTo(px(rep, 12, 12), px(direct, 12, 12)),
                   "drag-out PNG is a real transparent PNG at selection size 1104x2478 (drag has no size choice: always 1x)")
            export.cancel()
        } else { record(false, "drag handle present with selection") }
        ctrl.selectFreeformItems(ids: [])
        if button(#selector(CollageWindowController.canvasDidRequestExportSelection)) is CollagePNGDragButton {
            info("drag handle visible without selection: \((button(#selector(CollageWindowController.canvasDidRequestExportSelection))?.isHidden) ?? false ? "hidden" : "present")")
        }

        // ---------- 6. 成品盒 ----------
        let store = CollageOutputStore.shared
        var before = store.entries.count
        ctrl.selectFreeformItems(ids: ids)
        if let save = button(#selector(CollageWindowController.saveToOutputBox)) {
            save.performClick(nil)
            _ = await ready(8) { store.entries.count > before }
            let e = store.entries.first
            let rep = e.flatMap { bitmap($0.url) }
            info("box selection: \(e?.name ?? "-") \(rep?.pixelsWide ?? 0)x\(rep?.pixelsHigh ?? 0) reusable=\(e?.reusableGroup?.items.count ?? -1) gap \(rgba(px(rep, 552, 300)))")
            record(rep?.pixelsWide == 1104 && px(rep, 552, 300)?.alphaComponent == 0 && e?.reusableGroup?.items.count == 5,
                   "output box via selection: transparent 1104x2478 PNG with 5-layer editable group")
            before = store.entries.count
            if let entry = save.menu?.items.first, let action = entry.action {
                _ = NSApp.sendAction(action, to: entry.target, from: entry)
                _ = await ready(8) { store.entries.count > before }
                let p = store.entries.first
                let prep = p.flatMap { bitmap($0.url) }
                info("box page: \(prep?.pixelsWide ?? 0)x\(prep?.pixelsHigh ?? 0) reusable=\(p?.reusableGroup == nil ? "none" : "present") corner \(rgba(px(prep, 0, 0)))")
                record(prep?.pixelsWide == Int(page.width) && prep?.pixelsHigh == Int(page.height) && p?.reusableGroup == nil,
                       "output box via 存整页: whole canvas image, no editable group")
                // 重新读取同一目录，等同重开
                let reopened = CollageOutputStore(directory: CollageOutputStore.directory)
                let first = reopened.entries.first, second = reopened.entries.dropFirst().first
                record(reopened.entries.count == store.entries.count && first?.reusableGroup == nil &&
                       second?.reusableGroup?.items.count == 5 && second?.pixelSize == CGSize(width: 1104, height: 2478),
                       "output box reopened from disk keeps both entries and the editable group")
            } else { record(false, "page save menu available") }
        } else { record(false, "toolbar save button present") }
        ctrl.selectFreeformItems(ids: [])
        info("general pasteboard types before \(generalTypes.count) after \((NSPasteboard.general.types ?? []).count); same types \(generalTypes == (NSPasteboard.general.types ?? []).map(\.rawValue)); same string \(generalString == NSPasteboard.general.string(forType: .string))")
        record(NSPasteboard.general.changeCount == generalChange, "general pasteboard untouched during acceptance (changeCount \(generalChange) -> \(NSPasteboard.general.changeCount))")
        try? notes.joined(separator: "\n").write(to: acc.appendingPathComponent("accept-notes.txt"), atomically: true, encoding: .utf8)
    }
}
