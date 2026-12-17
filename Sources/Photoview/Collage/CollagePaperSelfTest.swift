import AppKit

extension CollageSelfTest {
    static func verifyPaperFeedback(_ ctrl: CollageWindowController, _ urls: [URL], _ local: URL, _ out: URL) {
        guard let window = ctrl.window, let root = window.contentView, let photo = urls.first else {
            check(false, "Paper: window and photo required")
            return
        }
        func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
        func removeButton() -> NSButton? {
            views(root).compactMap { $0 as? NSButton }.first { $0.title == L10n.t("collage.bg.remove", "移除底图") }
        }
        func hasCard(_ style: CollagePaperStyle) -> Bool {
            views(root).contains { $0.accessibilityLabel() == style.title && $0.accessibilityRole() == .button }
        }
        func tap(_ label: String) {
            window.layoutIfNeeded()
            guard let card = views(root).first(where: { $0.accessibilityLabel() == label && $0.accessibilityRole() == .button }) else {
                check(false, "Paper: card missing " + label)
                return
            }
            card.scrollToVisible(card.bounds)
            let point = card.convert(CGPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil)
            guard root.hitTest(point) === card else {
                check(false, "Paper: card is obstructed " + label)
                return
            }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let e = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else { continue }
                window.sendEvent(e)
            }
        }
        func capture(_ name: String) {
            window.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.12))
            snapshotWindow(window, to: out.appendingPathComponent("paper-" + name + ".png"))
        }
        ctrl.present(photoURLs: urls, initialCanvasURLs: [photo])
        ctrl.switchMode(to: .freeform)
        check(selectBackgroundTab(L10n.t("collage.bgTab.paper", "纸纹"), in: root), "Paper: open picker")
        check(selectBackgroundTab(L10n.t("collage.paper.classic", "经典"), in: root)
              && hasCard(.xuanWarm) && !hasCard(.goldFu), "Paper: open classic collection")
        let original = ctrl.state
        tap(CollagePaperStyle.xuanWarm.title)
        check(ctrl.state.background == .paper(.xuanWarm) && removeButton()?.isEnabled == true, "Paper: apply and show remove action")
        tap(CollagePaperStyle.xuanWarm.title)
        check(ctrl.state == original && removeButton()?.isEnabled == false, "Paper: repeat click restores default white")
        ctrl.chooseSolid("#DFE4CD")
        tap(CollagePaperStyle.watercolor.title)
        tap(CollagePaperStyle.gilded.title)
        ctrl.applyTextLayer(CollageTextLayer(text: "Studio", fontSize: 80))
        let decorated = ctrl.state
        let steps = ctrl.undoCount
        removeButton()?.performClick(nil)
        let removed = ctrl.state
        check(decorated.background == .paper(.gilded) && removed.background == .solid("#DFE4CD")
              && removed.freeformItems == decorated.freeformItems && removed.freeformItems.last?.textLayer?.text == "Studio"
              && removed.photoSlots == decorated.photoSlots && ctrl.undoCount == steps + 1,
              "Paper: switching twice then removing preserves the previous color and intervening edits")
        ctrl.performUndo()
        check(ctrl.state == decorated, "Paper: undo removal restores exact decorated document")
        ctrl.performRedo()
        check(ctrl.state == removed, "Paper: redo removes only background")
        check(selectBackgroundTab(L10n.t("collage.bgTab.gradient", "渐变"), in: root), "Paper: open gradients")
        let grad = CollageBackgrounds.gradientPresets[0]
        tap(grad.name)
        check(ctrl.state.background == .gradient(grad.startHex, grad.endHex, grad.angleDeg), "Paper: apply gradient")
        tap(grad.name)
        check(ctrl.state == removed, "Paper: second click removes gradient")
        ctrl.setCanvasPreset(.followBackground)
        check(selectBackgroundTab(L10n.t("collage.bgTab.local", "底图库"), in: root), "Paper: open library")
        tap(local.lastPathComponent)
        let image = ctrl.state
        let size = CollageRenderer.canvasPixelSize(for: image)
        tap(local.lastPathComponent)
        check(image.background == .image(local) && ctrl.state.background == .solid("#DFE4CD")
              && ctrl.state.freeformItems == image.freeformItems && CollageRenderer.canvasPixelSize(for: ctrl.state) == size
              && !ctrl.state.allReferencedFilePaths().contains(local.path) && FileManager.default.fileExists(atPath: local.path),
              "Paper: removing a local photo preserves follow-background size, drops dependency and keeps file")
        let decoded = try? JSONDecoder().decode(CollageDocumentState.self, from: JSONEncoder().encode(ctrl.state))
        check(decoded == ctrl.state, "Paper: retained aspect survives draft round trip")
        ctrl.performUndo()
        check(ctrl.state == image, "Paper: undo restores local photo together with canvas geometry")
        ctrl.present(photoURLs: urls, initialCanvasURLs: [photo])
        ctrl.switchMode(to: .freeform)
        _ = selectBackgroundTab(L10n.t("collage.bgTab.paper", "纸纹"), in: root)
        _ = selectBackgroundTab(L10n.t("collage.paper.classic", "经典"), in: root)
        var example = ctrl.state
        example.freeformItems[0].frame = CGRect(x: 0.1, y: 0.095, width: 0.8, height: 0.765)
        ctrl.commitState(example, actionName: "Sample")
        let dir = out.appendingPathComponent("textures")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for style in CollagePaperStyle.allCases where style.usesLayeredTexture {
            autoreleasepool {
                let previous = ctrl.state
                if style == .goldFu {
                    let count = ctrl.undoCount
                    check(selectBackgroundTab(L10n.t("collage.paper.festive", "喜庆"), in: root)
                          && hasCard(.goldFu) && !hasCard(.leather) && ctrl.state == previous && ctrl.undoCount == count,
                          "Paper: festive collection leaves canvas and history intact")
                }
                tap(style.title)
                let doc = ctrl.state
                if style == .goldFu {
                    ctrl.performUndo()
                    check(ctrl.state == previous && hasCard(.leather), "Paper: undo returns to classic collection")
                    ctrl.performRedo()
                    check(ctrl.state == doc && hasCard(.goldFu), "Paper: redo returns to festive collection")
                }
                let encoded = try? JSONEncoder().encode(doc)
                let restored = encoded.flatMap { try? JSONDecoder().decode(CollageDocumentState.self, from: $0) }
                check(doc.background == .paper(style) && restored == doc, "Paper: select and save " + style.rawValue)
                var sample = doc
                sample.freeformItems = []
                var crop = CGRect(x: 660, y: 840, width: 600, height: 420)
                if style.isFestive {
                    crop.origin = CGPoint(x: (style == .goldFu || style == .brocadeXi) ? 780 : 0, y: 0)
                    var wide = sample
                    wide.canvasPreset = .r16x9
                    let image = CollageRenderer.renderFinalCGImage(state: wide)
                    check(image.map { $0.width == 3200 && $0.height == 1800 &&
                          CollageRenderer.write(cgImage: $0, to: dir.appendingPathComponent(style.rawValue + "-wide.jpg"),
                                                format: .jpeg, jpegQuality: 0.96) } == true,
                          "Paper: landscape export " + style.rawValue)
                }
                guard let full = CollageRenderer.renderFinalCGImage(state: sample),
                      let detail = full.cropping(to: crop),
                      let small = CollageRenderer.renderFinalCGImage(state: sample, thumbnail: true) else {
                    check(false, "Paper: render " + style.rawValue)
                    return
                }
                let area = CGRect(x: 0, y: 0, width: 1, height: 1)
                let stats = sampleRegionStdDev(in: detail, normRect: area)
                let preview = sampleRegionStdDev(in: small, normRect: area)
                check(full.width == 2160 && full.height == 2880 && stats.stdDev > 1.4 &&
                      abs(stats.meanLuma - preview.meanLuma) < 36, "Paper: texture detail and draft thumbnail " + style.rawValue)
                let base = dir.appendingPathComponent(style.rawValue)
                let saved = CollageRenderer.write(cgImage: full, to: base.appendingPathExtension("jpg"), format: .jpeg, jpegQuality: 0.98)
                    && CollageRenderer.write(cgImage: detail, to: base.appendingPathExtension("png"), format: .png)
                check(saved, "Paper: exported sample and pixel crop of " + style.rawValue)
                if style == .gilded || style == .watercolor || style.isFestive {
                    capture(style.rawValue)
                    if let rendered = CollageRenderer.renderFinalCGImage(state: doc) {
                        check(CollageRenderer.write(cgImage: rendered, to: out.appendingPathComponent("example-" + style.rawValue + ".jpg"), format: .jpeg),
                              "Paper: collage export " + style.rawValue)
                    }
                }
            }
        }
        removeButton()?.performClick(nil)
        check(ctrl.state == example, "Paper: remove festive background without changing collage")
        capture("removed")
    }
}
